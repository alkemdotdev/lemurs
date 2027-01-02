//! Generate cartridges and play each one on two engines at once. Every field
//! of every picture must agree, along with cartridge memory and errors.
//!
//! ```sh
//! cargo run --release -p lemurs-nes-accelerator --example engine-fuzz -- \
//!     --seed 1 --cases 1000 --frames 48 --jobs 8 --reduce
//! ```
mod case;
mod engines;
mod lean;
mod reader;
mod reduce;

use case::{Case, Plan, Step};
use engines::Mismatch;
use lean::Lean;
use lemurs_nes_accelerator::{Machine, Mmc3Chip, Options, Output, Phase, Region, Startup};
use std::{
    fmt::Write,
    path::PathBuf,
    process::ExitCode,
    str::FromStr,
    sync::{
        Mutex,
        atomic::{AtomicU64, Ordering},
    },
    time::Instant,
};

const USAGE: &str = "\
Play random cartridges on the scalar and event-driven NES engines and compare them.

  --seed N    First case, 1 by default. Case K of a run has seed N + K.
  --cases N   Cartridges to play, 256 by default.
  --frames N  Pictures per cartridge, 48 by default.
  --jobs N    Worker threads, 4 by default.
  --mapper M  Use only nrom, cnrom, mmc3 or mmc6 boards.
  --region R  Play on an ntsc, pal or dendy console, ntsc by default.
  --startup S Start and reset like an nes001, a famicom or a clone. The region has a default.
  --audio     Compare PCM in every case instead of half of them.
  --lean N    Also play every Nth seed on the Lean console.
  --reduce    Shrink a failing case before printing it.
  --out DIR   Save a failing cartridge and its report.";

struct Settings {
    seed: u64,
    cases: u64,
    jobs: u64,
    lean: u64,
    reduce: bool,
    out: Option<PathBuf>,
    plan: Plan,
}

impl Settings {
    fn parse(mut args: impl Iterator<Item = String>) -> Result<Self, String> {
        fn value<T: FromStr>(name: &str, text: Option<String>) -> Result<T, String> {
            let text = text.ok_or_else(|| format!("{name} needs a value"))?;
            text.parse()
                .map_err(|_| format!("{name} cannot be {text}\n\n{USAGE}"))
        }
        let mut options = Self {
            seed: 1,
            cases: 256,
            jobs: 4,
            lean: 0,
            reduce: false,
            out: None,
            plan: Plan {
                frames: 48,
                sound: false,
                mapper: None,
                region: Region::Ntsc,
                startup: None,
            },
        };
        while let Some(name) = args.next() {
            match name.as_str() {
                "--seed" => options.seed = value(&name, args.next())?,
                "--cases" => options.cases = value(&name, args.next())?,
                "--frames" => options.plan.frames = value(&name, args.next())?,
                "--jobs" => options.jobs = value(&name, args.next())?,
                "--mapper" => options.plan.mapper = Some(value(&name, args.next())?),
                "--region" => options.plan.region = value(&name, args.next())?,
                "--startup" => options.plan.startup = Some(value(&name, args.next())?),
                "--audio" => options.plan.sound = true,
                "--lean" => options.lean = value(&name, args.next())?,
                "--reduce" => options.reduce = true,
                "--out" => options.out = Some(value(&name, args.next())?),
                "--help" => return Err(USAGE.into()),
                _ => return Err(format!("unknown option {name}\n\n{USAGE}")),
            }
        }
        if options.plan.frames == 0 || options.jobs == 0 {
            return Err("--frames and --jobs start at 1".into());
        }
        Ok(options)
    }

    /// Lean takes about 15 times as long, so sample it by seed. The same seed
    /// then repeats the same comparisons in any run.
    fn on_lean(&self, seed: u64) -> bool {
        self.lean != 0 && seed.is_multiple_of(self.lean)
    }
}

