//! Mr. X's first attack on floor 5. The table assumes ordinary forward motion,
//! an uninterrupted clock and a jump kick that can overlap on both Thomas turns.
//! The delay sweep checks actual inputs separately. Neither grades a finish.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, load};
use sha2::{Digest, Sha256};
use std::{env, path::Path};

const RESET: usize = 11_515;
const PREFIX: usize = 12_803;
const HASH: &str = "36c649d8709d8e8e4713d08bb46343563453fe283473f57e2f3729c9fbfffe90";
const CHECKPOINT: usize = 12_855;
// At the checkpoint Thomas stands at x = 344 px with 224/256 carried
// toward the exit. Mr. X waits at 256 px and attacks on the update AFTER
// the gap reaches 32 px. Count eighths of a pixel for the 9/8 px walk.
const fn first_attack(saved_steps: usize) -> usize {
    let gap = (344 - 256 - 32) * 8 - 7;
    CHECKPOINT + (gap - saved_steps * 9).div_ceil(9) + 1
}
const BASE: usize = first_attack(0);
const LAST: usize = 12_957;

// $84CF seeds each byte with 6. $833B mixes bit 1 of the first two
// bytes into carry and rotates all eight bytes in address order.
fn next_rng(state: u64) -> u64 {
    let feedback = ((state >> 57) ^ (state >> 49)) & 1;
    (state >> 1) | (feedback << 63)
}

struct Rolls([u64; LAST - RESET + 1]);

impl Rolls {
    fn new() -> Self {
        let mut rolls = [0; LAST - RESET + 1];
        rolls[0] = u64::from_be_bytes([6; 8]);
        for i in 1..rolls.len() {
            rolls[i] = next_rng(rolls[i - 1]);
        }
        Self(rolls)
    }

    fn bytes(&self, row: usize) -> [u8; 8] {
        self.0[row - RESET].to_be_bytes()
    }

    // $D5CE reads $19. The second comparison explicitly excludes $FF.
    fn attack(&self, row: usize) -> u8 {
        match self.bytes(row)[1] {
            0..=83 => 2,
            84..=167 | 255 => 3,
            _ => 4,
        }
    }

    // $C26A consumes the first overlap. $D38A checks $1C on each
    // intervening update, including the next collision frame. Phase 4
    // ducks below a jump kick. The first attack stage lasts 20 updates.
    fn window(&self, attack: usize, alert: usize) -> bool {
        self.attack(attack) != 4
            && (RESET..=LAST - 2).contains(&alert)
            && (alert - RESET).is_multiple_of(2)
            && (attack..attack + 18).contains(&alert)
            && self.bytes(alert + 1)[4] > 78
            && self.bytes(alert + 2)[4] > 78
    }

    // Test possible alerts up to 8 frames after attack selection, even if
    // a particular launch cannot deliver them. This is an optimistic gate.
    fn earliest(&self, attack: usize) -> Option<usize> {
        (attack..=attack + 8)
            .find(|&t| self.window(attack, t))
            .map(|t| t + 2)
    }
}

// $D307 starts 7 ticks on the update following damage. $D426 loads the
// four-tick wait AFTER $8323 has ticked. No extra reset or long separation.
fn expires(hit: usize) -> usize {
    let reload = hit + 8;
    RESET + 1 + 11 * ((reload - RESET).div_ceil(11) + 3)
}

fn table(rolls: &Rolls) {
    eprintln!("Hypothetical motion gains only. Rows count completed controller frames from 1.");
    println!("steps_saved,first_attack,phase,earliest_jump_hit,wait_expires");
    for gain in 0..=21 {
        let first = first_attack(gain);
        let phase = rolls.attack(first);
        match rolls.earliest(first) {
            Some(hit) => println!("{gain},{first},{phase},{hit},{}", expires(hit)),
            None => println!("{gain},{first},{phase},,"),
        }
    }
}

fn step(m: &mut Machine, p: u8) -> Result<&[u8; 2048], String> {
    m.advance([p, 0], Output::State).map(|f| f.ram)
}

