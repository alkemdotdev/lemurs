//! Check all legal controller prefixes in two late windows of the 3:30.287 run.
//! Merge only complete identical machines at the same depth, retaining path counts.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, legal_mask, load};
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, HashMap},
    env,
    path::Path,
};

#[derive(Clone, Copy)]
struct Study {
    first: usize,
    last: usize,
    floor: u8,
    deadline: usize,
    digest: &'static str,
}
const STAFF: Study = Study {
    first: 1735,
    last: 1756,
    floor: 0,
    deadline: 1959,
    digest: "81935e6b7a46eeed42cf1b0ac791c5a135dcaa98b032b47bb56cce42bd70cb20",
};
const WIZARD: Study = Study {
    first: 9876,
    last: 9895,
    floor: 3,
    deadline: 10075,
    digest: "fdbb556495341ba753ac7d23c7b84cdc21fc2c453033b2b04af4dba12b1d8709",
};
type Ram = [u8; 2048];

// Match Route.framesLeft in both directions. A walk must attempt one pixel beyond the
// final coordinate. $049E is the walking fraction, not the stair actor's.
fn earliest(study: Study, r: &Ram, row: usize) -> Result<usize, String> {
    let x = usize::from(u16::from_le_bytes([r[0xd4], r[0xe5]]));
    if (r[0x50], r[0x51], r[0x5f]) != (1, 2, study.floor) || !(80..=1712).contains(&x) {
        return Err(format!(
            "unexpected mode, floor or position at row {row}, inspect this branch"
        ));
    }
    let gap = if study.floor == 0 { x - 79 } else { 1713 - x };
    Ok(row + (gap * 256 - usize::from(r[0x49e])).div_ceil(288))
}

// The native check independently compares this distribution. None of these
// fields, even together, suffice for joining NES states.
const OBSERVED: [usize; 9] = [0xd4, 0xe5, 0x49e, 0x67, 0x23, 0x4a6, 0x4a5, 0x69, 0x68];

fn investigate(study: Study, rom: &[u8], pads: &[u8]) -> Result<(), String> {
    let opening = pads
        .get(..study.first - 1)
        .ok_or("recording ends before the window")?;
    let digest = hex::encode(Sha256::digest(opening));
    if digest != study.digest {
        return Err(format!(
            "prefix SHA-256 mismatch, expected {}, saw {digest}",
            study.digest
        ));
    }
    let mut initial = Machine::load_with_ports(rom, true, true)?;
    for &p in [0; STARTUP_PICTURES].iter().chain(opening) {
        initial.advance([p, 0], Output::State)?;
    }
    let actions: Vec<_> = (0..=255).filter(|&p| legal_mask(p)).collect();
    if actions.len() != 36 {
        return Err("expected 36 legal controls".into());
    }
    let mut states = HashMap::from([(initial, 1u128)]);
    let mut steps = 0;
    let mut rejected = 0u128;

    for row in study.first..=study.last {
        let mut next = HashMap::new();
        let mut observations = BTreeMap::new();
        rejected *= 36;
        for (machine, paths) in &states {
            for &pad in &actions {
                let mut child = machine.clone();
                let ram = child.advance([pad, 0], Output::State)?.ram;
                steps += 1;
                *observations
                    .entry(OBSERVED.map(|i| ram[i]))
                    .or_insert(0u128) += *paths;
                if earliest(study, ram, row)? > study.deadline {
                    rejected += *paths;
                } else {
                    *next.entry(child).or_insert(0u128) += *paths;
                }
            }
        }
        // Count every possible continuation of an already rejected prefix.
        if rejected + next.values().sum::<u128>() != 36u128.pow((row + 1 - study.first) as u32) {
            return Err(format!("lost a controller prefix on row {row}"));
        }
        for (key, count) in observations {
            print!("{row}");
            for v in key {
                print!(",{v}")
            }
            println!(",{count}");
        }
        eprintln!(
            "row {row}: {} states after {} transitions",
            next.len(),
            steps
        );
        states = next;
    }
    if !states.is_empty() {
        return Err(format!("{} states still fit the deadline", states.len()));
    }
    eprintln!("{rejected} schedules excluded under ordinary continuation rules");
    Ok(())
}

fn main() -> Result<(), String> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [rom, movie] = args.as_slice() else {
        return Err("usage: emulated-windows ROM MOVIE".into());
    };
    let (image, pads) = load(Path::new(rom), Path::new(movie))?;
    println!("row,x_lo,x_hi,fraction,walk,lock,health,boss,action,pose,paths");
    investigate(STAFF, &image, &pads)?;
    investigate(WIZARD, &image, &pads)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn carry_changes_the_deadline_by_one() {
        let mut r = [0; 2048];
        r[0x50] = 1;
        r[0x51] = 2;
        r[0x5f] = 3;
        [r[0xd4], r[0xe5]] = 1510u16.to_le_bytes();
        r[0x49e] = 128;
        assert_eq!(earliest(WIZARD, &r, 9895), Ok(WIZARD.deadline));
        r[0x49e] = 127;
        assert_eq!(earliest(WIZARD, &r, 9895), Ok(WIZARD.deadline + 1));
        r[0x51] = 3;
        assert!(earliest(WIZARD, &r, 9895).is_err());
    }

    #[test]
    fn left_exit_uses_the_other_direction() {
        let mut r = [0; 2048];
        r[0x50] = 1;
        r[0x51] = 2;
        [r[0xd4], r[0xe5]] = 309u16.to_le_bytes();
        r[0x49e] = 224;
        assert_eq!(earliest(STAFF, &r, 1755), Ok(1959));
        assert_eq!(earliest(STAFF, &r, 1756), Ok(1960));
        assert!(earliest(WIZARD, &r, 1756).is_err());
    }

    #[test]
    fn reject_an_unmatched_prefix_before_booting() {
        assert!(
            investigate(WIZARD, &[], &[0; 9875])
                .unwrap_err()
                .contains("prefix SHA-256")
        );
    }
}
