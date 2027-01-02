//! One process per core per trial. Only the inner emulation loop contributes
//! to the measurement, including controller injection and the six-byte check.
use bench_nesemu::libretro;
mod measure;
mod report;

use anyhow::{Context, Result, bail, ensure};
use clap::{Parser, Subcommand, ValueEnum};

use sha2::{Digest, Sha256};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    time::{Duration, Instant, SystemTime},
};

const BASELINE: &str = "TetaNES 1.0.0";
const NATIVE: &str = "Lemurs native";
const EVENT_DRIVEN: &str = "Lemurs event-driven";
const BLOODNES: &str = "BloodNES 1fb0938";

mod contract;
mod runner;
mod throughput;
use contract::{Case, Entry, OutputMode, Report, Sample, Status};
use runner::Target;

#[derive(Parser)]
#[command(
    name = "bench-nesemu",
    about = "Compare NTSC NES emulator speed against TetaNES"
)]
struct Args {
    /// Select a cartridge (scroll, background, sprites, cpu, dma, palette, audio).
    /// The legacy "headless" case is equivalent to --case scroll --mode state.
    #[arg(long)]
    case: Option<String>,
    /// Compare only engines producing this output. Default: every mode.
    #[arg(long, value_enum)]
    mode: Option<OutputMode>,
    /// Additional trusted NES worker executables, each supporting --describe.
    #[arg(long, num_args=1.., action=clap::ArgAction::Append)]
    worker_bin: Vec<PathBuf>,
    /// Time only patched workers and a fresh TetaNES baseline in a separate report.
    #[arg(long, num_args=1.., action=clap::ArgAction::Append, conflicts_with_all=["worker_bin", "cores", "bloodnes"])]
    patched_bin: Vec<PathBuf>,
    /// Preserve optional timed trial failures. Setup and correctness checks stay strict.
    #[arg(long)]
    keep_going: bool,
    /// Timed pictures per fresh boot, after 24 completed interrupts.
    #[arg(long, default_value_t = 120, value_parser=clap::value_parser!(u32).range(1..=65511))]
    frames: u32,
    /// Repeat each engine this many times, rotating the order each round.
    #[arg(long, default_value_t = 3, value_parser=clap::value_parser!(u32).range(1..=31))]
    rounds: u32,
    /// Play this many games at once instead of one. Give several counts to compare.
    #[arg(long, value_name="GAMES", num_args=1.., value_parser=clap::value_parser!(u32).range(1..=4096), conflicts_with="frames")]
    streams: Vec<u32>,
    /// Trusted libretro NES libraries to run as native code, in addition to the built-ins.
    #[arg(long="core", value_name="LIBRARY", num_args=1.., action=clap::ArgAction::Append)]
    cores: Vec<PathBuf>,
    /// Trusted executable built by benchmarks/nesemu/build_bloodnes.py. Video cases only.
    #[arg(long, value_name = "WORKER")]
    bloodnes: Option<PathBuf>,
    /// Save a summary and one folder per scene with raw.json, Markdown and one SVG per output.
    #[arg(long, value_name = "DIR")]
    out: Option<PathBuf>,
    #[command(subcommand)]
    worker: Option<Worker>,
}

#[derive(Subcommand)]
enum Worker {
    /// Ask a core which output requests it honors in a fresh process.
    #[command(hide = true)]
    Probe {
        library: PathBuf,
        rom: PathBuf,
        result: PathBuf,
    },
    /// Internal child process. Never load libraries found by directory scan.
    #[command(hide = true)]
    Sample {
        engine: String,
        rom: PathBuf,
        result: PathBuf,
        library: Option<PathBuf>,
    },
}

fn digest(file: &Path) -> Result<String> {
    let hash = Sha256::digest(fs::read(file).context("could not read benchmark input")?);
    Ok(hex::encode(hash))
}