#[derive(Default, Debug, PartialEq)]
struct Events {
    attack: Option<usize>,
    alert: Option<usize>,
    hit: Option<(usize, u8)>,
}

impl Events {
    fn observe(&mut self, row: usize, r: &[u8; 2048], rolls: &Rolls) -> Result<(), String> {
        if r[0x18..0x20] != rolls.bytes(row) {
            return Err(format!(
                "row {row}: expected random sequence from the floor 5 reset"
            ));
        }
        if self.attack.is_none() && (2..=4).contains(&r[0x7b]) {
            let phase = rolls.attack(row);
            if r[0x7b] != phase {
                return Err(format!(
                    "row {row}: expected phase {phase}, saw {}",
                    r[0x7b]
                ));
            }
            self.attack = Some(row);
        }
        if r[0x38c] != 0 {
            self.alert.get_or_insert(row);
        }
        let hp = r[0x4a5];
        if hp < 48 && self.hit.is_none() {
            self.hit = Some((row, hp));
            // Two grounded kicks heal to 40 HP. They have different guard rules.
            if hp == 40 {
                return Ok(());
            }
            let a = self
                .attack
                .ok_or_else(|| format!("row {row}: no attack before kick"))?;
            let b = self
                .alert
                .ok_or_else(|| format!("row {row}: no alert before kick"))?;
            if !(23..=24).contains(&hp) || b + 2 != row || !rolls.window(a, b) {
                return Err(format!(
                    "row {row}: unexpected {hp} HP after attack {a} and alert {b}"
                ));
            }
        }
        if let Some((hit, 23 | 24)) = self.hit
            && row == hit + 8
        {
            let expected = expires(hit);
            let actual = row + usize::from(r[0x20]) + 1 + 33;
            if r[0x3c] != 4 || expected != actual {
                return Err(format!(
                    "row {row}: expected 4 ticks ending on {expected}, saw {} ticks with phase {}",
                    r[0x3c], r[0x20]
                ));
            }
        }
        Ok(())
    }
}

fn control(root: &Machine, pads: &[u8], rolls: &Rolls) -> Result<(), String> {
    let mut original = root.clone();
    let mut seen = Events::default();
    for (i, &p) in pads.iter().enumerate().take(LAST).skip(PREFIX) {
        let row = i + 1;
        let r = step(&mut original, p)?;
        if row == CHECKPOINT {
            let at = (
                u16::from_le_bytes([r[0xd4], r[0xe5]]),
                r[0x49e],
                u16::from_le_bytes([r[0xd3], r[0xe4]]),
            );
            if at != (344, 224, 256) {
                return Err(format!(
                    "row {row}: expected x 344, fraction 224 and boss at 256, saw {at:?}"
                ));
            }
        }
        seen.observe(row, r, rolls)?;
        if row >= 12_915 {
            let ticks = (12_957 - row).div_ceil(11);
            if usize::from(r[0x3c]) != ticks {
                return Err(format!(
                    "row {row}: expected {ticks} ticks of retreat, saw {}",
                    r[0x3c]
                ));
            }
        }
    }
    let expected = Events {
        attack: Some(BASE),
        alert: Some(BASE),
        hit: Some((12_907, 23)),
    };
    if seen != expected {
        return Err(format!("control: expected {expected:?}, saw {seen:?}"));
    }
    Ok(())
}

