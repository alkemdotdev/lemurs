//! One process per core per trial. Only the inner emulation loop contributes
//! to the measurement, including controller injection and the six-byte check.
mod libretro;
mod measure;
mod report;

use anyhow::{Context, Result, bail, ensure};
use clap::{Parser, Subcommand};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    time::{Duration, Instant, SystemTime},
};

#[derive(Parser)]
#[command(
    name = "bench-nesemu",
    about = "Compare NTSC NES cores on one scrolling test cartridge"
)]
struct Args {
    /// Timed pictures per fresh boot, after 24 completed interrupts.
    #[arg(long, default_value_t = 300, value_parser=clap::value_parser!(u32).range(1..=65511))]
    frames: u32,
    /// Repeat each engine this many times, rotating the order each round.
    #[arg(long, default_value_t = 3, value_parser=clap::value_parser!(u32).range(1..=31))]
    rounds: u32,
    /// Trusted libretro NES libraries to run as native code, in addition to the built-ins.
    #[arg(long="core", value_name="LIBRARY", num_args=1.., action=clap::ArgAction::Append)]
    cores: Vec<PathBuf>,
    /// Create a new directory with raw.json, summary.md and speed.svg.
    #[arg(long, value_name = "DIR")]
    out: Option<PathBuf>,
    #[command(subcommand)]
    worker: Option<Worker>,
}