/// Find the first mismatch, between the Rust engines first.
fn check(case: &Case, lean: Option<&mut Lean>) -> Option<Mismatch> {
    let script = case.script();
    engines::compare(&script).or_else(|| {
        lean?.compare(&script).unwrap_or_else(|error| {
            let detail = format!("the Lean worker stopped: {error}");
            Some(Mismatch { picture: 0, detail })
        })
    })
}

fn main() -> ExitCode {
    let options = match Settings::parse(std::env::args().skip(1)) {
        Ok(options) => options,
        Err(message) => {
            eprintln!("{message}");
            return ExitCode::from(2);
        }
    };
    if options.lean != 0
        && let Err(error) = Lean::build()
    {
        eprintln!("{error}");
        return ExitCode::from(2);
    }
    // A caught panic is reported as a mismatch with its seed.
    std::panic::set_hook(Box::new(|_| {}));
    match campaign(&options) {
        None => ExitCode::SUCCESS,
        Some((seed, mismatch)) => {
            report(&options, seed, mismatch);
            ExitCode::FAILURE
        }
    }
}

/// Play the cases until one fails. Workers finish what they started, so the
/// answer is the lowest failing seed in every run.
fn campaign(options: &Settings) -> Option<(u64, Mismatch)> {
    let start = Instant::now();
    let next = AtomicU64::new(0);
    let on_lean = AtomicU64::new(0);
    let failure = Mutex::new(None::<(u64, Mismatch)>);
    std::thread::scope(|scope| {
        for _ in 0..options.jobs {
            scope.spawn(|| {
                let mut lean = None;
                while failure.lock().unwrap().is_none() {
                    let index = next.fetch_add(1, Ordering::Relaxed);
                    if index >= options.cases {
                        break;
                    }
                    let seed = options.seed + index;
                    let case = Case::new(seed, &options.plan);
                    let worker = options.on_lean(seed).then(|| {
                        on_lean.fetch_add(1, Ordering::Relaxed);
                        lean.get_or_insert_with(|| Lean::start().expect("nes-reference"))
                    });
                    if let Some(mismatch) = check(&case, worker) {
                        let mut failure = failure.lock().unwrap();
                        if failure.as_ref().is_none_or(|(first, _)| seed < *first) {
                            *failure = Some((seed, mismatch));
                        }
                    }
                }
            });
        }
    });
    let cases = next.into_inner().min(options.cases);
    let seconds = start.elapsed().as_secs_f64();
    let failure = failure.into_inner().unwrap();
    if failure.is_some() {
        println!("Stopped after {} cases and {seconds:.3}s.", grouped(cases));
        return failure;
    }
    let pictures = |cases| cases * options.plan.frames as u64;
    println!(
        "{} cases and {} pictures matched in {seconds:.3}s, {} pictures/s.",
        grouped(cases),
        grouped(pictures(cases)),
        grouped((pictures(cases) as f64 / seconds) as u64),
    );
    if options.lean != 0 {
        let cases = on_lean.into_inner();
        println!(
            "{} of those cases and {} pictures also matched Lean.",
            grouped(cases),
            grouped(pictures(cases)),
        );
    }
    None
}

/// 57600 as 57,600.
fn grouped(count: u64) -> String {
    let digits = count.to_string();
    let groups: Vec<_> = digits.as_bytes().rchunks(3).rev().collect();
    String::from_utf8(groups.join(&b',')).expect("digits and commas")
}