fn check(image: &[u8], pads: &[u8], rolls: &Rolls) -> Result<(), String> {
    let first = pads.get(..LAST).ok_or("need 12,957 input rows")?;
    if hex::encode(Sha256::digest(first)) != HASH {
        return Err(format!(
            "expected SHA-256 {HASH} for the first 12,957 inputs"
        ));
    }
    let mut root = Machine::load_with_ports(image, true, true)?;
    for _ in 0..STARTUP_PICTURES {
        step(&mut root, 0)?;
    }
    for &p in &first[..PREFIX] {
        step(&mut root, p)?;
    }
    control(&root, pads, rolls)?;
    let mut counts = [0usize; 3];
    let mut trials = 0;
    let mut gates = 0;
    for delay in 0..=5 {
        let mut m = root.clone();
        for row in PREFIX + 1..12_857 {
            step(&mut m, if row <= PREFIX + delay { 0 } else { 64 })?;
        }
        let mut early = None;
        let mut count = 0;
        for launch in 12_857..=12_898 {
            let mut jump = m.clone();
            let pad = |row| {
                if (launch..launch + 2).contains(&row) {
                    80
                } else {
                    64
                }
            };
            for row in 12_857..12_899 {
                step(&mut jump, pad(row))?;
            }
            for kick in 12_899..=12_912 {
                trials += 1;
                let mut branch = jump.clone();
                let mut events = Events::default();
                for row in 12_899..=12_920 {
                    let p = if (kick..kick + 3).contains(&row) {
                        66
                    } else {
                        pad(row)
                    };
                    let r = step(&mut branch, p)?;
                    events.observe(row, r, rolls).map_err(|err| {
                        format!("delay {delay}, launch {launch}, kick {kick}: {err}")
                    })?;
                }
                gates += usize::from(events.attack.is_some());
                if let Some((row, hp)) = events.hit {
                    if hp == 40 {
                        counts[2] += 1;
                    } else {
                        counts[usize::from(hp - 23)] += 1;
                        early = Some(early.unwrap_or(row).min(row));
                        count += 1;
                    }
                }
            }
        }
        let expected = [
            (0, None),
            (147, Some(12_907)),
            (0, None),
            (0, None),
            (90, Some(12_911)),
            (88, Some(12_911)),
        ][delay];
        if (count, early) != expected {
            return Err(format!(
                "delay {delay}: expected (jump hits, first row) {expected:?}, saw ({count}, {early:?})"
            ));
        }
        let when = early.map_or_else(|| "none".into(), |n| format!("frame {n}"));
        println!("Delay {delay}f, {count} first jump hits, earliest {when}");
    }
    if (trials, gates, counts) != (3528, 2899, [149, 176, 2]) {
        return Err(format!(
            "expected 3528 trials, 2899 first attacks and [149, 176, 2] hits leaving 23/24/40 HP, saw {trials}, {gates} and {counts:?}"
        ));
    }
    println!(
        "{trials} schedules, {gates} first attacks, {} first jump hits, {} grounded kicks",
        counts[0] + counts[1],
        counts[2]
    );
    Ok(())
}

fn main() -> Result<(), String> {
    let rolls = Rolls::new();
    let args: Vec<_> = env::args().skip(1).collect();
    match args.as_slice() {
        [] => {
            table(&rolls);
            Ok(())
        }
        [rom, movie] => {
            let (image, pads) = load(Path::new(rom), Path::new(movie))?;
            check(&image, &pads, &rolls)
        }
        _ => Err("usage: mrx_phase [ROM MOVIE]".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn baseline_and_duck() {
        let rolls = Rolls::new();
        assert_eq!(rolls.attack(BASE), 3);
        assert_eq!(rolls.attack(BASE - 1), 4);
        assert_eq!(rolls.earliest(BASE - 1), None);
        assert_eq!(rolls.earliest(BASE), Some(12907));
        assert_eq!(expires(12907), 12957);
    }
    #[test]
    fn guard_delays_the_earliest_hit() {
        let rolls = Rolls::new();
        assert_eq!(rolls.attack(BASE - 3), 3);
        assert!(!rolls.window(BASE - 3, 12903));
        assert!(rolls.window(BASE - 3, 12905));
        assert!(!rolls.window(BASE - 3, 12906));
        assert_eq!(rolls.earliest(BASE - 3), Some(12907));
        assert_eq!(rolls.earliest(BASE - 7), Some(12901));
        assert_eq!(expires(12901), 12946);
    }
    #[test]
    fn a_reaction_ending_on_the_tick_misses_it() {
        assert_eq!(expires(12_904), 12_946);
        assert_eq!(expires(12_905), 12_957);
    }
    #[test]
    fn bad_prefix_is_rejected_before_running() {
        let rolls = Rolls::new();
        assert!(check(&[], &[], &rolls).is_err());
        assert!(check(&[], &[0; 12957], &rolls).is_err());
    }
}