#[derive(Subcommand)]
enum Worker {
    /// Internal child process. Never load libraries found by directory scan.
    #[command(hide = true)]
    Sample {
        engine: String,
        rom: PathBuf,
        result: PathBuf,
        library: Option<PathBuf>,
    },
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct Sample {
    name: String,
    elapsed_ns: u64,
    warmup: u32,
    width: u32,
    height: u32,
    audio_frames: u64,
    audio_rate_hz: f64,
    video_format: String,
}

#[derive(Default, Serialize)]
#[cfg_attr(test, derive(Deserialize))]
struct Entry {
    name: String,
    kind: String,
    sha256: String,
    samples: Vec<Sample>,
}

#[derive(Default, Serialize)]
#[cfg_attr(test, derive(Deserialize))]
struct Report {
    schema: u32,
    workload: String,
    rom_sha256: String,
    frames: u32,
    rounds: u32,
    platform: String,
    cpu: String,
    commit: String,
    dirty: bool,
    unix_seconds: u64,
    rustc: String,
    lean: String,
    engines: Vec<Entry>,
}

fn digest(file: &Path) -> Result<String> {
    let hash = Sha256::digest(fs::read(file).context("could not read benchmark input")?);
    Ok(hex::encode(hash))
}

fn label(text: &str) -> String {
    text.chars()
        .filter(|c| c.is_ascii_alphanumeric() || " .+-()".contains(*c))
        .take(40)
        .collect::<String>()
        .trim()
        .to_owned()
}

fn cpu_name() -> String {
    let cpu = if cfg!(target_os = "macos") {
        Command::new("sysctl")
            .args(["-n", "machdep.cpu.brand_string"])
            .output()
            .ok()
            .map(|out| String::from_utf8_lossy(&out.stdout).to_string())
    } else {
        fs::read_to_string("/proc/cpuinfo").ok().and_then(|s| {
            s.lines().find_map(|l| {
                let (k, v) = l.split_once(':')?;
                (k.trim() == "model name").then(|| v.trim().to_owned())
            })
        })
    };
    label(cpu.as_deref().unwrap_or("unknown"))
}

// Some cores write to stdout themselves. The private result file is the only
// protocol between a worker and its parent. A crashed or stuck core earns no time.
fn checked(command: &mut Command, seconds: u64) -> Result<()> {
    let mut worker = command.stdin(Stdio::null()).stdout(Stdio::null()).spawn()?;
    let start = Instant::now();
    loop {
        if let Some(exit) = worker.try_wait()? {
            ensure!(exit.success(), "worker exited with {exit}");
            return Ok(());
        }
        if start.elapsed() >= Duration::from_secs(seconds) {
            let _ = worker.kill();
            worker.wait()?;
            bail!("worker timed out after {seconds}s")
        }
        std::thread::sleep(Duration::from_millis(10));
    }
}

fn metadata(root: &Path, tool: &str, args: &[&str]) -> Result<String> {
    let out = Command::new(tool).args(args).current_dir(root).output()?;
    ensure!(out.status.success(), "could not read {tool} metadata");
    Ok(String::from_utf8(out.stdout)?.trim().to_owned())
}

struct Target {
    engine: &'static str,
    binary: PathBuf,
    library: Option<PathBuf>,
}

impl Target {
    fn sample(&self, frames: u32, rom: &Path, result: &Path) -> Result<Sample> {
        let mut cmd = Command::new(&self.binary);
        if self.engine == "lean" {
            cmd.arg("measure").arg(frames.to_string()).arg(result);
        } else {
            cmd.arg("--frames")
                .arg(frames.to_string())
                .arg("sample")
                .arg(self.engine)
                .arg(rom)
                .arg(result);
            if let Some(lib) = &self.library {
                cmd.arg(lib);
            }
        }
        checked(&mut cmd, 60 + u64::from(frames) / 2)?;
        let mut s: Sample = serde_json::from_slice(&fs::read(result)?)?;
        s.name = label(&s.name);
        ensure!(
            !s.name.is_empty()
                && s.elapsed_ns > 0
                && (24..=64).contains(&s.warmup)
                && s.width > 0
                && s.height > 0,
            "invalid measurement"
        );
        Ok(s)
    }
}

fn order(count: usize, round: usize) -> impl Iterator<Item = usize> {
    (0..count).map(move |i| (round + i) % count)
}

fn insert(entry: &mut Entry, s: Sample) -> Result<()> {
    if entry.kind == "libretro" {
        ensure!(
            s.audio_frames > 0 && s.audio_rate_hz > 0.,
            "{} produced no audio for this trial",
            s.name
        );
    }
    if let Some(first) = entry.samples.first() {
        ensure!(
            s.name == first.name
                && (s.width, s.height) == (first.width, first.height)
                && s.warmup == first.warmup
                && s.video_format == first.video_format
                && s.audio_rate_hz == first.audio_rate_hz,
            "{} changed core identity, output or boot alignment across trials",
            first.name
        );
    }
    entry.name = s.name.clone();
    entry.samples.push(s);
    Ok(())
}

fn main() -> Result<()> {
    let args = Args::parse();
    if let Some(Worker::Sample {
        engine,
        rom,
        result,
        library,
    }) = args.worker
    {
        let sample = measure::worker(&fs::read(rom)?, args.frames, &engine, library.as_deref())?;
        let file = fs::File::create_new(result)?;
        serde_json::to_writer(file, &sample)?;
        return Ok(());
    }
    ensure!(
        !cfg!(debug_assertions),
        "use cargo lemurs bench-nesemu or a release build"
    );
    if let Some(out) = &args.out {
        ensure!(!out.try_exists()?, "--out needs a new directory");
    }
    let root = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../..")
        .canonicalize()?;
    let mut libraries = Vec::new();
    for path in &args.cores {
        let file = path
            .canonicalize()
            .with_context(|| format!("cannot read {}", path.display()))?;
        ensure!(
            file.is_file() && !libraries.contains(&file),
            "expected distinct core files"
        );
        libraries.push(file);
    }
    let dir = tempfile::tempdir()?;
    let rom = dir.path().join("scene.nes");
    let lean = root
        .join(".lake/build/bin")
        .join(format!("bench-nesemu-lean{}", env::consts::EXE_SUFFIX));
    ensure!(
        Command::new("lake")
            .args(["--quiet", "build", "bench-nesemu-lean"])
            .current_dir(&root)
            .status()?
            .success(),
        "failed to build the Lean benchmark"
    );
    checked(Command::new(&lean).arg("image").arg(&rom), 30)?;
    let binary = env::current_exe()?;
    let mut targets = vec![Target {
        engine: "lean",
        binary: lean,
        library: None,
    }];
    for engine in ["native", "tetanes"] {
        targets.push(Target {
            engine,
            binary: binary.clone(),
            library: None,
        });
    }
    for lib in libraries {
        targets.push(Target {
            engine: "libretro",
            binary: binary.clone(),
            library: Some(lib),
        });
    }
    let mut report = Report {
        schema: 1,
        workload: "ntsc-scroll-v1".into(),
        frames: args.frames,
        rounds: args.rounds,
        rom_sha256: digest(&rom)?,
        platform: format!("{} {}", env::consts::OS, env::consts::ARCH),
        cpu: cpu_name(),
        unix_seconds: SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)?
            .as_secs(),
        commit: metadata(&root, "git", &["rev-parse", "HEAD"])?,
        dirty: !metadata(&root, "git", &["status", "--porcelain"])?.is_empty(),
        rustc: metadata(&root, "rustc", &["--version"])?,
        lean: fs::read_to_string(root.join("lean-toolchain"))?
            .trim()
            .to_owned(),
        engines: Vec::new(),
    };
    for t in &targets {
        let sha256 = digest(t.library.as_ref().unwrap_or(&t.binary))?;
        let kind = if t.library.is_some() {
            "libretro"
        } else {
            "native"
        }
        .into();
        ensure!(
            !report
                .engines
                .iter()
                .any(|e| e.kind == "libretro" && e.sha256 == sha256),
            "duplicate core binary"
        );
        report.engines.push(Entry {
            kind,
            sha256,
            ..Default::default()
        });
    }
    for round in 0..args.rounds {
        for i in order(targets.len(), round as usize) {
            let t = &targets[i];
            let file = dir.path().join(format!("{round}-{i}.json"));
            let label = t
                .library
                .as_deref()
                .and_then(|lib| lib.file_name())
                .and_then(|f| f.to_str())
                .unwrap_or(t.engine);
            let sample = t
                .sample(args.frames, &rom, &file)
                .with_context(|| format!("{label} trial {} failed", round + 1))?;
            insert(&mut report.engines[i], sample)?;
        }
    }
    for (i, (target, entry)) in targets.iter().zip(&report.engines).enumerate() {
        ensure!(
            digest(target.library.as_ref().unwrap_or(&target.binary))? == entry.sha256,
            "binary changed while measuring {}",
            entry.name
        );
        ensure!(
            !report.engines[..i]
                .iter()
                .any(|other| other.name == entry.name),
            "ambiguous duplicate core name {}",
            entry.name
        );
    }
    ensure!(
        digest(&rom)? == report.rom_sha256,
        "cartridge changed during measurement"
    );
    let (summary, svg) = report::render(&report);
    if let Some(out) = args.out {
        if let Some(parent) = out.parent() {
            fs::create_dir_all(parent)?;
        }
        fs::create_dir(&out)?;
        fs::write(
            out.join("raw.json"),
            serde_json::to_string_pretty(&report)? + "\n",
        )?;
        fs::write(out.join("summary.md"), &summary)?;
        fs::write(out.join("speed.svg"), svg)?;
    }
    print!("{summary}");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rotation_places_each_engine_first() {
        assert_eq!(order(4, 0).collect::<Vec<_>>(), [0, 1, 2, 3]);
        assert_eq!(order(4, 3).collect::<Vec<_>>(), [3, 0, 1, 2]);
        assert_eq!(order(4, 4).collect::<Vec<_>>(), [0, 1, 2, 3]);
    }
    #[test]
    fn reject_silent_libretro_trials() {
        let mut e = Entry {
            kind: "libretro".into(),
            ..Default::default()
        };
        assert!(
            insert(
                &mut e,
                Sample {
                    audio_rate_hz: 48000.,
                    ..Default::default()
                }
            )
            .is_err()
        );
    }
    #[test]
    fn reject_inconsistent_repeats() {
        let mut e = Entry::default();
        insert(
            &mut e,
            Sample {
                width: 256,
                ..Default::default()
            },
        )
        .unwrap();
        assert!(
            insert(
                &mut e,
                Sample {
                    width: 240,
                    ..Default::default()
                }
            )
            .is_err()
        );
        assert_eq!(e.samples.len(), 1);
    }
    #[test]
    fn reject_empty_and_overflowing_intervals() {
        for args in [["--frames", "0"], ["--rounds", "0"], ["--frames", "65512"]] {
            assert!(Args::try_parse_from(["bench", args[0], args[1]]).is_err());
        }
    }
}