fn report(options: &Settings, seed: u64, mismatch: Mismatch) {
    let case = Case::new(seed, &options.plan);
    let mut text = format!(
        "Seed {seed} differs on picture {}.\n  {}\n",
        mismatch.picture, mismatch.detail
    );
    writeln!(text, "Repeat it with {}", repeat(options, seed)).unwrap();
    let mut shown = case.clone();
    shown.steps.truncate(mismatch.picture + 1);
    if options.reduce {
        let on_lean = options.on_lean(seed) && engines::compare(&case.script()).is_none();
        let checker = |_| {
            let mut lean = on_lean.then(|| Lean::start().expect("nes-reference"));
            move |case: &Case| check(case, lean.as_mut())
        };
        let checks = (0..options.jobs).map(checker).collect();
        let (small, last) = reduce::reduce(&case, mismatch, checks);
        let [before, after] = [&case, &small].map(|case| case.instructions()[0]);
        writeln!(
            text,
            "Reduced from {before} instructions to {after}. Picture {} then differs.\n  {}",
            last.picture, last.detail
        )
        .unwrap();
        shown = small;
    }
    describe(&mut text, &shown);
    if options.reduce {
        print!("{text}");
    } else {
        // The first three lines name the case. The program is long.
        for line in text.lines().take(3) {
            println!("{line}");
        }
    }
    if let Some(dir) = &options.out {
        let save = std::fs::create_dir_all(dir)
            .and_then(|()| std::fs::write(dir.join(format!("seed-{seed}.nes")), shown.rom()))
            .and_then(|()| std::fs::write(dir.join(format!("seed-{seed}.txt")), &text));
        match save {
            Ok(()) => println!(
                "Saved seed-{seed}.nes and seed-{seed}.txt in {}",
                dir.display()
            ),
            Err(error) => eprintln!("Could not save the case: {error}"),
        }
    }
}

/// The options that lead straight to this case.
fn repeat(options: &Settings, seed: u64) -> String {
    let mut text = format!("--seed {seed} --cases 1 --frames {}", options.plan.frames);
    if let Some(mapper) = options.plan.mapper {
        write!(text, " --mapper {}", format!("{mapper:?}").to_lowercase()).unwrap();
    }
    if options.plan.region != Region::Ntsc {
        write!(text, " --region {:?}", options.plan.region).unwrap();
    }
    if let Some(startup) = options.plan.startup {
        write!(text, " --startup {startup:?}").unwrap();
    }
    text.make_ascii_lowercase();
    if options.plan.sound {
        text += " --audio";
    }
    if options.on_lean(seed) {
        write!(text, " --lean {}", options.lean).unwrap();
    }
    text + " --reduce"
}

/// Everything needed to rebuild the cartridge by hand.
fn describe(text: &mut String, case: &Case) {
    let show = |step: &Step| {
        let reset = if step.reset { "reset, " } else { "" };
        let [one, two] = step.pads;
        format!("{reset}pads {one:02X} {two:02X}, {:?}", step.output)
    };
    writeln!(text, "{}\nloader {:?}", case.board, case.loader).unwrap();
    let steps: Vec<_> = case.steps.iter().map(show).collect();
    let mut first = 0;
    for same in steps.chunk_by(|a, b| a == b) {
        let last = first + same.len() - 1;
        let label = if first == last {
            format!("picture {first}")
        } else {
            format!("pictures {first} to {last}")
        };
        writeln!(text, "  {label}: {}", same[0]).unwrap();
        first = last + 1;
    }
    let symbols = case.symbols();
    let mut sections: Vec<_> = case.sections.iter().filter(|s| s.size() > 0).collect();
    sections.sort_by_key(|section| section.origin);
    for section in sections {
        text.push_str(&section.listing(&symbols));
    }
    let end = case.rom().len() - case.patterns.len();
    let vectors = &case.rom()[end - 6..end];
    writeln!(text, "vectors at $FFFA: {vectors:02X?}").unwrap();
    for (name, bytes) in [
        ("program", &case.program),
        ("pattern", &case.patterns),
        ("trainer", &case.trainer),
    ] {
        let blocks: Vec<_> = bytes
            .chunks(16)
            .enumerate()
            .filter(|(_, block)| block.iter().any(|&byte| byte != 0))
            .collect();
        if blocks.len() > 32 {
            let count = blocks.len();
            writeln!(text, "{name} memory also holds {count} blocks of 16 bytes").unwrap();
            continue;
        }
        for (i, block) in blocks {
            writeln!(
                text,
                "{name} memory at offset ${:04X}: {block:02X?}",
                i * 16
            )
            .unwrap();
        }
    }
}
