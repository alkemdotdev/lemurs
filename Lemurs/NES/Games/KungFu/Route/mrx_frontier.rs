//! Exhaust the legal controller schedules from the first Mr. X hit.
//! Use the exact-state engine described in Retreat.md.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, legal_mask, load};
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, HashMap},
    env,
    hash::Hash,
    path::Path,
};

const HIT: usize = 12_907;
const BACK: usize = HIT + 8; // $D2F8, then seven fast timer decrements at $D482.
const PREFIX: &str = "8ff6ed547b416c9202db13862c3033abe6c5cd3f6c2f49ac7aaa50a3477a39a1";
const START_X: usize = 254; // Mr. X after the first 9 px retreat.
const START_FRAC: usize = 64;

const LAST: usize = 12_920;
const FIELDS: [usize; 17] = [
    0x51, 0x5f, 0x7b, 0x30, 0x3c, 0x20, 0x44, 0x49, 0x4a5, 0xd3, 0xe4, 0x49d, 0x38b, 0x38c, 0xd4,
    0xe5, 0x49e,
];
type Values = [u8; FIELDS.len()];
const RETREAT: Values = [
    2,
    4,
    1,
    0,
    4,
    8,
    1,
    120,
    24,
    START_X as u8,
    0,
    START_FRAC as u8,
    85,
    0,
    25,
    1,
    224,
];
const HIT_VALUES: Values = [2, 4, 3, 18, 0, 5, 0, 112, 23, 7, 1, 64, 85, 1, 29, 1, 96];

fn observe(m: &Machine) -> Values {
    FIELDS.map(|addr| m.ram()[addr])
}

fn check(row: usize, seen: Values, want: Values) -> Result<(), String> {
    for (i, address) in FIELDS.iter().enumerate() {
        if seen[i] != want[i] {
            return Err(format!(
                "row {row}, ${address:04X}: expected {}, saw {}",
                want[i], seen[i]
            ));
        }
    }
    Ok(())
}

fn advance(m: &mut Machine, pad: u8) -> Result<(), String> {
    m.advance([pad, 0], Output::State).map(|_| ())
}

// Every branch shares one legal history through the first hit. Each
// extension has a fixed length and checks play, floor and lives before
// merging. No controller latch, device state or pending event is projected
// away. In particular the 17 displayed fields are never the join key.
fn merge<K: Eq + Hash>(states: &mut HashMap<K, u128>, key: K, multiplicity: u128) {
    *states.entry(key).or_default() += multiplicity;
}

fn verify(rom: &[u8], pads: &[u8]) -> Result<(), String> {
    let prefix = pads.get(..HIT).ok_or("truncated first hit")?;
    let hash = hex::encode(Sha256::digest(prefix));
    if hash != PREFIX {
        return Err(format!("expected prefix {PREFIX}, saw {hash}"));
    }
    let mut control = Machine::load_with_ports(rom, true, true)?;
    for _ in 0..STARTUP_PICTURES {
        advance(&mut control, 0)?;
    }
    for &p in prefix {
        advance(&mut control, p)?;
    }
    check(HIT, observe(&control), HIT_VALUES)?;
    if control.ram()[0x495] != 1 {
        return Err("expected pending hit at $0495".into());
    }
    let actions: Vec<_> = (0..=255).filter(|&p| legal_mask(p)).collect();
    if actions.len() != 36 {
        return Err("expected exactly 36 legal pads".into());
    }
    let mut states = HashMap::from([(control.clone(), 1u128)]);
    let mut steps = 0;
    println!("row,assignments,machines,observations,cumulative_branch_steps");
    for row in HIT + 1..=LAST {
        // The original holds Left + B for one row, then Left.
        advance(&mut control, if row == HIT + 1 { 66 } else { 64 })?;
        let reference = observe(&control);
        if row == BACK {
            check(row, reference, RETREAT)?;
        }
        let mut next = HashMap::new();
        for (m, multiplicity) in states {
            for &pad in &actions {
                let mut n = m.clone();
                advance(&mut n, pad)?;
                steps += 1;
                let r = n.ram();
                if (r[0x51], r[0x5f], r[0x5c]) != (2, 4, 4) {
                    return Err(format!("row {row}: unexpected mode, floor or life count"));
                }
                merge(&mut next, n, multiplicity);
            }
        }
        let mut observations = BTreeMap::new();
        for (machine, &count) in &next {
            *observations.entry(observe(machine)).or_insert(0u128) += count;
        }
        let total = observations.values().sum::<u128>();
        if total != 36u128.pow((row - HIT) as u32) || !next.contains_key(&control) {
            return Err(format!("row {row}: missing schedules or control"));
        }
        if row < LAST {
            for &fields in observations.keys() {
                check(row, fields, reference)?;
            }
        } else {
            // Positive control. On the very next update the walk can
            // advance, stop or reverse. The model must distinguish them.
            let mut positions = Vec::new();
            for mut fields in observations.keys().copied() {
                positions.push((u16::from_le_bytes([fields[14], fields[15]]), fields[16]));
                fields[14..].copy_from_slice(&reference[14..]);
                check(row, fields, reference)?;
            }
            positions.sort_unstable();
            if positions != [(277, 64), (278, 32), (279, 64)] {
                return Err(format!(
                    "row {row}: unexpected X positions and fractions {positions:?}"
                ));
            }
        }
        println!(
            "{row},{total},{},{},{steps}",
            next.len(),
            observations.len()
        );
        states = next;
    }
    Ok(())
}

fn run() -> Result<(), String> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [rom, movie] = args.as_slice() else {
        return Err("usage: mrx_frontier ROM MOVIE".into());
    };
    let (rom, pads) = load(Path::new(rom), Path::new(movie))?;
    verify(&rom, &pads)
}

fn main() {
    if let Err(e) = run() {
        eprintln!("{e}");
        std::process::exit(1)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn collisions_keep_distinct_states_and_duplicate_counts() {
        #[derive(PartialEq, Eq)]
        struct Latch(u8);
        impl Hash for Latch {
            fn hash<H: std::hash::Hasher>(&self, h: &mut H) {
                h.write_u8(0);
            }
        }
        let mut states = HashMap::new();
        merge(&mut states, Latch(0), 37);
        merge(&mut states, Latch(1), 3);
        merge(&mut states, Latch(0), 4);
        assert_eq!(states.len(), 2);
        assert_eq!((states[&Latch(0)], states[&Latch(1)]), (41, 3));
    }

    #[test]
    fn wrong_fraction_reports_the_first_difference() {
        let mut seen = RETREAT;
        seen[11] = 0;
        seen[16] = 0;
        assert!(check(BACK, seen, RETREAT).unwrap_err().contains("$049D"));
    }

    #[test]
    fn pin_prefix_before_replay() {
        assert!(verify(&[], &[]).unwrap_err().contains("truncated"));
        assert!(verify(&[], &[0; HIT]).unwrap_err().contains("prefix"));
    }
}
