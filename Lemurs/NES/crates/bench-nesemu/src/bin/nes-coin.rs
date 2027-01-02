//! One cold run of the pinned AccuracyCoin menu test. Scoring follows
//! Lemurs/NES/Accuracy.lean, including alternate passes and the skip marker.
use anyhow::{Context, Result, ensure};
use bench_nesemu::libretro::Retro;
use clap::{Parser, Subcommand};
use lemurs_nes_accelerator::Machine;
use lemurs_nes_tetanes::Nes;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    fs,
    io::Write,
    path::PathBuf,
    process::{Command, ExitCode},
};

const ROM: &str = "f85ef400ac80ef827934bdb700040edf3185fa2f2f0f3333e719293dcfc57c0f";
const COUNT: u8 = 147;
const TABLE: std::ops::Range<usize> = 0x403..0x499;

#[derive(Parser)]
#[command(about = "Score AccuracyCoin on one engine. Only run trusted workers and libraries.")]
struct Args {
    image: PathBuf,
    /// Write a fresh JSON report, including failures and timeouts.
    #[arg(long)]
    out: PathBuf,
    #[arg(long, default_value_t = 8000, value_parser=clap::value_parser!(u32).range(1..=8000))]
    frames: u32,
    #[command(subcommand)]
    engine: Engine,
}

#[derive(Subcommand)]
enum Engine {
    Native,
    EventDriven,
    Tetanes,
    /// Path to the compiled Lean nes-accuracy executable.
    Lean {
        executable: PathBuf,
    },
    /// A trusted libretro API v1 library.
    Libretro {
        library: PathBuf,
    },
    /// test-bloodnes or another external worker with --describe and --coin support.
    Worker {
        executable: PathBuf,
    },
}

#[derive(Serialize, PartialEq, Debug)]
#[serde(rename_all = "lowercase")]
enum Verdict {
    Pass,
    Fail,
    Skip,
}

#[derive(Serialize, Debug)]
struct Test {
    address: String,
    status: Verdict,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<u8>,
}

fn slots() -> impl Iterator<Item = usize> {
    TABLE.filter(|addr| !matches!(addr, 0x418 | 0x421 | 0x464))
}

#[derive(Debug)]
struct Run {
    frames: u32,
    tests: Vec<Test>,
    reason: Option<&'static str>,
}
impl Run {
    fn stopped(frames: u32, reason: &'static str) -> Self {
        Self {
            frames,
            tests: vec![],
            reason: Some(reason),
        }
    }
    fn status(&self) -> &'static str {
        match self.reason {
            Some("worker-error") => "worker-error",
            Some(_) => "timeout",
            None if self.count(Verdict::Pass) == usize::from(COUNT) => "pass",
            None => "fail",
        }
    }
    fn count(&self, v: Verdict) -> usize {
        self.tests.iter().filter(|t| t.status == v).count()
    }
    fn tally(frames: u32, table: &[u8], passed: u8, skipped: u8) -> Result<Self> {
        ensure!(table.len() == TABLE.len(), "truncated table");
        let mut tests = Vec::with_capacity(COUNT.into());
        for addr in slots() {
            let raw = table[addr - TABLE.start];
            let (status, error) = match raw {
                0xff => (Verdict::Skip, None),
                n if n & 3 == 1 => (Verdict::Pass, None),
                n if n & 3 == 2 => (Verdict::Fail, Some(n >> 2)),
                _ => anyhow::bail!("invalid verdict at {addr:#06x}: {raw:#04x}"),
            };
            tests.push(Test {
                address: format!("${addr:04X}"),
                status,
                error,
            });
        }
        let run = Self {
            frames,
            tests,
            reason: None,
        };
        ensure!(
            run.count(Verdict::Pass) == passed as usize
                && run.count(Verdict::Skip) == skipped as usize,
            "result table disagrees with the menu's pass or skip total"
        );
        Ok(run)
    }
}

// Only accept a result after seeing run-all. Two consecutive completed
// pictures must show the same table, including unscored slots.
fn observe(limit: u32, mut advance: impl FnMut(u8) -> Result<Vec<u8>>) -> Result<Run> {
    let mut started = false;
    let mut previous = None;
    for frame in 1..=limit {
        let pad = if matches!(frame, 58 | 59) { 8 } else { 0 };
        let row = advance(pad).with_context(|| format!("frame {frame}"))?;
        let [running, total, passed, skipped, table @ ..] = row.as_slice() else {
            anyhow::bail!("truncated menu at frame {frame}");
        };
        started |= frame >= 58 && *running == 1;
        if !started || *running != 0 || *total != COUNT {
            previous = None;
            continue;
        }
        ensure!(
            table.len() == TABLE.len(),
            "invalid table length at frame {frame}"
        );
        if previous.as_deref() == Some(table) {
            return Run::tally(frame, table, *passed, *skipped)
                .with_context(|| format!("frame {frame}"));
        }
        previous = Some(table.to_vec());
    }
    Ok(Run::stopped(
        limit,
        if started {
            "no-stable-result"
        } else {
            "no-start"
        },
    ))
}

