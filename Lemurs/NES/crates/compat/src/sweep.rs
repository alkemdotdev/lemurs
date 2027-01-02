//! Play every image of an index on every engine and append one JSON line per
//! image. A second run of the same sweep skips the images already there.
use crate::{
    align::start_shift,
    calibration::Calibration,
    console::Power,
    examine::examine,
    index::{Entry, Index},
    outcome::{Outcome, SelfCheck},
    player::Engine,
    recording::Recording,
    schedule,
    selfcheck::Difference,
    verdict::Verdict,
    worker::{self, Failure},
};
use anyhow::{Context, Result, bail, ensure};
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

/// One JSON line per image.
const RESULTS: &str = "results.jsonl";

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
    build: String,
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
            build: build_name(&setup.program),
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

    /// The name of the program that judges the images.
    pub fn build(&self) -> String {
        self.build.clone()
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
        power: Power,
    ) -> Result<Recording, Failure> {
        let mut command = self.command("play", engine);
        command.args(power.arguments());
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
        let first = self.record(engine, image, 0, Power::default());
        let shift = (first.as_ref()).map_or(0, |recording| start_shift(native, recording));
        if shift == 0 {
            return (first, 0);
        }
        (self.record(engine, image, -shift, Power::default()), shift)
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

/// Every finished result of a sweep. Results of older sweeps do not name the
/// program that judged them, so take it from the setup next to them.
pub fn load(directory: &Path) -> Result<Vec<Outcome>> {
    let setup = fs::read(directory.join("setup.json")).context("no sweep setup there")?;
    let setup: Setup = serde_json::from_slice(&setup)?;
    let file = File::open(directory.join(RESULTS)).context("no sweep results there")?;
    let mut outcomes = Vec::new();
    let mut lines = BufReader::new(file).lines().peekable();
    while let Some(line) = lines.next() {
        let parsed = serde_json::from_str::<Outcome>(&line?);
        // A sweep that still runs may be in the middle of its last line.
        if parsed.is_err() && lines.peek().is_none() {
            break;
        }
        let mut outcome = parsed.context("invalid sweep result")?;
        if outcome.build.is_empty() {
            outcome.build = build_name(&setup.program);
        }
        outcomes.push(outcome);
    }
    Ok(outcomes)
}

/// Enough digits of a program's digest to tell builds apart.
fn build_name(digest: &str) -> String {
    digest.chars().take(12).collect()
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

/// The images that a directory already holds a result for.
fn finished(directory: &Path) -> Result<HashSet<String>> {
    let results = directory.join(RESULTS);
    if !results.exists() {
        return Ok(HashSet::new());
    }
    repair(&results)?;
    let outcomes = load(directory)?;
    Ok(outcomes.into_iter().map(|outcome| outcome.sha256).collect())
}

/// Play the selected images that have no result yet.
pub fn sweep(
    directory: &Path,
    index: &Index,
    selection: &Selection,
    workers: &Workers,
    jobs: usize,
) -> Result<()> {
    let done = finished(directory)?;
    let images = selection.pick(index);
    let todo: Vec<_> = (images.iter().copied())
        .filter(|entry| !done.contains(&entry.sha256))
        .collect();
    eprintln!(
        "{} images selected, {} already done, {jobs} jobs",
        images.len(),
        images.len() - todo.len()
    );
    play(directory, &todo, workers, jobs)
}

/// Keep the matches of an older sweep and play the rest of its images again.
/// Each result names the build that judged it.
pub fn recheck(
    from: &Path,
    directory: &Path,
    index: &Index,
    workers: &Workers,
    jobs: usize,
) -> Result<()> {
    ensure!(
        from.canonicalize()? != directory.canonicalize()?,
        "a recheck writes a new directory"
    );
    let done = finished(directory)?;
    let old = load(from)?;
    let fresh = old.iter().filter(|outcome| !done.contains(&outcome.sha256));
    let (kept, open): (Vec<&Outcome>, Vec<_>) =
        fresh.partition(|outcome| matches!(outcome.verdict(), Verdict::Matches { .. }));
    let mut lines = Vec::new();
    for outcome in &kept {
        serde_json::to_writer(&mut lines, outcome)?;
        lines.push(b'\n');
    }
    append(directory)?.write_all(&lines)?;
    let open: HashSet<_> = open.iter().map(|outcome| &outcome.sha256).collect();
    let todo: Vec<_> = (index.images.iter())
        .filter(|entry| open.contains(&entry.sha256))
        .collect();
    eprintln!(
        "{} old results, {} already done, {} matches kept, {} images to play, \
         {} of them not in this index, {jobs} jobs",
        old.len(),
        done.len(),
        kept.len(),
        open.len(),
        open.len() - todo.len()
    );
    play(directory, &todo, workers, jobs)
}

fn append(directory: &Path) -> Result<File> {
    let path = directory.join(RESULTS);
    Ok(OpenOptions::new().create(true).append(true).open(path)?)
}

/// Play these images on several threads and append a line for each.
fn play(directory: &Path, todo: &[&Entry], workers: &Workers, jobs: usize) -> Result<()> {
    let out = Mutex::new(append(directory)?);
    let (next, finished) = (AtomicUsize::new(0), AtomicUsize::new(0));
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
    use crate::{cart, header::Header};

    fn setup(directory: &Path, program: &str) {
        let setup = Setup {
            program: program.into(),
            references: BTreeMap::new(),
            frames: schedule::FRAMES,
            moments: schedule::MOMENTS.to_vec(),
        };
        let text = serde_json::to_vec(&setup).unwrap();
        fs::write(directory.join("setup.json"), text).unwrap();
    }

    /// A result as the first version of this crate wrote it.
    fn old_line(digest: &str, exact: bool) -> String {
        let header = Header::parse(&cart::markers()).unwrap();
        let run = r#"{"run":"played","frames":900,"ntsc":true,"blank":false}"#;
        let moment = format!(
            r#"{{"at":20,"plain":false,"best":{{"offset":0,"exact":{exact},
            "differing":0,"pixels":1.0,"colors":1.0,"emphasis":true}}}}"#
        );
        let line = format!(
            r#"{{"sha256":"{digest}","file":"a.nes","header":{},"startup":"nes001",
            "native":{run},"event_driven":{run},
            "other":{{"startup":"famicom","run":{run},"against":{{}}}},
            "self_check":{{"result":"same"}},"references":{{"a":{run}}},
            "start_shift":{{"a":0}},"against":{{"a":[{moment}]}},"among":[],
            "milliseconds":1}}"#,
            serde_json::to_string(&header).unwrap()
        );
        line.replace('\n', "") + "\n"
    }

    #[test]
    fn a_recheck_keeps_old_matches_with_their_build_and_resumes() {
        let root = tempfile::tempdir().unwrap();
        let [from, to] = ["old", "new"].map(|name| root.path().join(name));
        for (directory, program) in [(&from, "0123456789abcdef"), (&to, "fedcba9876543210")] {
            fs::create_dir(directory).unwrap();
            setup(directory, program);
        }
        // The old sweep still runs, so its last line is incomplete.
        let lines = old_line("good", true) + &old_line("open", false) + "{\"sha";
        fs::write(from.join(RESULTS), lines).unwrap();
        let workers = Workers {
            program: "unused".into(),
            build: build_name("fedcba9876543210"),
            calibrations: PathBuf::new(),
            references: Vec::new(),
            limit: Duration::ZERO,
        };
        // No image of the index is in the old sweep, so nothing plays.
        let index = Index::default();
        for _ in 0..2 {
            recheck(&from, &to, &index, &workers, 1).unwrap();
            let kept = load(&to).unwrap();
            assert_eq!(kept.len(), 1);
            assert_eq!(
                (&*kept[0].sha256, &*kept[0].build),
                ("good", "0123456789ab")
            );
            assert!(matches!(kept[0].verdict(), Verdict::Matches { .. }));
        }
        assert!(recheck(&from, &from, &index, &workers, 1).is_err());
    }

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
