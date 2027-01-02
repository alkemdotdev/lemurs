//! Many games at once. Every stream is one game in its own process, exactly as
//! in the single-stream report, so the two differ only in how busy the host is.
use crate::{
    Args, BASELINE, Case, Entry, OutputMode, Revision, Sample, Status, checked, cpu_name, digest,
    order, report, runner::Target,
};
use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashSet,
    env, fs,
    path::Path,
    process::Command,
    sync::atomic::{AtomicU32, Ordering::SeqCst},
    thread,
    time::SystemTime,
};

/// NTSC pictures alternate between 29,780 and 29,781 CPU cycles while drawing.
pub const CYCLES_PER_FRAME: f64 = 29_780.5;
/// Aim for half a second per run. Startup is never timed, and a longer run
/// would only repeat the same scene.
const SECONDS: f64 = 0.5;
const SHORTEST: u32 = 24;
const LONGEST: u32 = 65_511;

#[derive(Serialize, Deserialize)]
pub struct Throughput {
    pub schema: u32,
    pub workload: String,
    pub rom_sha256: String,
    pub platform: String,
    pub cpu: String,
    /// Physical cores and hardware threads that this process may use.
    pub cores: u32,
    pub threads: u32,
    pub rounds: u32,
    pub commit: String,
    pub dirty: bool,
    pub unix_seconds: u64,
    pub rustc: String,
    pub lean: String,
    pub engines: Vec<Engine>,
}

#[derive(Serialize, Deserialize)]
pub struct Engine {
    pub name: String,
    pub sha256: String,
    pub mode: OutputMode,
    pub status: Status,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reason: Option<String>,
    pub loads: Vec<Load>,
}

/// One number of simultaneous streams. Each trial lists every stream's time.
#[derive(Serialize, Deserialize)]
pub struct Load {
    pub streams: u32,
    pub frames: u32,
    pub trials_ns: Vec<Vec<u64>>,
}

impl Load {
    /// The streams play at the same time, so their speeds add up.
    fn total(&self, trial: &[u64]) -> f64 {
        trial
            .iter()
            .map(|&ns| f64::from(self.frames) * 1e9 / ns as f64)
            .sum()
    }

    /// The median trial's frames per second over all streams.
    pub fn frames_per_second(&self) -> f64 {
        let mut totals: Vec<_> = self.trials_ns.iter().map(|t| self.total(t)).collect();
        totals.sort_by(f64::total_cmp);
        let n = totals.len();
        (totals[(n - 1) / 2] + totals[n / 2]) / 2.
    }

    /// Streams beyond the number of cores share them.
    pub fn per_core(&self, cores: u32) -> f64 {
        self.frames_per_second() / f64::from(self.streams.min(cores))
    }
}

/// Count cores and threads under the current affinity. A share per core needs
/// real cores, because two threads of one core compete for the same hardware.
pub fn processors() -> (u32, u32) {
    let threads = thread::available_parallelism().map_or(1, |n| n.get() as u32);
    let cores = if cfg!(target_os = "macos") {
        Command::new("sysctl")
            .args(["-n", "hw.physicalcpu"])
            .output()
            .ok()
            .and_then(|out| String::from_utf8_lossy(&out.stdout).trim().parse().ok())
    } else {
        fs::read_to_string("/proc/self/status")
            .ok()
            .and_then(|status| {
                let allowed = status
                    .lines()
                    .find_map(|l| l.strip_prefix("Cpus_allowed_list:"))?;
                let siblings: HashSet<String> = numbers(allowed.trim())?
                    .into_iter()
                    .filter_map(|cpu| {
                        fs::read_to_string(format!(
                            "/sys/devices/system/cpu/cpu{cpu}/topology/thread_siblings_list"
                        ))
                        .ok()
                    })
                    .collect();
                u32::try_from(siblings.len()).ok().filter(|&n| n > 0)
            })
    };
    (cores.unwrap_or(threads).min(threads), threads)
}

/// Expand a Linux CPU list such as `0-3,8`.
fn numbers(list: &str) -> Option<Vec<u32>> {
    let mut all = Vec::new();
    for part in list.split(',') {
        let (first, last) = part.split_once('-').unwrap_or((part, part));
        all.extend(first.parse::<u32>().ok()?..=last.parse().ok()?);
    }
    Some(all)
}

/// Find how many frames one game plays in half a second. Engines differ by a
/// factor of 1,000, so start short and extend runs that end too soon to judge.
fn half_a_second(play: impl Fn(u32) -> Result<f64>) -> Result<u32> {
    let mut frames = SHORTEST;
    loop {
        let seconds = play(frames)?;
        if seconds > SECONDS / 10. || frames == LONGEST {
            let wanted = f64::from(frames) * SECONDS / seconds;
            return Ok((wanted as u32).clamp(SHORTEST, LONGEST));
        }
        frames = (frames * 16).min(LONGEST);
    }
}

