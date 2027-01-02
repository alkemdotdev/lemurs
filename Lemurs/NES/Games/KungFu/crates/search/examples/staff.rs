//! Follow the staff fighter's slot across retreats, hits and offscreen movement.
//! See Route/Staff.md for the controller schedules and the three-row check.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, legal_mask, load};
use sha2::{Digest, Sha256};
use std::{env, path::Path};

type Ram = [u8; 2048];
const SEED: &str = "24e620e48508a4fecc593b56c6c349ab9aaea666c6c4882f875c48bbfb3b3ac8";
const END: usize = 2280;

fn step(m: &mut Machine, pad: u8) -> Result<&Ram, String> {
    m.advance([pad, 0], Output::State).map(|frame| frame.ram)
}

fn positions(r: &Ram) -> (u16, u16) {
    (
        u16::from_le_bytes([r[0xd4], r[0xe5]]),
        u16::from_le_bytes([r[0xd3], r[0xe4]]),
    )
}

fn grabbed(r: &Ram) -> bool {
    r[0x373] != 0 || r[0x374] != 0
}

#[derive(Debug, Clone, Copy)]
enum Policy {
    Hold,
    Escape,
    Return,
    Jump,
}

impl Policy {
    fn input(self, start: usize, row: usize, mask: u8, grip: bool) -> u8 {
        match self {
            Self::Hold => mask,
            Self::Jump if row < start + 6 => mask,
            Self::Return if row < start + 60 => mask,
            _ if grip => [64, 80, 65, 128][row % 4],
            Self::Escape => mask,
            Self::Jump if row % 41 < 2 => 80,
            Self::Jump if matches!(row % 41, 12 | 13) => 66,
            _ => 64,
        }
    }
}

#[derive(Default, Debug)]
struct Totals {
    ko: usize,
    death: usize,
    unfinished: usize,
    live: usize,
    offscreen: usize,
    removal_band: usize,
    shoves: usize,
    closest: Option<u16>,
}

fn trial(
    mut machine: Machine,
    start: usize,
    mask: u8,
    policy: Policy,
    count: &mut Totals,
) -> Result<(), String> {
    for row in start..=END {
        let before = machine.ram();
        let shove = before[0x495] != 0 && before[0x7a] == 3;
        let (_, old_boss) = positions(before);
        let pad = policy.input(start, row, mask, grabbed(before));
        let r = step(&mut machine, pad)?;
        if r[0x4a5] >= 128 {
            count.ko += 1;
            return Ok(());
        }
        let (x, boss) = positions(r);
        if r[0x51] == 3 || x <= boss || r[0x8c] != 3 {
            return Err(format!(
                "row {row}: check possible bypass, mode {}, Thomas x={x}, boss x={boss}, type {}, health {}",
                r[0x51], r[0x8c], r[0x4a5]
            ));
        }
        if r[0x4a6] >= 128 {
            count.death += 1;
            return Ok(());
        }
        if (r[0x51], r[0x5f]) != (2, 0) {
            return Err(format!(
                "row {row}: unexpected mode {} or floor index {}",
                r[0x51], r[0x5f]
            ));
        }
        count.live += 1;
        count.closest = Some(count.closest.map_or(x - boss, |gap| gap.min(x - boss)));
        if r[0xa4] != 1 {
            count.offscreen += 1;
            // Compare the end-of-row position with the range at $AD4D.
            if (0x28..0xd8).contains(&r[0x93]) {
                count.removal_band += 1;
            }
        }
        if shove {
            let expected = old_boss.saturating_sub(14).max(112);
            if boss != expected {
                return Err(format!(
                    "row {row}: expected shove to x={expected}, saw {boss}"
                ));
            }
            if count.shoves == 0 {
                println!(
                    "First shove: {policy:?}, start {start}, mask {mask}, row {row}, Thomas x={x}, staff x={old_boss} to {boss}, staff HP {}",
                    r[0x4a5]
                );
            }
            count.shoves += 1;
        }
    }
    count.unfinished += 1;
    Ok(())
}

fn triples(checkpoint: &Machine, masks: &[u8]) -> Result<[usize; 4], String> {
    let mut bins = [0; 4];
    for &a in masks {
        let mut one = checkpoint.clone();
        step(&mut one, a)?;
        for &b in masks {
            let mut two = one.clone();
            step(&mut two, b)?;
            for &c in masks {
                let mut three = two.clone();
                let r = step(&mut three, c)?;
                let seen = [
                    r[0xd4], r[0xe5], r[0x49e], r[0x67], r[0x373], r[0x374], r[0x4a5], r[0x4a6],
                    r[0x51], r[0x5f],
                ];
                let expected = [53, 1, 224, 0, 1, 0, 24, 13, 2, 0];
                if seen != expected || r[0x378] >= 4 {
                    return Err(format!(
                        "row 1755, pads [{a},{b},{c}]: expected {expected:?} with <4 shakes, saw {seen:?} with {} shakes",
                        r[0x378]
                    ));
                }
                bins[usize::from(r[0x378])] += 1;
            }
        }
    }
    Ok(bins)
}