fn menu(ram: &[u8]) -> Vec<u8> {
    let mut row = vec![ram[0x35], ram[0x37], ram[0x38], ram[0x3f]];
    if row[0] == 0 && row[1] == COUNT {
        row.extend_from_slice(&ram[TABLE]);
    }
    row
}

fn external(output: &[u8], limit: u32, success: bool) -> Result<Run> {
    let text = std::str::from_utf8(output)?;
    let received = text.lines().count();
    if !success {
        // No score survives an emulator error, even if it printed a partial
        // results screen. Keep stderr out of portable reports.
        ensure!(received <= limit as usize, "too many observations");
        for line in text.lines() {
            let row: Vec<u8> = serde_json::from_str(line)?;
            ensure!(matches!(row.len(), 4 | 154), "invalid observation");
        }
        return Ok(Run::stopped(received as u32, "worker-error"));
    }
    ensure!(
        received == limit as usize,
        "expected one menu observation per frame"
    );
    let mut lines = text.lines();
    observe(limit, |_| {
        Ok(serde_json::from_str(
            lines.next().context("missing observation")?,
        )?)
    })
}

fn git(args: &[&str]) -> Result<String> {
    let result = Command::new("git").args(args).output()?;
    ensure!(result.status.success(), "cannot identify checkout");
    Ok(String::from_utf8(result.stdout)?.trim().into())
}

fn sha(bytes: &[u8]) -> String {
    hex::encode(Sha256::digest(bytes))
}

fn run(args: &Args, rom: &[u8]) -> Result<(String, String, Run)> {
    let limit = args.frames;
    let (name, run) = match &args.engine {
        Engine::Native | Engine::EventDriven => {
            let (key, machine) = match args.engine {
                Engine::EventDriven => ("event-driven", Machine::load_event_driven(rom)),
                _ => ("native", Machine::load(rom)),
            };
            let mut m = machine.map_err(anyhow::Error::msg)?;
            let result = observe(limit, |pad| {
                Ok(menu(m.run_frame([pad, 0]).map_err(anyhow::Error::msg)?.ram))
            })?;
            return Ok((key.into(), format!("Lemurs {key}"), result));
        }
        Engine::Tetanes => {
            let mut m = Nes::new(rom)?;
            let result = observe(limit, |pad| {
                m.step(pad)?;
                Ok(menu(m.wram()))
            })?;
            ("TetaNES 1.0.0".into(), result)
        }
        Engine::Libretro { library } => {
            // SAFETY: The user explicitly supplies a trusted API v1 library.
            // Each process owns one instance and reads RAM between frames.
            let mut m = unsafe { Retro::load(library, rom) }?;
            let result = observe(limit, |pad| {
                m.run_diagnostic(pad)?;
                Ok(menu(m.ram()?))
            })?;
            (m.name(), result)
        }
        Engine::Worker { executable } => {
            let identity = Command::new(executable).arg("--describe").output()?;
            ensure!(
                identity.status.success(),
                "worker failed to describe itself"
            );
            let info: serde_json::Value = serde_json::from_slice(&identity.stdout)?;
            let name = info["name"]
                .as_str()
                .context("missing worker name")?
                .to_owned();
            let result = Command::new(executable)
                .arg(&args.image)
                .arg(limit.to_string())
                .arg("--coin")
                .output()?;
            if !result.status.success() {
                eprintln!("{name} exited with {}", result.status);
            }
            (
                name,
                external(&result.stdout, limit, result.status.success())?,
            )
        }
        Engine::Lean { executable } => {
            // The reference validates every slot itself. Only an all-pass
            // receipt identifies every individual verdict unambiguously.
            let result = Command::new(executable)
                .arg(&args.image)
                .arg(limit.to_string())
                .output()?;
            let text = std::str::from_utf8(&result.stdout)?.trim();
            let run = if !result.status.success()
                && std::str::from_utf8(&result.stderr)?.trim()
                    == format!("timeout after {limit} frames")
            {
                Run::stopped(limit, "frame-limit")
            } else {
                ensure!(
                    result.status.success(),
                    "Lean did not report a clean suite: {text}"
                );
                let frames: u32 = text
                    .strip_suffix("f, 147 passed, 0 failed, 0 skipped")
                    .context("invalid Lean result")?
                    .parse()?;
                ensure!((60..=limit).contains(&frames), "invalid Lean finish frame");
                Run {
                    frames,
                    reason: None,
                    tests: slots()
                        .map(|addr| Test {
                            address: format!("${addr:04X}"),
                            status: Verdict::Pass,
                            error: None,
                        })
                        .collect(),
                }
            };
            return Ok(("lean".into(), "Lemurs Lean".into(), run));
        }
    };
    let key = name
        .split_whitespace()
        .next()
        .context("missing engine name")?
        .to_ascii_lowercase();
    Ok((key, name, run))
}

