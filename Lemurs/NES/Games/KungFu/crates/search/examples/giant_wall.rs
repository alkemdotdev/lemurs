//! Replay the Giant's closest live approach on the US Game A cartridge.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, legal_mask, load};
use sha2::{Digest, Sha256};
use std::{env, path::Path};

const BASE: &str = "24e620e48508a4fecc593b56c6c349ab9aaea666c6c4882f875c48bbfb3b3ac8";
const EDITED: &str = "cdd5594a3e61686eaf583554c9370c274ed610211b38eaceeda07010d6c38529";
const FIRST: usize = 7253;
const LAST: usize = 7830;

const A: u8 = 1;
const B: u8 = 2;
const UP: u8 = 16;
const DOWN: u8 = 32;
const LEFT: u8 = 64;
const RIGHT: u8 = 128;

// Generated changes only. Hold each combination until the next listed row.
const EDITS: &[(usize, u8)] = &[
    (7253, UP),
    (7265, LEFT | A),
    (7266, DOWN),
    (7285, RIGHT),
    (7293, LEFT),
    (7297, UP | LEFT),
    (7298, LEFT),
    (7301, DOWN),
    (7313, LEFT),
    (7317, 0),
    (7321, LEFT),
    (7325, 0),
    (7329, LEFT),
    (7345, DOWN),
    (7389, LEFT),
    (7393, LEFT | B),
    (7394, UP | LEFT),
    (7457, 0),
    (7461, LEFT),
    (7469, LEFT | A),
    (7474, UP | LEFT),
    (7549, DOWN),
    (7553, RIGHT),
    (7557, DOWN),
    (7589, LEFT),
    (7597, RIGHT),
    (7601, LEFT),
    (7685, DOWN),
    (7729, LEFT),
    (7745, RIGHT | DOWN),
    (7748, RIGHT),
    (7753, LEFT),
];

fn edit(pads: &mut [u8]) -> Result<(), String> {
    let mut next = LAST + 1;
    if pads.len() < LAST {
        return Err(format!("need {LAST} controller rows"));
    }
    for &(at, keys) in EDITS.iter().rev() {
        if !(FIRST..next).contains(&at) || !legal_mask(keys) {
            return Err(format!("invalid change at row {at}"));
        }
        pads[at - 1..next - 1].fill(keys);
        next = at;
    }
    if next != FIRST {
        return Err("missing initial change".into());
    }
    Ok(())
}

fn check(row: usize, r: &[u8; 2048]) -> Result<(u16, u16), String> {
    let px = u16::from_le_bytes([r[0xd4], r[0xe5]]);
    let boss = u16::from_le_bytes([r[0xd3], r[0xe4]]);
    let gap = px
        .checked_sub(boss)
        .ok_or_else(|| format!("row {row}: Thomas passed the Giant"))?;
    let cached = u16::from_le_bytes([r[0x4e1], r[0x4e8]]);
    if (r[0x50], r[0x51], r[0x5f], r[0x5c]) != (1, 2, 2, 3) || r[0x4a6] > 48 {
        return Err(format!(
            "row {row}: expected live play on floor 3 with 3 lives, saw mode {}/{}, floor index {}, lives {}, HP {}",
            r[0x50], r[0x51], r[0x5f], r[0x5c], r[0x4a6]
        ));
    }
    if (r[0x8c], r[0x4a5], r[0x4ef]) != (5, 48, 1)
        || boss < 111
        || gap < 9
        || px < 120
        || cached != gap - 1
    {
        return Err(format!(
            "row {row}: expected the undamaged Giant ahead and distance equal to gap minus one, saw kind {}, HP {}, side {}, cached {cached}, X {px}/{boss}",
            r[0x8c], r[0x4a5], r[0x4ef]
        ));
    }
    let expected = match row {
        7820 => Some((123, 112, 192)),
        7821 => Some((122, 112, 224)),
        7822 => Some((122, 111, 224)),
        7823..=LAST => Some((120, 111, 0)),
        _ => None,
    };
    if let Some(boundary) = expected {
        let saw = (px, boss, r[0x49e]);
        if saw != boundary || r[0x67] != 2 || r[0x4a6] != 21 {
            return Err(format!(
                "row {row}: expected X positions and fraction {boundary:?}, Left, 21 HP. Saw {saw:?}, direction {}, {} HP",
                r[0x67], r[0x4a6]
            ));
        }
    }
    Ok((px, boss))
}

fn main() -> Result<(), String> {
    let args = env::args().skip(1).collect::<Vec<_>>();
    let [rom, movie] = args.as_slice() else {
        return Err("usage: giant_wall ROM MOVIE".into());
    };
    let (image, mut pads) = load(Path::new(rom), Path::new(movie))?;
    if hex::encode(Sha256::digest(&pads)) != BASE {
        return Err("expected the two-frame turn recording".into());
    }
    edit(&mut pads)?;
    if hex::encode(Sha256::digest(&pads[..LAST])) != EDITED {
        return Err("edited prefix digest differs".into());
    }
    let mut machine = Machine::load_with_ports(&image, true, true)?;
    for _ in 0..STARTUP_PICTURES {
        machine.advance([0, 0], Output::State)?;
    }
    for (i, &pad) in pads[..LAST].iter().enumerate() {
        let row = i + 1;
        let r = machine
            .advance([pad, 0], Output::State)
            .map_err(|e| format!("row {row}: {e}"))?
            .ram;
        if row >= FIRST - 1 {
            let (player, boss) = check(row, r)?;
            if (7820..=7824).contains(&row) || row == LAST {
                println!(
                    "frame {row}: Thomas {player} px, Giant {boss} px, gap {} px, fraction {}/256",
                    player - boss,
                    r[0x49e]
                );
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn every_change_is_legal_and_bounded() {
        let mut v = vec![8; LAST + 1];
        assert!(edit(&mut v[..LAST - 1]).is_err());
        edit(&mut v).unwrap();
        assert!(v[..FIRST - 1].iter().all(|&key| key == 8));
        assert!(v[FIRST - 1..LAST].iter().copied().all(legal_mask));
        assert_eq!(v[LAST], 8);
        assert_eq!(&v[7746..7754], &[160, 128, 128, 128, 128, 128, 64, 64]);
    }
    #[test]
    fn rejects_stale_distance_and_prior_death() {
        let mut r = [0; 2048];
        for (a, v) in [
            (0x50, 1),
            (0x51, 2),
            (0x5f, 2),
            (0x5c, 3),
            (0xd4, 120),
            (0xd3, 111),
            (0x4ef, 1),
            (0x4e1, 8),
            (0x67, 2),
            (0x4a6, 21),
            (0x8c, 5),
            (0x4a5, 48),
        ] {
            r[a] = v;
        }
        assert!(check(7823, &r).is_ok());
        for (a, v) in [
            (0x4e1, 10),
            (0x5c, 2),
            (0x4a5, 255),
            (0x51, 3),
            (0x49e, 224),
            (0xd4, 119),
        ] {
            let mut bad = r;
            bad[a] = v;
            assert!(check(7823, &bad).is_err());
        }
    }
}
