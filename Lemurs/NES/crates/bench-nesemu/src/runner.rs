//! Keep emulators isolated. A library that ignores a request to suppress
//! output must never get credit for a cheaper mode.
use crate::{
    Args, BASELINE, BATCHED, BLOODNES, Case, Entry, NATIVE, OutputMode, Sample, Status, checked,
    digest, label,
};
use anyhow::{Context, Result, ensure};
use bench_nesemu::libretro::Retro;
use serde::{Deserialize, Serialize};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

#[derive(Deserialize)]
struct Description {
    name: String,
    modes: Vec<OutputMode>,
}

#[derive(Serialize, Deserialize)]
struct Probe {
    name: String,
    honored: bool,
}

pub fn probe(library: &Path, rom: &Path, mode: OutputMode, result: &Path) -> Result<()> {
    // SAFETY: only an explicitly trusted --core is loaded into this process.
    let mut core = unsafe { Retro::load(library, &fs::read(rom)?) }?;
    core.set_output(mode != OutputMode::State, mode == OutputMode::Av)?;
    let mut honored = true;
    for _ in 0..8 {
        if let Err(error) = core.run_diagnostic(1) {
            if mode != OutputMode::Av && error.is::<bench_nesemu::libretro::OutputIgnored>() {
                honored = false;
                break;
            }
            return Err(error);
        }
    }
    serde_json::to_writer(
        fs::File::create_new(result)?,
        &Probe {
            name: label(&core.name()),
            honored,
        },
    )?;
    Ok(())
}

pub struct Target {
    pub name: String,
    pub engine: &'static str,
    binary: PathBuf,
    library: Option<PathBuf>,
    modes: Vec<OutputMode>,
    pub hash: String,
}

impl Target {
    fn new(
        engine: &'static str,
        name: &str,
        binary: &Path,
        library: Option<&Path>,
        modes: &[OutputMode],
    ) -> Result<Self> {
        ensure!(
            !name.is_empty() && label(name) == name && !modes.is_empty(),
            "invalid worker name or modes: {name}"
        );
        Ok(Self {
            name: name.to_string(),
            engine,
            binary: binary.to_owned(),
            library: library.map(Path::to_owned),
            hash: digest(library.unwrap_or(binary))?,
            modes: modes.to_vec(),
        })
    }

    pub fn discover(args: &Args, lean: &Path) -> Result<Vec<Self>> {
        use OutputMode::*;
        let host = env::current_exe()?;
        let mut targets = vec![
            Self::new("lean", "Lemurs Lean", lean, None, &[Raw, State, Rgb, Av])?,
            Self::new("native", NATIVE, &host, None, &[Raw, State, Rgb])?,
            Self::new("batched", BATCHED, &host, None, &[Raw, State, Rgb])?,
            Self::new("tetanes", BASELINE, &host, None, &[Raw, State, Rgb, Av])?,
        ];
        if let Some(path) = &args.bloodnes {
            targets.push(Self::new(
                "bloodnes",
                BLOODNES,
                &path.canonicalize()?,
                None,
                &[Raw, Rgb, Av],
            )?);
        }
        let dir = tempfile::tempdir()?;
        let rom = dir.path().join("probe.nes");
        if !args.cores.is_empty() {
            checked(Command::new(lean).args(["image", "scroll"]).arg(&rom), 30)?;
        }
        for (i, path) in args.cores.iter().enumerate() {
            let path = path.canonicalize()?;
            let mut modes = vec![];
            let mut name = None;
            for mode in [Av, Rgb, State] {
                let response = dir.path().join(format!("core-{i}-{}", mode.id()));
                checked(
                    Command::new(&host)
                        .args(["--mode", mode.id(), "probe"])
                        .arg(&path)
                        .arg(&rom)
                        .arg(&response)
                        .stdout(Stdio::null()),
                    30,
                )?;
                let probe: Probe = read_response(&response)?;
                ensure!(
                    name.get_or_insert(probe.name.clone()) == &probe.name,
                    "unstable library identity"
                );
                if probe.honored {
                    modes.push(mode);
                }
            }
            targets.push(Self::new(
                "libretro",
                &name.context("core did not identify itself")?,
                &host,
                Some(&path),
                &modes,
            )?);
        }
        for (i, path) in args.worker_bin.iter().enumerate() {
            let path = path.canonicalize()?;
            let response = dir.path().join(format!("extra-{i}"));
            checked(
                Command::new(&path)
                    .arg("--describe")
                    .stdout(fs::File::create_new(&response)?),
                30,
            )?;
            let desc: Description = read_response(&response)?;
            targets.push(Self::new("worker", &desc.name, &path, None, &desc.modes)?);
        }
        for (i, t) in targets.iter().enumerate() {
            ensure!(
                !targets[..i]
                    .iter()
                    .any(|p| p.name == t.name || (t.optional() && p.hash == t.hash)),
                "duplicate engine or binary: {}",
                t.name
            );
        }
        Ok(targets)
    }
    pub fn optional(&self) -> bool {
        matches!(self.engine, "libretro" | "worker" | "bloodnes")
    }
    pub fn path(&self) -> &Path {
        self.library.as_deref().unwrap_or(&self.binary)
    }

