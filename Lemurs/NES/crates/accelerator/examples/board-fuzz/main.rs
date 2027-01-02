//! Play a random program on every board and compare the engines after each
//! picture. The program runs from the console's RAM, from work RAM and from the
//! banks that it switches. It writes and reads the addresses that the board
//! decodes between sprite transfers, samples, scrolls and interrupts. Its seed also
//! picks the region, the startup and the clock phase of the console.
//!
//! ```sh
//! cargo run --release -p lemurs-nes-accelerator --example board-fuzz -- \
//!     --seeds 4 --frames 12 --lean 4 --jobs 4
//! ```
//!
//! Real boards combine few features. Set LEMURS_SYNTHETIC=SEED:COUNT to build the
//! engines with random descriptions as well, from mapper 3584 up. `--from 3584`
//! plays only those.
#[allow(dead_code, reason = "the engine fuzzer uses the rest")]
#[path = "../engine-fuzz/case/mod.rs"]
mod case;
#[path = "../engine-fuzz/engines.rs"]
mod engines;
#[path = "../engine-fuzz/lean.rs"]
mod lean;
mod program;
#[path = "../engine-fuzz/reader.rs"]
mod reader;

use case::{PowerOn, Script, Step, board::Loader, rng::Rng};
use engines::Mismatch;
use lean::Lean;
use lemurs_nes_accelerator::{
    BoardInfo, Machine, Mmc3Chip, Options, Output, Phase, Region, Startup, boards,
};
use std::{
    process::ExitCode,
    sync::{
        Mutex,
        atomic::{AtomicUsize, Ordering},
    },
};

const USAGE: &str = "\
Play random programs on every NES board and compare the engines.

  --mapper N  Only boards with this mapper number.
  --from N    Only boards with this mapper number or a higher one.
  --seeds N   Programs for each board, 2 by default.
  --first N   The first seed, 1 by default.
  --frames N  Pictures for each program, 12 by default.
  --lean N    Also play every Nth program on the Lean console.
  --jobs N    Worker threads, 4 by default.
  --out DIR   Save the image of each failure.";

struct Plan {
    mapper: Option<u16>,
    from: u16,
    seeds: u64,
    first: u64,
    frames: usize,
    lean: usize,
    jobs: usize,
    out: Option<std::path::PathBuf>,
}

impl Plan {
    fn parse() -> Result<Self, String> {
        let mut plan = Self {
            mapper: None,
            from: 0,
            seeds: 2,
            first: 1,
            frames: 12,
            lean: 0,
            jobs: 4,
            out: None,
        };
        let mut args = std::env::args().skip(1);
        while let Some(name) = args.next() {
            let value = args.next().ok_or(USAGE)?;
            let number = || value.parse::<u64>().map_err(|_| format!("{name} {value}"));
            match name.as_str() {
                "--mapper" => plan.mapper = Some(number()? as u16),
                "--from" => plan.from = number()? as u16,
                "--seeds" => plan.seeds = number()?,
                "--first" => plan.first = number()?,
                "--frames" => plan.frames = number()? as usize,
                "--lean" => plan.lean = number()? as usize,
                "--jobs" => plan.jobs = number()?.max(1) as usize,
                "--out" => plan.out = Some(value.into()),
                _ => return Err(USAGE.into()),
            }
        }
        Ok(plan)
    }
}

/// One board with one seed.
struct Play {
    board: BoardInfo,
    submapper: u8,
    seed: u64,
}

