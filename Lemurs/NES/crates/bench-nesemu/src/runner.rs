//! Keep emulators isolated. A library that ignores a request to suppress
//! output must never get credit for a cheaper mode.
use crate::{
    Args, BASELINE, BLOODNES, Case, EVENT_DRIVEN, Entry, NATIVE, OutputMode, Sample, Status,
    checked, digest, label,
};
use anyhow::{Context, Result, ensure};
use bench_nesemu::libretro::Retro;
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    env, fs,
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

#[derive(Deserialize)]
struct Description {
    name: String,
    modes: Vec<OutputMode>,
    #[serde(default)]
    unavailable: HashMap<OutputMode, String>,
    libretro_sha256: Option<String>,
}

impl Description {
    // A modified core is always an independent worker. It cannot contribute
    // a time to a pinned stock library or be mistaken for its companion.
    fn kind(&self, patched: bool) -> Result<&'static str> {
        ensure!(
            self.name.ends_with(" patched") == patched,
            "use --patched-bin exclusively for workers labeled ' patched'"
        );
        if !patched {
            return Ok("worker");
        }
        ensure!(
            self.libretro_sha256.is_none(),
            "patched workers cannot augment a stock core"
        );
        ensure!(
            self.modes
                .iter()
                .collect::<std::collections::HashSet<_>>()
                .len()
                == self.modes.len(),
            "duplicate patched output mode"
        );
        Ok("patched")
    }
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
    unavailable: HashMap<OutputMode, String>,
    direct: Option<Box<Target>>,
    paired: Option<String>,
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
            unavailable: HashMap::new(),
            direct: None,
            paired: None,
        })
    }

    pub fn discover(args: &Args, lean: &Path) -> Result<Vec<Self>> {
        use OutputMode::*;
        let host = env::current_exe()?;
        let baseline = Self::new("tetanes", BASELINE, &host, None, &[Raw, State, Rgb, Av])?;
        let mut targets = if args.patched_bin.is_empty() {
            vec![
                Self::new("lean", "Lemurs Lean", lean, None, &[Raw, State, Rgb, Av])?,
                Self::new("native", NATIVE, &host, None, &[Raw, State, Rgb, Av])?,
                Self::new(
                    "event-driven",
                    EVENT_DRIVEN,
                    &host,
                    None,
                    &[Raw, State, Rgb, Av],
                )?,
                baseline,
            ]
        } else {
            vec![baseline]
        };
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
        let patched = !args.patched_bin.is_empty();
        for (i, path) in args.worker_bin.iter().chain(&args.patched_bin).enumerate() {
            let path = path.canonicalize()?;
            let response = dir.path().join(format!("extra-{i}"));
            checked(
                Command::new(&path)
                    .arg("--describe")
                    .stdout(fs::File::create_new(&response)?),
                30,
            )?;
            let desc: Description = read_response(&response)?;
            let kind = desc.kind(patched)?;
            let mut worker = Self::new(kind, &desc.name, &path, None, &desc.modes)?;
            ensure!(
                desc.unavailable.iter().all(|(m, s)| !desc.modes.contains(m)
                    && !s.trim().is_empty()
                    && s.len() <= 72
                    && !s.contains(['\n', '\r'])),
                "invalid output description"
            );
            worker.unavailable = desc.unavailable;
            if let Some(hash) = desc.libretro_sha256 {
                let core = targets
                    .iter_mut()
                    .find(|t| t.engine == "libretro" && t.hash == hash)
                    .context("direct host requires its original --core binary")?;
                worker.paired = Some(hash);
                core.pair(worker)?;
            } else {
                targets.push(worker);
            }
        }
        let mut names = std::collections::HashSet::new();
        let mut hashes = std::collections::HashSet::new();
        for t in &targets {
            ensure!(names.insert(&t.name), "duplicate engine: {}", t.name);
            if t.optional() {
                for file in std::iter::once(t).chain(t.direct.as_deref()) {
                    ensure!(hashes.insert(&file.hash), "duplicate binary: {}", t.name);
                }
            }
        }
        Ok(targets)
    }
    /// A companion can only fill gaps in its original library. Never
    /// replace working modes or combine two revisions under one label.
    fn pair(&mut self, host: Self) -> Result<()> {
        ensure!(
            self.engine == "libretro"
                && host.engine == "worker"
                && self.name == host.name
                && host.paired.as_ref() == Some(&self.hash)
                && self.direct.is_none()
                && self.hash != host.hash
                && host.modes.contains(&OutputMode::Raw)
                && host
                    .modes
                    .iter()
                    .all(|mode| matches!(mode, OutputMode::Raw | OutputMode::Rgb)
                        && !self.modes.contains(mode)),
            "mismatched or overlapping direct host for {}",
            self.name
        );
        self.direct = Some(Box::new(host));
        Ok(())
    }

    pub fn for_mode(&self, mode: OutputMode) -> &Self {
        self.direct
            .as_deref()
            .filter(|host| host.modes.contains(&mode))
            .unwrap_or(self)
    }

    pub fn check_pixels(&self) -> bool {
        self.engine == "bloodnes"
            || self.paired.is_some()
            || (self.engine == "patched" && self.name == "Mesen 0.9.9 patched")
    }

    pub fn verify_digest(&self) -> Result<()> {
        ensure!(
            digest(self.path())? == self.hash,
            "binary changed while measuring {}",
            self.name
        );
        if let Some(host) = &self.direct {
            host.verify_digest()?;
        }
        Ok(())
    }

    pub fn optional(&self) -> bool {
        matches!(self.engine, "libretro" | "worker" | "bloodnes" | "patched")
    }
    pub fn path(&self) -> &Path {
        self.library.as_deref().unwrap_or(&self.binary)
    }

    pub fn entry(&self, mode: OutputMode) -> Entry {
        let kind = match self.engine {
            "libretro" | "worker" | "patched" => self.engine,
            _ => "native",
        };
        let mut e = Entry {
            name: self.name.clone(),
            mode,
            kind: kind.into(),
            sha256: self.hash.clone(),
            libretro_sha256: self.paired.clone(),
            ..Default::default()
        };
        if !self.modes.contains(&mode) {
            let (status, reason) = match (self.engine, mode) {
                ("libretro", _) if self.name == "Mesen 0.9.9" => (
                    Status::Unsupported,
                    "This Mesen build always converts video and mixes audio.",
                ),
                ("libretro", OutputMode::State) if self.direct.is_some() => (
                    Status::Unsupported,
                    "The core still draws pixels when video output is disabled.",
                ),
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
                ("patched", _) => (Status::Unavailable, "Outside this patch’s scope."),
                ("worker", _) if self.unavailable.contains_key(&mode) => {
                    (Status::Unsupported, self.unavailable[&mode].as_str())
                }
                ("worker", _) => (
                    Status::Unavailable,
                    "This adapter does not expose this output.",
                ),
                _ => (
                    Status::Unavailable,
                    "This engine does not provide this output.",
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
            "bloodnes" | "worker" | "patched" => {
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

#[cfg(test)]
mod tests {
    use super::*;
    use OutputMode::*;
    fn host(kind: &'static str, modes: &[OutputMode]) -> Target {
        let mut t = Target::new(
            kind,
            "Example 1.0",
            &env::current_exe().unwrap(),
            None,
            modes,
        )
        .unwrap();
        t.hash = kind.into();
        if kind == "worker" {
            t.paired = Some("libretro".into());
        }
        t
    }
    #[test]
    fn never_pair_a_patched_binary_with_the_stock_core() {
        let mut desc = Description {
            name: "Mesen 0.9.9 patched".into(),
            modes: vec![OutputMode::State],
            libretro_sha256: None,
            unavailable: HashMap::new(),
        };
        assert_eq!(desc.kind(true).unwrap(), "patched");
        assert!(desc.kind(false).is_err());
        desc.libretro_sha256 = Some("a".repeat(64));
        assert!(desc.kind(true).is_err());
        desc.libretro_sha256 = None;
        desc.name = "Mesen 0.9.9".into();
        assert!(desc.kind(true).is_err());
        assert_eq!(desc.kind(false).unwrap(), "worker");
    }
    #[test]
    fn direct_workers_fill_only_missing_modes_from_their_own_build() {
        let mut core = host("libretro", &[Av]);
        let mut other = host("worker", &[Raw]);
        other.paired = Some("other".into());
        assert!(core.pair(other).is_err());
        assert!(core.pair(host("worker", &[Av, Raw])).is_err());
        assert!(core.pair(host("worker", &[State, Raw])).is_err());
        let mut renamed = host("worker", &[Raw]);
        renamed.name = "Other 1.0".into();
        assert!(core.pair(renamed).is_err());
        core.pair(host("worker", &[Raw, Rgb])).unwrap();
        assert!(core.pair(host("worker", &[Raw])).is_err());
        assert_eq!(core.for_mode(Av).entry(Av).kind, "libretro");
        assert_eq!(
            core.for_mode(State).entry(State).status,
            Status::Unsupported
        );
        for mode in [Raw, Rgb] {
            let worker = core.for_mode(mode);
            assert!(worker.check_pixels());
            let e = worker.entry(mode);
            assert_eq!(e.sha256, "worker");
            assert_eq!(e.libretro_sha256.as_deref(), Some("libretro"));
            assert_eq!(e.status, Status::Measured);
        }
    }
}