/// Keep `streams` games busy and return one timed run of each.
///
/// A stream plays until all others have finished a first run, then plays the run
/// that counts, then keeps playing until every counted run is over. No counted
/// run can profit from an idle neighbor at either end.
fn together(streams: u32, play: impl Fn(u32, u32) -> Result<Sample> + Sync) -> Result<Vec<Sample>> {
    let (ready, done) = (AtomicU32::new(0), AtomicU32::new(0));
    let stream = |id: u32| {
        let mut run = 0;
        let mut next = || {
            run += 1;
            play(id, run)
        };
        let mut result = next();
        ready.fetch_add(1, SeqCst);
        while result.is_ok() && ready.load(SeqCst) < streams {
            result = next();
        }
        if result.is_ok() {
            result = next();
        }
        done.fetch_add(1, SeqCst);
        while result.is_ok() && done.load(SeqCst) < streams {
            if let Err(error) = next() {
                result = Err(error);
            }
        }
        result
    };
    thread::scope(|scope| {
        let stream = &stream;
        let all: Vec<_> = (0..streams)
            .map(|id| scope.spawn(move || stream(id)))
            .collect();
        all.into_iter()
            .map(|one| one.join().expect("a stream panicked"))
            .collect()
    })
}

pub fn run(
    args: &Args,
    lean: &Path,
    targets: &[Target],
    cases: &[Case],
    modes: &[OutputMode],
    revision: &Revision,
) -> Result<()> {
    let (cores, threads) = processors();
    for &case in cases {
        let report = measure(args, lean, targets, case, modes, revision, (cores, threads))
            .with_context(|| format!("{} throughput failed", case.id()))?;
        for &mode in modes {
            let (md, svg) = report::render_streams(case, mode, &report)?;
            if let Some(out) = &args.out {
                let dir = out.join(case.id());
                fs::create_dir_all(&dir)?;
                fs::write(dir.join(format!("{}.md", mode.id())), &md)?;
                fs::write(dir.join(format!("{}.svg", mode.id())), svg)?;
            }
            println!("{md}");
        }
        if let Some(out) = &args.out {
            let json = serde_json::to_string(&report)? + "\n";
            fs::write(out.join(case.id()).join("streams.json"), json)?;
        }
    }
    Ok(())
}

fn measure(
    args: &Args,
    lean: &Path,
    targets: &[Target],
    case: Case,
    modes: &[OutputMode],
    revision: &Revision,
    (cores, threads): (u32, u32),
) -> Result<Throughput> {
    let dir = tempfile::tempdir()?;
    let rom = dir.path().join("scene.nes");
    checked(Command::new(lean).arg("image").arg(case.id()).arg(&rom), 30)?;
    fs::write(
        rom.with_extension("rgb"),
        lemurs_nes_tetanes::Frame::NTSC_PALETTE,
    )?;
    let mut engines = Vec::new();
    for &mode in modes {
        let selected: Vec<_> = targets.iter().map(|t| t.for_mode(mode)).collect();
        let mut entries: Vec<_> = selected.iter().map(|t| t.entry(mode)).collect();
        let mut loads: Vec<Vec<Load>> = Vec::new();
        for (i, (target, entry)) in selected.iter().zip(&mut entries).enumerate() {
            let mut frames = 0;
            if entry.status == Status::Measured {
                frames = half_a_second(|frames| {
                    let file = dir.path().join(format!("{}-{i}-{frames}.json", mode.id()));
                    let sample = target.sample(case, mode, frames, &rom, &file)?;
                    Ok(sample.elapsed_ns as f64 / 1e9)
                })?;
            }
            loads.push(
                args.streams
                    .iter()
                    .map(|&streams| Load {
                        streams,
                        frames,
                        trials_ns: Vec::new(),
                    })
                    .collect(),
            );
        }
        for round in 0..args.rounds {
            for (n, &streams) in args.streams.iter().enumerate() {
                eprintln!(
                    "NES · {} · {} · {streams} streams · trial {}",
                    case.title(),
                    mode.title(),
                    round + 1
                );
                for i in order(selected.len(), round as usize) {
                    if entries[i].status != Status::Measured {
                        continue;
                    }
                    let load = &mut loads[i][n];
                    let name = format!("{}-{i}-{n}-{round}", mode.id());
                    let samples = together(streams, |stream, run| {
                        let file = dir.path().join(format!("{name}-{stream}-{run}.json"));
                        let sample = selected[i].sample(case, mode, load.frames, &rom, &file);
                        fs::remove_file(&file).ok();
                        sample
                    })
                    .with_context(|| format!("{} · {streams} streams", selected[i].name))?;
                    load.trials_ns
                        .push(accept(&mut entries[i], samples, case, load.frames)?);
                }
            }
        }
        engines.extend(
            entries
                .into_iter()
                .zip(loads)
                .filter(|(entry, _)| entry.kind != "patched" || entry.status == Status::Measured)
                .map(|(entry, loads)| Engine {
                    loads: if entry.status == Status::Measured {
                        loads
                    } else {
                        Vec::new()
                    },
                    name: entry.name,
                    sha256: entry.sha256,
                    mode,
                    status: entry.status,
                    reason: entry.reason,
                }),
        );
    }
    for target in targets {
        target.verify_digest()?;
    }
    Ok(Throughput {
        schema: 1,
        workload: format!("ntsc-{}-v1", case.id()),
        rom_sha256: digest(&rom)?,
        platform: format!("{} {}", env::consts::OS, env::consts::ARCH),
        cpu: cpu_name(),
        cores,
        threads,
        rounds: args.rounds,
        commit: revision.commit.clone(),
        dirty: revision.dirty,
        unix_seconds: SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)?
            .as_secs(),
        rustc: revision.rustc.clone(),
        lean: revision.lean.clone(),
        engines,
    })
}

