//! Test every three-input continuation of the low kick that alerts Mr. X.
//! This checks selected fields at one update. It cannot grade a clear.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, legal_mask, load};
use sha2::{Digest, Sha256};
use std::{env, path::Path};

const ALERT: usize = 12_929;
const PREFIX: &str = "776b59786053fe7baa946357fad07cdd2f30e19aa7c684a977da67904918067c";
const FIELDS: [usize; 13] = [
    0x50, 0x51, 0x5f, 0xd4, 0xe5, 0x49e, 0x67, 0x23, 0x4a6, 0x4a5, 0x7a, 0x7b, 0x38c,
];
type Observation = [u8; FIELDS.len()];
// Display, mode, floor, Thomas's world X (low/high), fraction, walk,
// lock, health, Mr. X's health, attack step, phase and alert.
const BEFORE: Observation = [1, 2, 4, 18, 1, 160, 0, 0, 48, 24, 0, 1, 1];
const AFTER: Observation = [1, 2, 4, 18, 1, 160, 0, 10, 36, 24, 2, 5, 1];

fn observe(machine: &Machine) -> Observation {
    FIELDS.map(|offset| machine.ram()[offset])
}

fn check(frame: usize, seen: Observation, want: Observation) -> Result<(), String> {
    for (i, address) in FIELDS.iter().enumerate() {
        if seen[i] != want[i] {
            return Err(format!(
                "frame {frame}, ${address:04X}: expected {}, saw {}",
                want[i], seen[i]
            ));
        }
    }
    Ok(())
}

fn advance(m: &mut Machine, p: u8) -> Result<(), String> {
    m.advance([p, 0], Output::State).map(|_| ())
}

fn run(rom: &[u8], pads: &[u8]) -> Result<(), String> {
    let prefix = pads
        .get(..ALERT)
        .ok_or("need the first 12,929 input rows")?;
    let digest = hex::encode(Sha256::digest(prefix));
    if digest != PREFIX {
        return Err(format!("expected prefix {PREFIX}, saw {digest}"));
    }
    let mut m = Machine::load_with_ports(rom, true, true)?;
    for _ in 0..STARTUP_PICTURES {
        advance(&mut m, 0)?;
    }
    for &p in prefix {
        advance(&mut m, p)?;
    }
    check(ALERT, observe(&m), BEFORE)?;
    let actions: Vec<_> = (0..=255).filter(|&p| legal_mask(p)).collect();
    let mut n = 0;
    let mut control = false;
    for &a in &actions {
        let mut one = m.clone();
        advance(&mut one, a)?;
        for &b in &actions {
            let mut two = one.clone();
            advance(&mut two, b)?;
            for &c in &actions {
                let mut three = two.clone();
                advance(&mut three, c)?;
                check(ALERT + 3, observe(&three), AFTER)
                    .map_err(|e| format!("pads [{a}, {b}, {c}]: {e}"))?;
                control |= [a, b, c] == [64, 64, 64];
                n += 1;
            }
        }
    }
    if n != 46_656 || !control {
        return Err(format!(
            "expected 46,656 triples including Left on all three frames, saw {n}, control {control}"
        ));
    }
    println!(
        "{n} triples on frames 12,930–12,932 matched all 13 fields, including a 10-frame recovery at x = 274 px with fraction 160"
    );
    Ok(())
}

fn main() -> Result<(), String> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [rom, movie] = args.as_slice() else {
        return Err("usage: mrx_counter ROM MOVIE".into());
    };
    let (rom, pads) = load(Path::new(rom), Path::new(movie))?;
    run(&rom, &pads)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lock_and_fraction_are_independent() {
        check(ALERT + 3, AFTER, AFTER).unwrap();
        for (i, name) in [(5, "$049E"), (7, "$0023")] {
            let mut wrong = AFTER;
            wrong[i] -= 1;
            assert!(check(ALERT + 3, wrong, AFTER).unwrap_err().contains(name));
        }
    }

    #[test]
    fn check_prefix_before_boot() {
        assert!(run(&[], &[]).unwrap_err().contains("12,929"));
        assert!(run(&[], &[0; ALERT]).unwrap_err().contains("prefix"));
    }
}
