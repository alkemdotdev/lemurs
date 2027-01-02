//! Compare exact forks on a floor 3 input matrix. This measures work, not a finish.
#![forbid(unsafe_code)]
use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, legal_mask, load};
use lemurs_search::batch::{Engine, Run, Stats};
use sha2::{Digest, Sha256};
use std::{env, num::NonZeroUsize, path::Path, time::Instant};

const START: usize = 7340;
const END: usize = 7529;
const USAGE: &str = "forks ROM MOVIE WORKERS TRIALS [LAST_ROW]";

/// A match on all CPU, video, audio and cartridge state alone would still
/// forget which branch reached the stairs or lost a life first.
#[derive(Clone, Eq, PartialEq, Hash)]
struct State {
    machine: Machine,
    row: usize,
    stairs: Option<usize>,
    loss: Option<usize>,
    load: Option<usize>,
}

impl State {
    fn boot(rom: &[u8], prefix: &[u8]) -> Result<Self, String> {
        let mut machine = Machine::load_event_driven(rom)?;
        for _ in 0..STARTUP_PICTURES {
            machine.advance([0, 0], Output::State)?;
        }
        for (i, &pad) in prefix.iter().enumerate() {
            machine
                .advance([pad, 0], Output::State)
                .map_err(|e| format!("prefix row {}: {e}", i + 1))?;
        }
        let ram = machine.ram();
        if (ram[0x50], ram[0x51], ram[0x5f]) != (1, 2, 2) {
            return Err(format!(
                "expected active play on floor 3 at row {}",
                prefix.len()
            ));
        }
        Ok(Self {
            machine,
            row: prefix.len(),
            stairs: None,
            loss: None,
            load: None,
        })
    }

    fn step(&mut self, &pad: &u8) -> Result<(), String> {
        let ram = self.machine.ram();
        let (mode, lives, floor) = (ram[0x51], ram[0x5c], ram[0x5f]);
        self.row += 1;
        let frame = self
            .machine
            .advance([pad, 0], Output::State)
            .map_err(|e| format!("row {}: {e}", self.row))?;
        if !frame.colors.is_empty() || !frame.emphasis.is_empty() || !frame.audio.is_empty() {
            return Err(format!("row {}: unexpected media output", self.row));
        }
        if mode == 2 && frame.ram[0x51] == 3 {
            self.stairs.get_or_insert(self.row);
        }
        if frame.ram[0x5c] < lives {
            self.loss.get_or_insert(self.row);
        }
        if frame.ram[0x5f] != floor {
            self.load.get_or_insert(self.row);
        }
        Ok(())
    }
}

fn matrix(suffix: &[u8], held: bool) -> Vec<Vec<u8>> {
    let mut paths = vec![suffix.to_vec()];
    for pad in (0..=255).filter(|&p| legal_mask(p) && p != suffix[0]) {
        let mut edited = suffix.to_vec();
        let len = if held { suffix.len() } else { 1 };
        edited[..len].fill(pad);
        paths.push(edited);
    }
    paths
}

fn independent(root: &State, paths: &[Vec<u8>]) -> Result<Run<State>, String> {
    let mut outputs = Vec::with_capacity(paths.len());
    for path in paths {
        let mut state = root.clone();
        for input in path {
            state.step(input)?;
        }
        outputs.push(state);
    }
    Ok(Run {
        outputs,
        stats: Stats {
            steps: paths.iter().map(Vec::len).sum(),
            forks: paths.len(),
            peak_frontier: 1,
            merges: 0,
        },
    })
}

fn compare(actual: &[State], expected: &[State]) -> Result<(), String> {
    if actual.len() != expected.len() {
        return Err(format!(
            "expected {} outputs, got {}",
            expected.len(),
            actual.len()
        ));
    }
    for (id, (got, want)) in actual.iter().zip(expected).enumerate() {
        if got != want {
            let field = got
                .machine
                .ram()
                .iter()
                .zip(want.machine.ram())
                .position(|(a, b)| a != b)
                .map(|i| {
                    format!(
                        "RAM ${i:04X}: expected {}, got {}",
                        want.machine.ram()[i],
                        got.machine.ram()[i]
                    )
                })
                .unwrap_or_else(|| "device state or event history differs".into());
            return Err(format!("request {id}, row {}: {field}", want.row));
        }
    }
    Ok(())
}