/// Hold every stream to the same checks as a single-stream trial.
fn accept(entry: &mut Entry, samples: Vec<Sample>, case: Case, frames: u32) -> Result<Vec<u64>> {
    let times = samples.iter().map(|s| s.elapsed_ns).collect();
    for sample in samples {
        entry.record(sample, case, frames)?;
    }
    entry.samples.truncate(1);
    Ok(times)
}

impl Throughput {
    /// Measured engines of one output mode, fastest first at the highest load.
    pub fn ranking(&self, case: Case, mode: OutputMode) -> Result<Vec<&Engine>> {
        ensure!(
            self.schema == 1 && self.workload == format!("ntsc-{}-v1", case.id()),
            "wrong throughput measurements for {}",
            case.id()
        );
        let mut rows: Vec<_> = self
            .engines
            .iter()
            .filter(|e| e.mode == mode && e.status == Status::Measured)
            .collect();
        ensure!(
            rows.iter().any(|e| e.name == BASELINE),
            "missing {BASELINE} for {}",
            mode.id()
        );
        ensure!(
            rows.iter().all(|e| !e.loads.is_empty()
                && e.loads.iter().all(|l| {
                    l.frames > 0
                        && l.trials_ns.len() == self.rounds as usize
                        && l.trials_ns
                            .iter()
                            .all(|t| t.len() == l.streams as usize && !t.contains(&0))
                })),
            "missing streams or trials for {}",
            mode.id()
        );
        let speed = |e: &Engine| e.loads.last().map_or(0., Load::frames_per_second);
        rows.sort_by(|a, b| speed(b).total_cmp(&speed(a)));
        Ok(rows)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use anyhow::bail;
    use std::{sync::Mutex, time::Duration};

    #[test]
    fn a_fast_stream_keeps_playing_while_a_slow_one_is_timed() {
        let runs = Mutex::new([0u64; 2]);
        let counted = together(2, |stream, run| {
            runs.lock().unwrap()[stream as usize] += 1;
            thread::sleep(Duration::from_millis([1, 100][stream as usize]));
            Ok(Sample {
                elapsed_ns: run.into(),
                ..Default::default()
            })
        })
        .unwrap();
        let [fast, slow] = *runs.lock().unwrap();
        assert_eq!((slow, counted[1].elapsed_ns), (2, 2));
        // The slow stream's first run and its timed run each leave room for
        // several fast ones, so the timed fast run lies well inside both ends.
        let timed = counted[0].elapsed_ns;
        assert!(timed > 2 && fast > timed + 2, "run {timed} of {fast}");
    }

    #[test]
    fn a_failed_stream_ends_the_trial() {
        let result = together(3, |stream, _| {
            if stream == 1 {
                bail!("stream {stream} failed")
            }
            Ok(Sample::default())
        });
        assert_eq!(result.unwrap_err().to_string(), "stream 1 failed");
    }

    #[test]
    fn speeds_add_up_and_cores_share_the_total() {
        let load = Load {
            streams: 4,
            frames: 1_000,
            trials_ns: vec![
                vec![500_000_000; 4],
                vec![1_000_000_000; 4],
                vec![250_000_000; 4],
            ],
        };
        // Four streams at 2,000 frames/s each in the median trial.
        assert_eq!(load.frames_per_second(), 8_000.);
        assert_eq!(load.per_core(2), 4_000.);
        assert_eq!(load.per_core(64), 2_000.);
    }

    #[test]
    fn slow_and_fast_engines_both_play_for_half_a_second() {
        for (speed, frames) in [(8., 24), (40., 24), (800., 400), (50_000., 25_000)] {
            let found = half_a_second(|n| Ok(f64::from(n) / speed)).unwrap();
            assert_eq!(found, frames, "{speed} frames/s");
        }
        // The cartridge counts frames in 16 bits.
        assert_eq!(half_a_second(|n| Ok(f64::from(n) / 1e6)).unwrap(), LONGEST);
    }

    #[test]
    fn counts_the_allowed_processors() {
        assert_eq!(numbers("0-3,8"), Some(vec![0, 1, 2, 3, 8]));
        assert_eq!(numbers("5"), Some(vec![5]));
        assert_eq!(numbers("x"), None);
        let (cores, threads) = processors();
        assert!(cores > 0 && cores <= threads);
    }
}