impl Play {
    fn script(&self, frames: usize) -> Script {
        let key = u64::from(self.board.mapper) << 8 | u64::from(self.submapper);
        let rng = &mut Rng::new(self.seed << 32 | key);
        let mut rom = program::image(rng, &self.board, self.submapper);
        // Byte 12 names the region. Half of the programs play on an NTSC console.
        rom[12] = rng.pick(&[0, 0, 1, 3]);
        let startup = rng.pick(&[
            None,
            Some(Startup::Nes001),
            Some(Startup::Famicom),
            Some(Startup::Clone),
        ]);
        let steps = (0..frames)
            .map(|i| Step {
                reset: i > 0 && rng.one_in(10),
                pads: [rng.byte(), rng.byte()],
                output: match rng.below(6) {
                    0 => Output::State,
                    1 => Output::Rows { first: 40, end: 90 },
                    _ => Output::Full,
                },
            })
            .collect();
        let loader = rng.pick(&[Loader::Plain, Loader::Plain, Loader::Plain, Loader::Sound]);
        Script {
            rom,
            loader,
            power: PowerOn {
                startup,
                phase: case::phase(rng),
            },
            steps,
        }
    }

    fn name(&self) -> String {
        let (mapper, name) = (self.board.mapper, self.board.name);
        format!("{mapper}.{} {name}, seed {}", self.submapper, self.seed)
    }
}

fn check(script: &mut Script, lean: Option<&mut Lean>) -> Option<Mismatch> {
    engines::compare(script).or_else(|| {
        // The sampler in Lean refuses samples from a register or an open bus.
        script.loader = Loader::Plain;
        lean?.compare(script).unwrap_or_else(|error| {
            let detail = format!("the Lean worker stopped: {error}");
            Some(Mismatch { picture: 0, detail })
        })
    })
}

fn main() -> ExitCode {
    let plan = match Plan::parse() {
        Ok(plan) => plan,
        Err(message) => {
            eprintln!("{message}");
            return ExitCode::from(2);
        }
    };
    if plan.lean != 0
        && let Err(error) = Lean::build()
    {
        eprintln!("{error}");
        return ExitCode::from(2);
    }
    let plays: Vec<Play> = boards()
        .filter(|board| plan.mapper.is_none_or(|mapper| mapper == board.mapper))
        .filter(|board| board.mapper >= plan.from)
        .flat_map(|board| board.submappers.iter().map(move |&sub| (board, sub)))
        .flat_map(|(board, submapper)| {
            (plan.first..plan.first + plan.seeds).map(move |seed| Play {
                board,
                submapper,
                seed,
            })
        })
        .collect();
    std::panic::set_hook(Box::new(|_| {}));
    let next = AtomicUsize::new(0);
    let failures = Mutex::new(Vec::new());
    std::thread::scope(|scope| {
        for _ in 0..plan.jobs {
            scope.spawn(|| {
                let mut lean = None;
                loop {
                    let i = next.fetch_add(1, Ordering::Relaxed);
                    let Some(play) = plays.get(i) else { break };
                    let mut script = play.script(plan.frames);
                    let worker = (plan.lean != 0 && i.is_multiple_of(plan.lean))
                        .then(|| lean.get_or_insert_with(|| Lean::start().expect("nes-reference")));
                    if let Some(mismatch) = check(&mut script, worker) {
                        if let Some(dir) = &plan.out {
                            let name = format!(
                                "{}-{}-{}.nes",
                                play.board.mapper, play.submapper, play.seed
                            );
                            std::fs::write(dir.join(name), &script.rom).expect("a writable folder");
                        }
                        let text = format!(
                            "{}, picture {}: {}",
                            play.name(),
                            mismatch.picture,
                            mismatch.detail
                        );
                        failures.lock().expect("no panic here").push((i, text));
                        // A worker that stopped in the middle of a reply is useless.
                        lean = None;
                    }
                }
            });
        }
    });
    let mut failures = failures.into_inner().expect("every worker ended");
    failures.sort();
    for (_, text) in &failures {
        println!("{text}");
    }
    println!(
        "{} of {} programs agree on every picture",
        plays.len() - failures.len(),
        plays.len()
    );
    if failures.is_empty() {
        ExitCode::SUCCESS
    } else {
        ExitCode::FAILURE
    }
}
