//! Play every image of an index on every engine and append one JSON line per
//! image. A second run of the same sweep skips the images already there.
use crate::{
    align::start_shift,
    calibration::Calibration,
    console,
    examine::examine,
    index::{Entry, Index},
    outcome::{Outcome, SelfCheck},
    player::Engine,
    recording::Recording,
    schedule,
    selfcheck::Difference,
    worker::{self, Failure},
};
use anyhow::{Context, Result, bail, ensure};
use lemurs_nes_accelerator::Startup;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, HashSet},
    fs::{self, File, OpenOptions},
    io::{BufRead, BufReader, Write},
    path::{Path, PathBuf},
    process::Command,
    sync::{
        Mutex,
        atomic::{AtomicUsize, Ordering::Relaxed},
    },
    time::Duration,
};

/// What the results depend on. A resumed sweep must match all of it.
#[derive(Debug, PartialEq, Serialize, Deserialize)]
pub struct Setup {
    /// SHA-256 of this program, which contains both Lemurs engines.
    pub program: String,
    /// SHA-256 of each reference library.
    pub references: BTreeMap<String, String>,
    pub frames: u32,
    pub moments: Vec<u32>,
}

/// Starts worker processes from one fixed copy of this program.
pub struct Workers {
    program: PathBuf,
    calibrations: PathBuf,
    references: Vec<Engine>,
    limit: Duration,
}

fn file_digest(path: &Path) -> Result<String> {
    let bytes = fs::read(path).context("cannot read a program or a library")?;
    Ok(hex::encode(Sha256::digest(bytes)))
}

impl Workers {
    /// Prepare a directory with the worker program and one calibration per
    /// engine. Refuse a directory that belongs to another build.
    pub fn prepare(directory: &Path, cores: &[PathBuf], limit: Duration) -> Result<Self> {
        let current = std::env::current_exe()?;
        let references: Vec<_> = cores.iter().cloned().map(Engine::Core).collect();
        let mut setup = Setup {
            program: file_digest(&current)?,
            references: BTreeMap::new(),
            frames: schedule::FRAMES,
            moments: schedule::MOMENTS.to_vec(),
        };
        for (engine, path) in references.iter().zip(cores) {
            let known = setup.references.insert(engine.label(), file_digest(path)?);
            ensure!(known.is_none(), "two references share a name");
        }
        let workers = Self {
            program: directory.join("worker"),
            calibrations: directory.join("calibration"),
            references,
            limit,
        };
        let record = directory.join("setup.json");
        if record.exists() {
            let old: Setup = serde_json::from_slice(&fs::read(&record)?)?;
            ensure!(
                old == setup,
                "this directory holds results of another build or reference set, choose a new one"
            );
            return Ok(workers);
        }
        fs::create_dir_all(&workers.calibrations)?;
        // A rebuild during a long sweep must not change the engine under test.
        fs::copy(&current, &workers.program)?;
        for engine in [Engine::Native, Engine::EventDriven]
            .iter()
            .chain(&workers.references)
        {
            workers.calibrate(engine)?;
        }
        fs::write(record, serde_json::to_vec_pretty(&setup)?)?;
        Ok(workers)
    }

    pub fn references(&self) -> &[Engine] {
        &self.references
    }

    fn calibration_file(&self, engine: &Engine) -> PathBuf {
        self.calibrations.join(engine.label() + ".json")
    }

    fn command(&self, task: &str, engine: &Engine) -> Command {
        let mut command = Command::new(&self.program);
        command.arg(task);
        match engine {
            Engine::Native => command.args(["--engine", "native"]),
            Engine::EventDriven => command.args(["--engine", "event-driven"]),
            Engine::Core(path) => command.arg("--core").arg(path),
        };
        command
    }

    fn calibrate(&self, engine: &Engine) -> Result<()> {
        let output = worker::run(&mut self.command("calibrate", engine), self.limit);
        let output = output.map_err(|failure| {
            anyhow::anyhow!("cannot calibrate {}: {failure:?}", engine.label())
        })?;
        fs::write(self.calibration_file(engine), output)?;
        Ok(())
    }

    pub fn calibration(&self, engine: &Engine) -> Result<Calibration> {
        let text = fs::read(self.calibration_file(engine)).context("missing calibration")?;
        Ok(serde_json::from_slice(&text)?)
    }

    /// Play an image with the input script moved by some frames.
    pub fn record(
        &self,
        engine: &Engine,
        image: &Path,
        shift: i32,
        startup: Option<Startup>,
    ) -> Result<Recording, Failure> {
        let mut command = self.command("play", engine);
        if let Some(startup) = startup {
            command.args(["--startup", console::name(startup)]);
        }
        command.arg(format!("--shift={shift}"));
        command.arg("--calibration");
        command.arg(self.calibration_file(engine));
        command.arg("--image").arg(image);
        let bytes = worker::run(&mut command, self.limit)?;
        Recording::read(&bytes).map_err(|error| Failure::Crashed {
            reason: error.to_string(),
        })
    }

