//! Transport to the Lean instruction model. Only inputs cross into the model.
use anyhow::{Context, Result, ensure};
use serde::Deserialize;
use std::{
    fmt::Write as _,
    io::Write as _,
    path::Path,
    process::{Command, Stdio},
    thread,
};

pub mod console;
pub mod nrom;
pub mod programs;
mod reply;
pub mod vectors;

#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
pub struct State {
    pub pc: u16,
    pub s: u8,
    pub a: u8,
    pub x: u8,
    pub y: u8,
    pub p: u8,
}

#[derive(Clone, Debug, Deserialize)]
pub struct Case {
    #[serde(flatten)]
    pub initial: State,
    pub ram: Vec<(u16, u8)>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Step {
    pub halted: bool,
    pub state: State,
    pub bus: Vec<(u16, u8, bool)>,
    pub post: Vec<(u16, u8)>,
}

fn batch<'a>(
    oracle: &Path,
    cases: impl Iterator<Item = &'a Case>,
    count: usize,
    nmos: bool,
) -> Result<Vec<Step>> {
    ensure!((1..=4096).contains(&count), "expected 1..4096 instructions");
    let mut payload = String::new();
    let mut requests = 0;
    for case in cases {
        requests += 1;
        let State { pc, s, a, x, y, p } = case.initial;
        write!(
            &mut payload,
            "{} {count} {pc} {s} {a} {x} {y} {p}",
            u8::from(nmos)
        )?;
        for (addr, data) in &case.ram {
            write!(&mut payload, " {addr} {data}")?;
        }
        payload.push('\n');
    }
    ensure!(requests > 0, "no input cases");
    let mut child = Command::new(oracle)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .with_context(|| format!("start {} (run lake build mos6502-oracle)", oracle.display()))?;
    let mut pipe = child.stdin.take().context("oracle stdin unavailable")?;
    // A full opcode file exceeds pipe capacity in both directions.
    let writer = thread::spawn(move || pipe.write_all(payload.as_bytes()));
    let output = child.wait_with_output()?;
    let sent = writer
        .join()
        .map_err(|_| anyhow::anyhow!("input writer stopped"))?;
    ensure!(
        output.status.success(),
        "Lean failed: {}",
        String::from_utf8_lossy(&output.stderr).trim()
    );
    sent?;
    let rows = reply::parse(std::str::from_utf8(&output.stdout)?)?;
    if count == 1 {
        ensure!(
            rows.len() == requests,
            "expected {requests} replies, got {}",
            rows.len()
        );
    } else {
        ensure!(
            requests == 1 && !rows.is_empty() && rows.len() <= count,
            "wrong program response length"
        );
        ensure!(
            rows.len() == count || rows.last().unwrap().halted,
            "program stopped before requested instruction"
        );
        ensure!(
            rows[..rows.len() - 1].iter().all(|s| !s.halted),
            "output after JAM"
        );
    }
    Ok(rows)
}

pub fn execute(oracle: &Path, case: &Case, count: usize, nmos: bool) -> Result<Vec<Step>> {
    batch(oracle, std::iter::once(case), count, nmos)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_short_or_malformed_steps() {
        for row in [
            "",
            "0 0 0 0 0 0 0",
            "0 0 0 0 0 0 0 1 2",
            "2 0 0 0 0 0 0 1 2 1",
            "0 0 0 0 0 0 0 17 256 1",
            "0 0 0 0 0 0 0 1 1 2",
        ] {
            assert!(reply::parse(&format!("{row} | 0 0")).is_err(), "{row}");
        }
    }
}