fn label(text: &str) -> String {
    text.chars()
        .filter(|c| c.is_ascii_alphanumeric() || " .+-()".contains(*c))
        .take(48) // The longest name that an x86 processor reports.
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
    let mut worker = command.stdin(Stdio::null()).spawn()?;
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

/// The Lean worker generates pixels only for the public benchmark scenes.
/// Discard the file after verification. A mismatch prevents any timing report.
fn check_pixels(
    lean: &Path,
    workers: &[&Target],
    case: Case,
    frames: u32,
    rom: &Path,
    dir: &Path,
) -> Result<u32> {
    let count = frames.min(600);
    let expected = dir.join("lean.pixels");

    checked(
        Command::new(lean)
            .arg("pixels")
            .arg(case.id())
            .arg(count.to_string())
            .arg(&expected),
        60 + u64::from(count) / 2,
    )?;
    ensure!(
        expected.metadata()?.len() == u64::from(count) * 256 * 240,
        "incomplete Lean video"
    );
    for (index, worker) in workers.iter().enumerate() {
        let receipt = dir.join(format!("comparison-{index}.txt"));
        checked(
            Command::new(worker.path())
                .arg(rom)
                .arg(count.to_string())
                .arg(&expected)
                .stdout(fs::File::create_new(&receipt)?),
            90,
        )
        .with_context(|| format!("{} color check", worker.name))?;
        ensure!(
            receipt.metadata()?.len() < 80
                && fs::read_to_string(receipt)? == format!("matched {count} frames\n"),
            "missing {} pixel comparison result",
            worker.name
        );
    }
    Ok(count)
}

fn selection(args: &Args) -> Result<(Vec<Case>, Vec<OutputMode>)> {
    if args.case.as_deref() == Some("headless") {
        ensure!(
            args.mode.is_none_or(|m| m == OutputMode::State),
            "--case headless only supports --mode state"
        );
        return Ok((vec![Case::Scroll], vec![OutputMode::State]));
    }
    let cases = match &args.case {
        None => Case::value_variants().to_vec(),
        Some(name) => vec![Case::from_str(name, false).map_err(anyhow::Error::msg)?],
    };
    let modes = match args.mode {
        Some(mode) => vec![mode],
        None => OutputMode::value_variants().to_vec(),
    };
    Ok((cases, modes))
}

fn main() -> Result<()> {
    let args = Args::parse();
    if let Some(work) = args.worker {
        let mode = args.mode.context("missing worker output mode")?;
        match work {
            Worker::Sample {
                engine,
                rom,
                result,
                library,
            } => {
                let sample = measure::worker(
                    &fs::read(rom)?,
                    args.frames,
                    &engine,
                    library.as_deref(),
                    mode,
                )?;
                serde_json::to_writer(fs::File::create_new(result)?, &sample)?;
            }
            Worker::Probe {
                library,
                rom,
                result,
            } => runner::probe(&library, &rom, mode, &result)?,
        }
        return Ok(());
    }
    let (cases, modes) = selection(&args)?;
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
    let targets = Target::discover(&args, &lean)?;
    // Record the checkout that produced the workers once, before --out
    // itself can add untracked files. Recheck binary hashes after every case.
    let revision = Revision {
        commit: metadata(&root, "git", &["rev-parse", "HEAD"])?,
        dirty: !metadata(&root, "git", &["status", "--porcelain"])?.is_empty(),
        rustc: metadata(&root, "rustc", &["--version"])?,
        lean: fs::read_to_string(root.join("lean-toolchain"))?
            .trim()
            .into(),
    };
    if let Some(out) = &args.out {
        if let Some(parent) = out.parent() {
            fs::create_dir_all(parent)?;
        }
        fs::create_dir(out)?;
    }
    if !args.streams.is_empty() {
        return throughput::run(&args, &lean, &targets, &cases, &modes, &revision);
    }
    let mut results = Vec::new();
    for case in cases {
        eprintln!(
            "NES · {} · {} engines · {} trials of {} frames",
            case.title(),
            targets.len(),
            args.rounds,
            args.frames
        );
        let report = benchmark(&revision, &lean, &targets, case, &modes, &args)
            .with_context(|| format!("{} benchmark failed", case.id()))?;
        if let Some(out) = &args.out {
            let dir = out.join(case.id());
            fs::create_dir(&dir)?;
            fs::write(
                dir.join("raw.json"),
                serde_json::to_string_pretty(&report)? + "\n",
            )?;
            for &mode in &modes {
                let (md, svg) = report::render(case, mode, &report)?;
                fs::write(dir.join(format!("{}.md", mode.id())), md)?;
                fs::write(dir.join(format!("{}.svg", mode.id())), svg)?;
            }
        }
        results.push((case, report));
    }
    let summary = report::summary(&results)?;
    if let Some(out) = &args.out {
        fs::write(out.join("summary.md"), &summary)?;
    }
    print!("{summary}");
    Ok(())
}

fn order(count: usize, round: usize) -> impl Iterator<Item = usize> {
    (0..count).map(move |i| (round + i) % count)
}

struct Revision {
    commit: String,
    dirty: bool,
    lean: String,
    rustc: String,
}

fn benchmark(
    revision: &Revision,
    lean: &Path,
    targets: &[Target],
    case: Case,
    modes: &[OutputMode],
    args: &Args,
) -> Result<Report> {
    let dir = tempfile::tempdir()?;
    let rom = dir.path().join("scene.nes");
    checked(Command::new(lean).arg("image").arg(case.id()).arg(&rom), 30)?;
    fs::write(
        rom.with_extension("rgb"),
        lemurs_nes_tetanes::Frame::NTSC_PALETTE,
    )?;
    let mut report = Report {
        schema: 2,
        native_audio: true,
        workload: format!("ntsc-{}-v1", case.id()),
        baseline: BASELINE.into(),
        frames: args.frames,
        rounds: args.rounds,
        rom_sha256: digest(&rom)?,
        platform: format!("{} {}", env::consts::OS, env::consts::ARCH),
        cpu: cpu_name(),
        unix_seconds: SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)?
            .as_secs(),
        commit: revision.commit.clone(),
        dirty: revision.dirty,
        rustc: revision.rustc.clone(),
        lean: revision.lean.clone(),
        engines: Vec::new(),
    };
    // A separate cold boot prevents pixel comparison from contaminating any
    // timed interval. It also gates RGB and AV when raw timing was not requested.
    let pixel_checks: Vec<_> = targets
        .iter()
        .filter(|t| {
            modes
                .iter()
                .any(|&m| m != OutputMode::State && t.for_mode(m).check_pixels())
        })
        .map(|t| t.for_mode(OutputMode::Raw))
        .collect();
    let compared = if pixel_checks.is_empty() {
        None
    } else {
        Some(check_pixels(
            lean,
            &pixel_checks,
            case,
            args.frames,
            &rom,
            dir.path(),
        )?)
    };
    for &mode in modes {
        let selected: Vec<_> = targets.iter().map(|t| t.for_mode(mode)).collect();
        let mut entries: Vec<_> = selected.iter().map(|t| t.entry(mode)).collect();
        let enabled: Vec<_> = entries
            .iter()
            .enumerate()
            .filter_map(|(i, e)| (e.status == Status::Measured).then_some(i))
            .collect();
        eprintln!("  {} · {} eligible", mode.title(), enabled.len());
        for round in 0..args.rounds {
            for index in order(enabled.len(), round as usize) {
                let i = enabled[index];
                let entry = &mut entries[i];
                if entry.status != Status::Measured {
                    continue;
                }
                let target = selected[i];
                let file = dir.path().join(format!("{}-{round}-{i}.json", mode.id()));
                let trial = target
                    .sample(case, mode, args.frames, &rom, &file)
                    .and_then(|sample| entry.record(sample, case, args.frames))
                    .with_context(|| {
                        format!("{} · {} · trial {}", target.name, mode.title(), round + 1)
                    });
                if let Err(error) = trial {
                    if !args.keep_going || !target.optional() {
                        return Err(error);
                    }
                    eprintln!("{error:#}");
                    entry.invalidate(
                        Status::Failed,
                        &format!(
                            "Trial {} failed the {} check. No time recorded.",
                            round + 1,
                            mode.title()
                        ),
                    );
                }
            }
        }
        if mode == OutputMode::Raw {
            for (target, entry) in selected.iter().zip(&mut entries) {
                if target.check_pixels() && entry.status == Status::Measured {
                    entry.compared_frames = compared;
                }
            }
        }
        report.engines.extend(entries);
    }
    for t in targets {
        t.verify_digest()?;
    }
    ensure!(
        digest(&rom)? == report.rom_sha256,
        "cartridge changed during measurement"
    );
    Ok(report)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn headless_still_selects_the_combined_cartridge_only() {
        let args = Args::try_parse_from(["bench", "--case", "headless"]).unwrap();
        assert_eq!(
            selection(&args).unwrap(),
            (vec![Case::Scroll], vec![OutputMode::State])
        );
        assert!(
            selection(&Args {
                mode: Some(OutputMode::Av),
                ..args
            })
            .is_err()
        );
    }
    #[test]
    fn keep_patched_workers_separate_from_stock() {
        for flag in ["--worker-bin", "--core", "--bloodnes"] {
            assert!(
                Args::try_parse_from(["bench", "--patched-bin", "candidate", flag, "stock"])
                    .is_err()
            );
        }
        let args = Args::try_parse_from(["bench", "--patched-bin", "a", "b"]).unwrap();
        assert_eq!(args.patched_bin.len(), 2);
    }
    #[test]
    fn rotation_places_each_engine_first() {
        assert_eq!(order(4, 0).collect::<Vec<_>>(), [0, 1, 2, 3]);
        assert_eq!(order(4, 3).collect::<Vec<_>>(), [3, 0, 1, 2]);
        assert_eq!(order(4, 4).collect::<Vec<_>>(), [0, 1, 2, 3]);
    }
    #[test]
    fn reject_empty_and_overflowing_intervals() {
        for args in [["--frames", "0"], ["--rounds", "0"], ["--frames", "65512"]] {
            assert!(Args::try_parse_from(["bench", args[0], args[1]]).is_err());
        }
    }
}

#[cfg(test)]
#[path = "../../../../../infra/cli_reference.rs"]
mod cli_reference;

#[test]
fn cli_reference_matches_the_parser() {
    use clap::CommandFactory;
    cli_reference::check(Args::command(), "lemurs bench-nesemu");
}
