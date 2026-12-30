//! SingleStepTests v1: all 64 KiB are RAM, including the vector table.
use crate::{Case, Step, batch};
use anyhow::{Context, Result, bail, ensure};
use clap::ValueEnum;
use rayon::prelude::*;
use serde::Deserialize;
use std::path::Path;

mod corpus;
pub use corpus::Corpus;

const SMOKE: &str = include_str!("../../../../Hardware/MOS6502/Tests/smoke.jsonl");
const HASHES: &str = include_str!("../../../../Hardware/MOS6502/Tests/sha256.txt");

#[derive(Debug, Clone, Copy, ValueEnum, PartialEq, Eq)]
pub enum Level {
    Instruction,
    Cycle,
}

#[derive(Debug, Clone, Copy, ValueEnum, PartialEq, Eq)]
pub enum Field {
    Pc,
    S,
    A,
    X,
    Y,
    P,
    Ram,
    Cycles,
    Address,
    Data,
    Direction,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Access {
    Read,
    Write,
}

#[derive(Deserialize)]
struct Vector {
    name: String,
    initial: Case,
    #[serde(rename = "final")]
    expected: Case,
    cycles: Vec<(u16, u8, Access)>,
}

struct Selection {
    fields: Vec<Field>,
}

impl Selection {
    fn new(level: Level, fields: Vec<Field>) -> Result<Self> {
        use Field::*;
        let bus = [Address, Data, Direction];
        ensure!(
            level == Level::Cycle || fields.iter().all(|k| !bus.contains(k)),
            "address, data and direction require --level cycle"
        );
        let mut fields = if fields.is_empty() {
            let mut default = vec![Pc, S, A, X, Y, P, Ram];
            if level == Level::Cycle {
                default.push(Cycles);
                default.extend(bus);
            }
            default
        } else {
            fields
        };
        // A missing access must never compare equal to a shorter prefix.
        if fields.iter().any(|k| bus.contains(k)) && !fields.contains(&Cycles) {
            fields.push(Cycles);
        }
        Ok(Self { fields })
    }
    fn has(&self, f: Field) -> bool {
        self.fields.contains(&f)
    }
}

fn check(v: &Vector, step: &Step, opcode: u8, scope: &Selection) -> Result<()> {
    use Field::*;
    let jam = matches!(
        opcode,
        0x02 | 0x12 | 0x22 | 0x32 | 0x42 | 0x52 | 0x62 | 0x72 | 0x92 | 0xb2 | 0xd2 | 0xf2
    );
    ensure!(
        step.halted == jam,
        "expected halted={jam}, got {}",
        step.halted
    );
    let memory = |addr: u16| {
        v.initial
            .ram
            .iter()
            .find(|(a, _)| *a == addr)
            .map(|(_, value)| *value)
    };
    ensure!(
        memory(v.initial.initial.pc) == Some(opcode),
        "missing or incorrect opcode in initial RAM"
    );
    if scope.has(Cycles) {
        for (i, (&(a, d, ref kind), &(addr, value, write))) in
            v.cycles.iter().zip(&step.bus).enumerate()
        {
            if (scope.has(Address) && a != addr)
                || (scope.has(Data) && d != value)
                || (scope.has(Direction) && matches!(kind, Access::Write) != write)
            {
                let action = |write| if write { "write" } else { "read" };
                bail!(
                    "cycle {}: expected {} ${a:04X}=${d:02X}, got {} ${addr:04X}=${value:02X}",
                    i + 1,
                    action(matches!(kind, Access::Write)),
                    action(write)
                );
            }
        }
        ensure!(
            step.bus.len() == v.cycles.len(),
            "cycle {}: expected {} cycles, got {}",
            1 + step.bus.len().min(v.cycles.len()),
            v.cycles.len(),
            step.bus.len()
        );
    }
    let a = &step.state;
    let e = &v.expected.initial;
    macro_rules! compare {
        ($key:ident, $name:ident) => {
            if scope.has($key) {
                ensure!(
                    a.$name == e.$name,
                    "{}: expected ${:02X}, got ${:02X}",
                    stringify!($name),
                    e.$name,
                    a.$name
                );
            }
        };
    }
    compare!(Pc, pc);
    compare!(S, s);
    compare!(A, a);
    compare!(X, x);
    compare!(Y, y);
    compare!(P, p);
    if scope.has(Ram) {
        for &(addr, expected) in &v.expected.ram {
            let actual = step
                .post
                .iter()
                .find(|(a, _)| *a == addr)
                .map(|(_, value)| *value);
            ensure!(
                actual == Some(expected),
                "RAM ${addr:04X}: expected ${expected:02X}, got {actual:?}"
            );
        }
        for &(addr, _, write) in &step.bus {
            ensure!(
                !write || v.expected.ram.iter().any(|(a, _)| *a == addr),
                "unexpected write at ${addr:04X}"
            );
        }
    }
    Ok(())
}

fn check_rows(
    oracle: &Path,
    nmos: bool,
    tests: &[Vector],
    opcode: Option<u8>,
    scope: &Selection,
) -> Result<usize> {
    let results = batch(oracle, tests.iter().map(|v| &v.initial), 1, nmos)?;
    for (index, (test, step)) in tests.iter().zip(results).enumerate() {
        let op = opcode.unwrap_or(index as u8);
        check(test, &step, op, scope)
            .with_context(|| format!("opcode ${op:02X}, case {} ({})", index + 1, test.name))?;
    }
    Ok(tests.len())
}

pub fn smoke(oracle: &Path) -> Result<()> {
    let tests = SMOKE
        .lines()
        .map(serde_json::from_str)
        .collect::<Result<Vec<Vector>, _>>()?;
    ensure!(
        tests.len() == 512,
        "expected one reference case per opcode per CPU"
    );
    let scope = Selection::new(Level::Cycle, vec![])?;
    for (i, profile) in ["nes6502", "6502"].iter().enumerate() {
        check_rows(oracle, i == 1, &tests[256 * i..256 * (i + 1)], None, &scope)
            .context(*profile)?;
        println!("{profile}: 256 opcode bytes matched, including every bus cycle");
    }
    Ok(())
}

pub fn suite(
    oracle: &Path,
    source: Corpus<'_>,
    profile: &str,
    op: Option<u8>,
    level: Level,
    fields: Vec<Field>,
) -> Result<()> {
    let scope = Selection::new(level, fields)?;
    let files = HASHES
        .lines()
        .map(|line| line.split_once("  ").context("invalid SHA-256 manifest"))
        .collect::<Result<Vec<_>>>()?;
    ensure!(files.len() == 512, "incomplete vector manifest");
    for (i, variant) in ["nes6502", "6502"].iter().enumerate() {
        if profile != "both" && profile != *variant {
            continue;
        }
        let jobs: Vec<u8> = if let Some(code) = op {
            vec![code]
        } else {
            (0..=255).collect()
        };
        println!(
            "{variant}: {level:?}, fields {:?}, halt status required",
            scope.fields
        );
        let results: Vec<Result<usize>> = jobs
            .par_iter()
            .map(|&code| {
                let (hash, filename) = files[256 * i + usize::from(code)];
                ensure!(
                    filename == format!("{variant}/v1/{code:02x}.json"),
                    "wrong test path: {filename}"
                );
                let input = source.read(filename, hash)?;
                let tests = serde_json::from_slice::<Vec<Vector>>(&input)
                    .context("parse SingleStepTests data")?;
                ensure!(tests.len() == 10000, "expected 10,000 rows in {filename}");
                check_rows(oracle, i == 1, &tests, Some(code), &scope)
            })
            .collect();
        let mut total = 0;
        let mut errors = 0;
        for (opcode, result) in jobs.iter().zip(results) {
            match result {
                Ok(n) => total += n,
                Err(e) => {
                    eprintln!("{variant} ${opcode:02X}: {e:#}");
                    errors += 1;
                }
            }
        }
        ensure!(
            errors == 0,
            "{variant}: {errors} failing opcode files, {total} cases in passing files"
        );
        if let Some(code) = op {
            println!("{variant}: {total} cases passed for opcode ${code:02X}");
        } else {
            println!(
                "{variant}: {total} cases passed across {} opcodes",
                jobs.len()
            );
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn subsets_are_explicit_and_missing_cycles_fail() {
        let v: Vector = serde_json::from_str(SMOKE.lines().next().unwrap()).unwrap();
        let mut step = Step {
            state: v.expected.initial.clone(),
            post: v.expected.ram.clone(),
            halted: false,
            bus: v
                .cycles
                .iter()
                .map(|(a, d, k)| (*a, *d, matches!(k, Access::Write)))
                .collect(),
        };
        let full = Selection::new(Level::Cycle, vec![]).unwrap();
        check(&v, &step, 0, &full).unwrap();
        step.post[0].1 ^= 1;
        assert!(
            check(&v, &step, 0, &full)
                .unwrap_err()
                .to_string()
                .contains("RAM")
        );
        step.post[0].1 ^= 1;
        step.bus[1].0 ^= 1;
        assert!(
            check(&v, &step, 0, &full)
                .unwrap_err()
                .to_string()
                .contains("cycle 2")
        );
        let data_only = Selection::new(Level::Cycle, vec![Field::Data]).unwrap();
        check(&v, &step, 0, &data_only).unwrap();
        step.bus.pop();
        assert!(check(&v, &step, 0, &data_only).is_err());
        assert!(Selection::new(Level::Instruction, vec![Field::Address]).is_err());
        let pc = Selection::new(Level::Instruction, vec![Field::Pc]).unwrap();
        check(&v, &step, 0, &pc).unwrap();
        step.state.pc ^= 1;
        assert!(check(&v, &step, 0, &pc).is_err());
    }
}