    pub fn entry(&self, mode: OutputMode) -> Entry {
        let kind = match self.engine {
            "libretro" | "worker" => self.engine,
            _ => "native",
        };
        let mut e = Entry {
            name: self.name.clone(),
            mode,
            kind: kind.into(),
            sha256: self.hash.clone(),
            ..Default::default()
        };
        if !self.modes.contains(&mode) {
            let (status, reason) = match (self.engine, mode) {
                ("libretro", OutputMode::Raw) => (
                    Status::Unavailable,
                    "The libretro interface returns RGB colors.",
                ),
                ("libretro", _) => (
                    Status::Unsupported,
                    "The core kept sending video or audio when asked to disable it.",
                ),
                ("bloodnes", OutputMode::State) => (
                    Status::Unsupported,
                    "This BloodNES build always draws a frame.",
                ),
                ("worker", _) => (
                    Status::Unavailable,
                    "This adapter does not expose this output.",
                ),
                _ => (
                    Status::Unavailable,
                    "This engine tracks audio timing without producing sound samples.",
                ),
            };
            e.invalidate(status, reason);
        }
        e
    }

    pub fn sample(
        &self,
        case: Case,
        mode: OutputMode,
        frames: u32,
        rom: &Path,
        result: &Path,
    ) -> Result<Sample> {
        let mut cmd = Command::new(&self.binary);
        cmd.stdout(Stdio::null());
        match self.engine {
            "bloodnes" | "worker" => {
                cmd.arg(rom)
                    .arg(frames.to_string())
                    .stdout(fs::File::create_new(result)?);
                if mode != OutputMode::Raw {
                    cmd.arg(format!("--{}", mode.id()));
                }
            }
            "lean" => {
                cmd.arg("measure")
                    .arg(case.id())
                    .arg(frames.to_string())
                    .arg(result);
                if mode != OutputMode::Raw {
                    cmd.arg(mode.id());
                }
                if matches!(mode, OutputMode::Rgb | OutputMode::Av) {
                    cmd.arg(rom.with_extension("rgb"));
                }
            }
            _ => {
                cmd.args([
                    "--case",
                    case.id(),
                    "--mode",
                    mode.id(),
                    "--frames",
                    &frames.to_string(),
                    "sample",
                    self.engine,
                ])
                .arg(rom)
                .arg(result);
                if let Some(lib) = &self.library {
                    cmd.arg(lib);
                }
            }
        }
        checked(&mut cmd, 60 + u64::from(frames) / 2)?;
        let mut sample: Sample = read_response(result)?;
        sample.name = label(&sample.name);
        Ok(sample)
    }
}

fn read_response<T: serde::de::DeserializeOwned>(path: &Path) -> Result<T> {
    ensure!(
        path.metadata()?.len() <= 4096,
        "unexpected worker result size"
    );
    Ok(serde_json::from_slice(&fs::read(path)?)?)
}