fn main() -> Result<(), String> {
    let args: Vec<_> = env::args_os().collect();
    if !(5..=6).contains(&args.len()) {
        return Err(USAGE.into());
    }
    let number = |i: usize| {
        args[i]
            .to_str()
            .and_then(|s| s.parse::<NonZeroUsize>().ok())
            .map(NonZeroUsize::get)
            .ok_or_else(|| USAGE.to_owned())
    };
    let workers = number(3)?;
    let trials = number(4)?;
    let end = if args.len() == 6 { number(5)? } else { END };
    let (rom, pads) = load(Path::new(&args[1]), Path::new(&args[2]))?;
    if !(START + 1..=END).contains(&end) || pads.len() <= end {
        return Err(format!(
            "need rows through {} and an end in {}..={END}",
            end.saturating_add(1),
            START + 1
        ));
    }
    let timer = Instant::now();
    let root = State::boot(&rom, &pads[..START])?;
    eprintln!(
        "pads_sha256={} startup={STARTUP_PICTURES} prefix={START} prefix_us={} workers={workers} last_row={end}",
        hex::encode(Sha256::digest(&pads)),
        timer.elapsed().as_micros()
    );
    let engine = Engine::new(workers)?;
    let adaptive = Engine::new(workers)?.with_join_backoff(NonZeroUsize::new(64).unwrap());
    println!("case,trial,method,workers,requests,steps,forks,merges,peak,elapsed_us");
    for (case, held) in [("tap", false), ("hold", true)] {
        let paths = matrix(&pads[START..end], held);
        // Warm the independent traversal, then validate every timed run outside the timer.
        let reference = independent(&root, &paths)?;
        let show = |s: &State| Ok(s.clone());
        for trial in 1..=trials {
            let mut order = ["serial", "tree", "dag", "adaptive"];
            if trial.is_multiple_of(2) {
                order.reverse();
            }
            for method in order {
                let timer = Instant::now();
                let result = match method {
                    "serial" => independent(&root, &paths),
                    "tree" => engine.tree(root.clone(), &paths, State::step, show),
                    "dag" => engine.dag(root.clone(), &paths, State::step, show),
                    "adaptive" => adaptive.dag(root.clone(), &paths, State::step, show),
                    _ => unreachable!(),
                }?;
                let elapsed = timer.elapsed().as_micros();
                compare(&result.outputs, &reference.outputs)
                    .map_err(|e| format!("{case} {method}, trial {trial}: {e}"))?;
                let s = result.stats;
                let n = if method == "serial" { 1 } else { workers };
                println!(
                    "{case},{trial},{method},{n},{},{},{},{},{},{elapsed}",
                    paths.len(),
                    s.steps,
                    s.forks,
                    s.merges,
                    s.peak_frontier
                );
            }
        }
        // Restore video on each terminal after all the state-only work.
        let resumed = engine.dag(root.clone(), &paths, State::step, |s| {
            let mut machine = s.machine.clone();
            machine.run_frame([pads[end], 0])?;
            Ok(machine)
        })?;
        for (id, (mut state, output)) in reference
            .outputs
            .into_iter()
            .zip(resumed.outputs)
            .enumerate()
        {
            state.machine.run_frame([pads[end], 0])?;
            if output != state.machine || output.last_video().is_none() {
                return Err(format!(
                    "{case} request {id}: restored video or state differs at row {}",
                    end + 1
                ));
            }
        }
    }
    Ok(())
}

#[test]
fn benchmark_preserves_the_original_and_edits_exactly_the_requested_interval() {
    let control = [64, 1, 0];
    for held in [false, true] {
        let paths = matrix(&control, held);
        assert_eq!(paths[0], control);
        assert_eq!(paths.len(), 36);
        let mut buttons: Vec<_> = paths.iter().map(|p| p[0]).collect();
        buttons.sort_unstable();
        assert_eq!(
            buttons,
            (0..=255).filter(|&p| legal_mask(p)).collect::<Vec<_>>()
        );
        for path in &paths[1..] {
            if held {
                assert!(path.iter().all(|&p| p == path[0]));
            } else {
                assert_eq!(path[1..], control[1..]);
            }
        }
    }
}