    /// Work RAM after every step, with the steps before script frame 0.
    pub fn ram(&self, engine: &Engine, image: &Path, shift: i32) -> Result<(Vec<u8>, u32)> {
        let mut command = self.command("ram", engine);
        command.arg(format!("--shift={shift}"));
        command.arg("--calibration");
        command.arg(self.calibration_file(engine));
        command.arg("--image").arg(image);
        let bytes = worker::run(&mut command, self.limit)
            .map_err(|failure| anyhow::anyhow!("{}: {failure:?}", engine.label()))?;
        let lead = self.calibration(engine)?.lead;
        Ok((bytes, lead.saturating_add_signed(shift)))
    }

    /// Play a reference so that its game meets each input on the same frame of
    /// the game as Lemurs does.
    pub fn record_aligned(
        &self,
        engine: &Engine,
        image: &Path,
        native: &Recording,
    ) -> (Result<Recording, Failure>, i32) {
        let first = self.record(engine, image, 0, None);
        let shift = (first.as_ref()).map_or(0, |recording| start_shift(native, recording));
        if shift == 0 {
            return (first, 0);
        }
        (self.record(engine, image, -shift, None), shift)
    }

    /// Ask for the first field that differs between the Lemurs engines.
    pub fn difference(&self, image: &Path) -> SelfCheck {
        let mut command = Command::new(&self.program);
        command.args(["self-check", "--json", "--image"]).arg(image);
        let output = worker::run(&mut command, self.limit * 2);
        let found = output.map(|text| serde_json::from_slice::<Option<Difference>>(&text));
        SelfCheck::Differs(match found {
            Ok(Ok(Some(difference))) => difference,
            other => Difference {
                step: 0,
                detail: format!("the digests differ, but no single field was found: {other:?}"),
            },
        })
    }
}

/// Which images of an index to play.
#[derive(Clone, Debug, Default)]
pub struct Selection {
    /// Mapper numbers. Empty selects every mapper.
    pub mappers: Vec<u16>,
    /// Play only every nth image that remains.
    pub every: usize,
}

impl Selection {
    fn pick<'a>(&self, index: &'a Index) -> Vec<&'a Entry> {
        let wanted = |entry: &&Entry| {
            self.mappers.is_empty() || self.mappers.contains(&entry.header.board.mapper)
        };
        let images = index.images.iter().filter(wanted);
        images.step_by(self.every.max(1)).collect()
    }
}

pub fn load(directory: &Path) -> Result<Vec<Outcome>> {
    let file = File::open(directory.join("results.jsonl")).context("no sweep results there")?;
    let lines = BufReader::new(file).lines();
    lines
        .map(|line| Ok(serde_json::from_str(&line?)?))
        .collect()
}

/// Drop a last line that an interrupted sweep cut short.
fn repair(path: &Path) -> Result<()> {
    let bytes = fs::read(path)?;
    let end = bytes.iter().rposition(|&b| b == b'\n').map_or(0, |n| n + 1);
    if end != bytes.len() {
        OpenOptions::new()
            .write(true)
            .open(path)?
            .set_len(end as u64)?;
    }
    Ok(())
}

/// Play the selected images that have no result yet.
pub fn sweep(
    directory: &Path,
    index: &Index,
    selection: &Selection,
    workers: &Workers,
    jobs: usize,
) -> Result<()> {
    let results = directory.join("results.jsonl");
    let mut done = HashSet::new();
    if results.exists() {
        repair(&results)?;
        done.extend(load(directory)?.into_iter().map(|outcome| outcome.sha256));
    }
    let images = selection.pick(index);
    let todo: Vec<_> = (images.iter())
        .filter(|entry| !done.contains(&entry.sha256))
        .collect();
    eprintln!(
        "{} images selected, {} already done, {jobs} jobs",
        images.len(),
        images.len() - todo.len()
    );
    let out = OpenOptions::new().create(true).append(true).open(results)?;
    let (out, next, finished) = (Mutex::new(out), AtomicUsize::new(0), AtomicUsize::new(0));
    let work = || -> Result<()> {
        while let Some(entry) = todo.get(next.fetch_add(1, Relaxed)) {
            let mut line = serde_json::to_vec(&examine(workers, entry)?)?;
            line.push(b'\n');
            out.lock().expect("no writer panics").write_all(&line)?;
            let n = finished.fetch_add(1, Relaxed) + 1;
            if n.is_multiple_of(100) || n == todo.len() {
                eprintln!("{n} of {} images", todo.len());
            }
        }
        Ok(())
    };
    std::thread::scope(|scope| {
        let handles: Vec<_> = (0..jobs.max(1)).map(|_| scope.spawn(work)).collect();
        for handle in handles {
            match handle.join() {
                Ok(result) => result?,
                Err(_) => bail!("a sweep thread panicked"),
            }
        }
        Ok(())
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_interrupted_line_is_dropped_and_whole_lines_stay() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("results.jsonl");
        fs::write(&path, "{\"a\":1}\n{\"b\"").unwrap();
        repair(&path).unwrap();
        assert_eq!(fs::read_to_string(&path).unwrap(), "{\"a\":1}\n");
        repair(&path).unwrap();
        assert_eq!(fs::read_to_string(&path).unwrap(), "{\"a\":1}\n");
        fs::write(&path, "{\"b\"").unwrap();
        repair(&path).unwrap();
        assert!(fs::read(&path).unwrap().is_empty());
    }
}
