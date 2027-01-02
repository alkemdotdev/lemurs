//! Play programs for enhanced famiclones on Lean and on both Rust engines, and compare
//! every picture. Play random ones, or an image of your own with Start and A pressed
//! from time to time.
//!
//! ```sh
//! cargo run --release -p lemurs-nes-accelerator --example clone-fuzz -- --seeds 200
//! cargo run --release -p lemurs-nes-accelerator --example clone-fuzz -- \
//!     --image "$IMAGE" --frames 600 --sound
//! ```
#[allow(dead_code, reason = "the engine fuzzer uses the rest")]
#[path = "../engine-fuzz/case/mod.rs"]
mod case;
#[path = "../engine-fuzz/engines.rs"]
mod engines;
#[path = "../engine-fuzz/lean.rs"]
mod lean;
#[path = "../engine-fuzz/reader.rs"]
mod reader;
mod um6578;

use case::{PowerOn, Script, Step, board::Loader, rng::Rng};
use lean::Lean;
use lemurs_nes_accelerator::{Machine, Mmc3Chip, Options, Output, Phase, Region, Startup};
use std::{path::PathBuf, process::ExitCode};

const USAGE: &str = "\
Compare the engines on programs for enhanced famiclones.

  --seeds N     Random programs, 50 by default.
  --first N     The first seed, 1 by default.
  --frames N    Pictures for each program, 12 by default.
  --image FILE  Play this image instead.
  --sound       Compare the sound as well.
  --out DIR     Save the image of each failure.";

struct Plan {
    seeds: u64,
    first: u64,
    frames: usize,
    image: Option<PathBuf>,
    sound: bool,
    out: Option<PathBuf>,
}

impl Plan {
    fn parse() -> Result<Self, String> {
        let mut plan = Self {
            seeds: 50,
            first: 1,
            frames: 12,
            image: None,
            sound: false,
            out: None,
        };
        let mut args = std::env::args().skip(1);
        while let Some(name) = args.next() {
            if name == "--sound" {
                plan.sound = true;
                continue;
            }
            let value = args.next().ok_or(USAGE)?;
            let number = || value.parse::<u64>().map_err(|_| format!("{name} {value}"));
            match name.as_str() {
                "--seeds" => plan.seeds = number()?,
                "--first" => plan.first = number()?,
                "--frames" => plan.frames = number()? as usize,
                "--image" => plan.image = Some(value.into()),
                "--out" => plan.out = Some(value.into()),
                _ => return Err(USAGE.into()),
            }
        }
        Ok(plan)
    }

    fn loader(&self) -> Loader {
        if self.sound {
            Loader::Sound
        } else {
            Loader::Plain
        }
    }

    fn cases(&self) -> Result<Vec<(String, Script)>, String> {
        if let Some(path) = &self.image {
            let rom = std::fs::read(path).map_err(|error| error.to_string())?;
            let steps = (0..self.frames).map(|i| Step {
                reset: false,
                pads: [if i % 90 < 6 { 9 } else { 0 }, 0],
                output: Output::Full,
            });
            let script = Script {
                rom,
                loader: self.loader(),
                power: PowerOn::default(),
                steps: steps.collect(),
            };
            return Ok(vec![("the image".into(), script)]);
        }
        Ok((self.first..self.first + self.seeds)
            .map(|seed| (format!("seed {seed}"), self.random(seed)))
            .collect())
    }

    fn random(&self, seed: u64) -> Script {
        let rng = &mut Rng::new(seed);
        let rom = um6578::image(rng);
        let steps = (0..self.frames).map(|i| Step {
            reset: i > 0 && rng.one_in(12),
            pads: [rng.byte(), rng.byte()],
            output: match rng.below(6) {
                0 => Output::State,
                1 => Output::Rows { first: 40, end: 90 },
                _ => Output::Full,
            },
        });
        Script {
            rom,
            loader: self.loader(),
            steps: steps.collect(),
            power: PowerOn {
                startup: None,
                phase: case::phase(rng),
            },
        }
    }
}

fn run(plan: &Plan) -> Result<usize, String> {
    Lean::build().map_err(|error| error.to_string())?;
    let mut lean = Lean::start().map_err(|error| error.to_string())?;
    let mut failures = 0;
    let cases = plan.cases()?;
    for (name, script) in &cases {
        let found = match engines::compare(script) {
            Some(mismatch) => Some(mismatch),
            None => lean.compare(script).map_err(|error| error.to_string())?,
        };
        let Some(mismatch) = found else { continue };
        failures += 1;
        println!("{name}, picture {}: {}", mismatch.picture, mismatch.detail);
        if let Some(dir) = &plan.out {
            let path = dir.join(format!("{}.nes", name.replace(' ', "-")));
            std::fs::write(path, &script.rom).map_err(|error| error.to_string())?;
        }
    }
    println!(
        "{} of {} programs agree with Lean on {} pictures each",
        cases.len() - failures,
        cases.len(),
        plan.frames
    );
    Ok(failures)
}

fn main() -> ExitCode {
    match Plan::parse().and_then(|plan| run(&plan)) {
        Ok(0) => ExitCode::SUCCESS,
        Ok(_) => ExitCode::FAILURE,
        Err(message) => {
            eprintln!("{message}");
            ExitCode::from(2)
        }
    }
}