fn main() -> Result<ExitCode> {
    let args = Args::parse();
    ensure!(
        args.image.is_file() && args.image.metadata()?.len() == 40976,
        "expected a 40,976-byte AccuracyCoin image"
    );
    let rom = fs::read(&args.image)?;
    ensure!(
        sha(&rom) == ROM,
        "incorrect AccuracyCoin image, expected SHA-256 {ROM}"
    );
    ensure!(!args.out.try_exists()?, "choose a new output file");
    let binary = match &args.engine {
        Engine::Libretro { library } => library.clone(),
        Engine::Worker { executable } | Engine::Lean { executable } => executable.clone(),
        _ => std::env::current_exe()?,
    };
    let executable_sha256 = sha(&fs::read(&binary)?);
    let (engine, name, run) = run(&args, &rom)?;
    ensure!(
        sha(&fs::read(&binary)?) == executable_sha256,
        "engine changed during playback"
    );
    ensure!(
        sha(&fs::read(&args.image)?) == ROM,
        "image changed during playback"
    );
    let passed = run.count(Verdict::Pass);
    let failed = run.count(Verdict::Fail);
    let skipped = run.count(Verdict::Skip);
    let missing = usize::from(COUNT) - run.tests.len();
    let status = run.status();
    let report = serde_json::json!({
        "engine": engine, "name": name, "rom_sha256": ROM,
        "profile": "NTSC, cold boot, Start on frames 58 and 59, second pad neutral",
        "revision": git(&["rev-parse", "HEAD"])?,
        "dirty": !git(&["status", "--porcelain"])?.is_empty(),
        "executable_sha256": executable_sha256,
        "total": COUNT, "passed": passed, "failed": failed, "skipped": skipped,
        "missing": missing, "frames": run.frames, "max_frames": args.frames,
        "status": status, "reason": run.reason, "tests": run.tests
    });
    let mut file = fs::File::create_new(&args.out)?;
    writeln!(file, "{report}")?;
    println!(
        "{name} ({status}): {} frames, {passed} passed, {failed} failed, {skipped} skipped, {missing} missing",
        run.frames
    );
    Ok(if status == "pass" {
        ExitCode::SUCCESS
    } else {
        ExitCode::FAILURE
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn matches_lean_slot_rules_and_menu_totals() {
        let mut table = [1; 150];
        for hole in [0x418, 0x421, 0x464] {
            table[hole - TABLE.start] = 0;
        }
        table[0x47f - TABLE.start] = 5;
        let all = Run::tally(200, &table, 147, 0).unwrap();
        assert_eq!(all.status(), "pass");
        assert_eq!(all.tests.len(), 147);
        assert_eq!(all.tests.first().unwrap().address, "$0403");
        assert_eq!(all.tests.last().unwrap().address, "$0498");
        for invalid in [0, 3, 4, 7] {
            table[0] = invalid;
            assert!(Run::tally(200, &table, 146, 0).is_err());
        }
        table[0] = 6;
        assert!(Run::tally(200, &table, 147, 0).is_err());
        table[1] = 0xff;
        assert!(Run::tally(200, &table, 145, 0).is_err());
        let bad = Run::tally(200, &table, 145, 1).unwrap();
        assert_eq!(bad.status(), "fail");
        assert_eq!(bad.count(Verdict::Skip), 1);
        assert_eq!(bad.tests[0].error, Some(1));
        assert_eq!(bad.tests[1].status, Verdict::Skip);
    }

    #[test]
    fn needs_start_and_two_consecutive_complete_matching_tables() {
        let mut calls = 0;
        let mut sample = |pad| {
            calls += 1;
            assert_eq!(pad, if matches!(calls, 58 | 59) { 8 } else { 0 });
            let mut ram = [0; 2048];
            ram[0x35] = u8::from(calls == 58);
            ram[0x37] = if calls == 61 { 146 } else { 147 };
            ram[0x38] = 147;
            ram[TABLE].fill(1);
            if calls == 60 {
                ram[0x409] = 5;
            }
            Ok(menu(&ram))
        };
        let run = observe(65, &mut sample).unwrap();
        assert_eq!(run.frames, 63);
        assert_eq!(run.status(), "pass");
        let timeout = observe(80, |_| Ok(vec![0, 147, 147, 0])).unwrap();
        assert_eq!(timeout.reason, Some("no-start"));
        assert!(timeout.tests.is_empty());
    }

    #[test]
    fn incomplete_and_failed_observations_never_earn_passes() {
        let trace = b"[0,0,0,0]\n[1,0,0,0]\n";
        assert!(external(trace, 5, true).is_err());
        assert!(external(b"[]", 1, true).is_err());
        let bad = external(trace, 5, false).unwrap();
        assert_eq!(bad.status(), "worker-error");
        assert_eq!(bad.frames, 2);
        assert!(bad.tests.is_empty());
    }
}
