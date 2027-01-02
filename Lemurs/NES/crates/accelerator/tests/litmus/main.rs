//! Directed cartridges for the timing rules that an event-driven engine can break.
//! They use only the public API.
//!
//! Set LITMUS_LEAN to a scratch directory to play every cartridge on the Lean
//! console as well. Build that runner first.
//!
//! ```sh
//! lake build nes-litmus
//! LITMUS_LEAN=/tmp/litmus cargo test --release -p lemurs-nes-accelerator --test litmus
//! ```
mod asm;
mod cart;
mod counter;
mod dma;
mod edges;
mod interrupts;
mod loops;
mod pads;
mod ports;
mod resets;
mod sound;
mod sprites;

use cart::{Run, Scenario, play, same};
use lemurs_nes_accelerator::{Machine, Output};
use std::{
    collections::{BTreeMap, BTreeSet},
    fmt::Write as _,
    fs,
    path::Path,
    process::Command,
};

/// Groups in which both Rust engines differ from Lean, with the number of
/// cartridges. An ignored test in each group describes the cause.
const KNOWN: [(&str, usize); 2] = [("soft-resets", 3), ("stalled-vectors", 17)];

/// Play the group on Lean and describe each cartridge that differs from the
/// scalar engine. See Lemurs/NES/Litmus.lean for the files and the output.
fn differs_from_lean(dir: &Path, runs: &[(Scenario, Run)]) -> Vec<String> {
    fs::create_dir_all(dir).unwrap();
    for (s, _) in runs {
        fs::write(dir.join(format!("{}.nes", s.name)), &s.rom).unwrap();
        let mut script = String::new();
        for p in &s.script {
            let reset = if p.reset { " r" } else { "" };
            writeln!(script, "{} {}{reset}", p.pads[0], p.pads[1]).unwrap();
        }
        fs::write(dir.join(format!("{}.script", s.name)), script).unwrap();
    }
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../..");
    let output = Command::new(root.join(".lake/build/bin/nes-litmus"))
        .arg(dir)
        .output()
        .expect("run `lake build nes-litmus` first");
    assert!(output.status.success(), "{output:?}");
    let text = String::from_utf8(output.stdout).unwrap();
    let mut lean: BTreeMap<&str, Vec<&str>> = BTreeMap::new();
    for line in text.lines() {
        let name = line.split(' ').next().unwrap();
        lean.entry(name).or_default().push(line);
    }
    let compare = |(s, run): &(Scenario, Run)| {
        let mut expected = lean[s.name.as_str()].iter();
        for (i, (seen, picture)) in run.iter().zip(&s.script).enumerate() {
            let expected = expected.next().expect("a line per picture");
            let Ok(seen) = seen else {
                // Lean prints nothing after an error. See resets.rs.
                let agreed = expected.contains(" error ");
                return (!agreed).then(|| format!("{expected}\n  Rust reports an error"));
            };
            // Lean always draws. Compare the planes if Rust drew all rows.
            let planes = matches!(picture.output, Output::Full);
            let found = seen.line(&s.name, i + 1);
            if fields(expected, planes) != fields(&found, planes) {
                return Some(format!("Lean {expected}\nRust {found}"));
            }
        }
        None
    };
    runs.iter().filter_map(compare).collect()
}

/// The fields of a line, with or without the digests of both planes.
fn fields(line: &str, planes: bool) -> Vec<&str> {
    let fields = line.split(' ').enumerate();
    let wanted = fields.filter(|(i, _)| planes || !(13..15).contains(i));
    wanted.map(|(_, field)| field).collect()
}

/// Play a cartridge on both engines, silent and with sound. Return the silent
/// scalar run and a line for each pair that differs.
fn play_both(s: &Scenario) -> (Run, Vec<String>) {
    let [scalar, event_driven, loud, both] = [
        Machine::load(&s.rom),
        Machine::load_event_driven(&s.rom),
        Machine::load_with_audio(&s.rom, false),
        Machine::load_with_audio(&s.rom, true),
    ]
    .map(|machine| play(machine.unwrap(), &s.script));
    let silent = same(&s.name, &scalar, &event_driven);
    let sound = same(&format!("{} with sound", s.name), &loud, &both);
    let differences = [silent, sound].into_iter().filter_map(Result::err);
    (scalar, differences.collect())
}

/// Compare the scalar and event-driven engines on four threads. Return the scalar
/// runs so each group can prove that its cartridges hit their target.
fn run(group: &str, scenarios: Vec<Scenario>) -> Vec<(Scenario, Run)> {
    let names: BTreeSet<_> = scenarios.iter().map(|s| &s.name).collect();
    assert_eq!(names.len(), scenarios.len(), "{group} repeats a name");
    let played: Vec<_> = std::thread::scope(|scope| {
        let workers: Vec<_> = scenarios
            .chunks(scenarios.len().div_ceil(4))
            .map(|part| scope.spawn(|| part.iter().map(play_both).collect::<Vec<_>>()))
            .collect();
        workers
            .into_iter()
            .flat_map(|w| w.join().unwrap())
            .collect()
    });
    let mut failures = vec![];
    let mut runs = vec![];
    for (s, (scalar, differences)) in scenarios.into_iter().zip(played) {
        failures.extend(differences);
        runs.push((s, scalar));
    }
    if let Some(dir) = std::env::var_os("LITMUS_LEAN") {
        // Lean needs most of the time, so give it four processes.
        let differences: Vec<_> = std::thread::scope(|scope| {
            let parts = runs.chunks(runs.len().div_ceil(4)).enumerate();
            let workers: Vec<_> = parts
                .map(|(i, part)| {
                    let dir = Path::new(&dir).join(format!("{group}-{i}"));
                    scope.spawn(move || differs_from_lean(&dir, part))
                })
                .collect();
            workers
                .into_iter()
                .flat_map(|w| w.join().unwrap())
                .collect()
        });
        let known = KNOWN.iter().find(|(name, _)| *name == group);
        let (expected, found) = (known.map_or(0, |k| k.1), differences.len());
        if expected != found {
            failures.push(format!(
                "{found} cartridges differ from Lean, not {expected}"
            ));
            failures.extend(differences);
        }
    }
    let n = failures.len();
    assert!(
        failures.is_empty(),
        "{group}: {n} failures\n{}",
        failures[..n.min(6)].join("\n")
    );
    runs
}