// Times in the table below count input rows from 1. Stop each edit at the
// floor-2 load. The full-game replay remains the only finish judge.
fn airborne(checkpoint: &Machine, original: &[u8]) -> Result<(), String> {
    // delay, first Up, first B, expected [stairs, y, auto-walk, bonus, next load].
    // Zero in the final field marks a lost life on the late attempt.
    for (delay, jump, kick, expected) in [
        (0, 0, 0, [1969, 135, 2072, 2366, 2885]),
        (26, 1966, 1988, [1995, 108, 2105, 2399, 2918]),
        (27, 1966, 1988, [1996, 116, 2177, 2350, 2874]),
        (27, 1966, 0, [1996, 132, 2177, 2398, 2918]),
        (27, 0, 0, [1996, 143, 2177, 2422, 2951]),
        (27, 1978, 0, [1996, 116, 2177, 2350, 2874]),
        (28, 1966, 1988, [0; 5]),
    ] {
        let mut m = checkpoint.clone();
        let mut seen = [0; 5];
        let mut loss = None;
        for row in 1935..=3000 {
            let pad = if delay == 0 {
                original[row - 1]
            } else if row < 1935 + delay || seen[0] != 0 {
                0
            } else if (jump..jump + 2).contains(&row) {
                80
            } else if (kick..kick + 2).contains(&row) {
                66
            } else {
                64
            };
            let r = step(&mut m, pad)?;
            if r[0x5c] < 3 {
                loss = Some(row);
                break;
            }
            if r[0x5f] == 1 {
                seen[4] = row;
                break;
            }
            if r[0x51] != 3 {
                continue;
            }
            if seen[0] == 0 {
                seen[0] = row;
                seen[1] = usize::from(r[0xb6]);
                if delay == 27 && (positions(r).0, r[0x4a6], r[0x64]) != (84, 255, 0) {
                    return Err(format!(
                        "row {row}: expected x=84 and lethal knife with edge 0, saw x={}, health {}, edge {}",
                        positions(r).0,
                        r[0x4a6],
                        r[0x64]
                    ));
                }
            }
            if r[0x60] == 3 && seen[2] == 0 {
                seen[2] = row;
            }
            if r[0x60] == 4 && seen[3] == 0 {
                seen[3] = row;
            }
        }
        if seen != expected || loss != (delay == 28).then_some(2213) {
            return Err(format!(
                "wait {delay}, Up {jump}, B {kick}: expected {expected:?}, saw {seen:?}, life loss {loss:?}"
            ));
        }
        println!("wait {delay}, Up {jump}, B {kick}: {seen:?}, life loss {loss:?}");
    }
    Ok(())
}

fn main() -> Result<(), String> {
    let args = env::args().skip(1).collect::<Vec<_>>();
    let [image, movie] = args.as_slice() else {
        return Err("usage: staff ROM MOVIE".into());
    };
    let (rom, pads) = load(Path::new(image), Path::new(movie))?;
    let id = hex::encode(Sha256::digest(&pads));
    if id != SEED {
        return Err(format!("expected P1 {SEED}, saw {id}"));
    }
    let mut m = Machine::load_with_ports(&rom, true, true)?;
    for _ in 0..STARTUP_PICTURES {
        step(&mut m, 0)?;
    }
    let masks: Vec<_> = (0u8..=255).filter(|&p| legal_mask(p)).collect();
    let mut count = Totals::default();
    for row in 1..=END {
        if row == 1935 {
            airborne(&m, &pads)?;
        }
        if row == 1753 {
            let bins = triples(&m, &masks)?;
            if bins != [4, 3084, 36904, 6664] {
                return Err(format!("unexpected shake histogram {bins:?}"));
            }
            println!("46,656 triples, shake counts 0 through 3: {bins:?}");
        }
        if (1662..=1766).contains(&row) && (row - 1662).is_multiple_of(4) {
            for &mask in &masks {
                for policy in [Policy::Hold, Policy::Escape, Policy::Return, Policy::Jump] {
                    trial(m.clone(), row, mask, policy, &mut count)
                        .map_err(|e| format!("start {row}, mask {mask}, {policy:?}: {e}"))?;
                }
            }
        }
        let r = step(&mut m, pads[row - 1])?;
        if (row == 1769 && r[0x4a5] != 255) || (row == 1969 && r[0x51] != 3) {
            return Err(format!(
                "control mismatch at row {row}: staff HP {}, mode {}",
                r[0x4a5], r[0x51]
            ));
        }
    }
    println!("Control knocked out the staff fighter on 1769 and reached stairs on 1969. {count:?}");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn shake_does_not_override_the_initial_hold() {
        assert_eq!(Policy::Hold.input(1758, 1764, 2, true), 2);
        assert_eq!(Policy::Jump.input(1758, 1763, 2, true), 2);
        assert_eq!(Policy::Jump.input(1758, 1764, 2, true), 64);
        assert_eq!(Policy::Return.input(1758, 1817, 2, true), 2);
        assert_eq!(Policy::Return.input(1758, 1818, 2, false), 64);
        assert_eq!(Policy::Escape.input(1758, 1758, 2, true), 65);
    }
    #[test]
    fn every_trial_uses_legal_inputs() {
        for mask in (0..=255).filter(|&p| legal_mask(p)) {
            for policy in [Policy::Hold, Policy::Escape, Policy::Return, Policy::Jump] {
                for row in 1662..=END {
                    for held in [false, true] {
                        assert!(legal_mask(policy.input(1662, row, mask, held)));
                    }
                }
            }
        }
    }
}
