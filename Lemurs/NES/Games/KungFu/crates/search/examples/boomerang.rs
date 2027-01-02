//! Enumerate a two-jump fight and compare the contact assumptions in Route/Boomerang.lean.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, load};
use sha2::{Digest, Sha256};
use std::{env, path::Path};

const PREFIX: usize = 4260;
const STOP: usize = 4485;
const BEST: &str = "24e620e48508a4fecc593b56c6c349ab9aaea666c6c4882f875c48bbfb3b3ac8";
type Ram = [u8; 2048];

fn x(r: &Ram) -> u16 {
    u16::from_le_bytes([r[0xd4], r[0xe5]])
}
fn boss_x(r: &Ram) -> u16 {
    u16::from_le_bytes([r[0xd3], r[0xe4]])
}

fn pad(row: usize, jump: usize, kick: usize) -> u8 {
    if row == jump {
        0x90
    } else if row == kick {
        0x82
    } else {
        0x80
    }
}

#[derive(Clone, Default)]
struct Flight {
    launch: Option<usize>,
    kick: Option<usize>,
    hit: Option<usize>,
    landed: Option<usize>,
}

#[derive(Clone, Default)]
struct Events {
    first: Flight,
    second: Flight,
    boss: Option<u16>,
    exception: Option<&'static str>,
    stairs: Option<usize>,
    lost: Option<usize>,
}

impl Events {
    fn observe(&mut self, row: usize, before: &Ram, now: &Ram) {
        if now[0x4a6] > 48 || now[0x5c] < before[0x5c] {
            self.lost = Some(row);
            return;
        }
        if before[0x51] == 2 && now[0x51] == 3 {
            self.stairs = Some(row);
            return;
        }

        if let Some(boss) = self.boss
            && self.second.hit.is_none()
        {
            if boss_x(now) != boss || now[0x8c] != 4 && now[0x4a5] < 240 {
                self.exception.get_or_insert("boss moved or changed type");
            }
            if x(now) > x(before) && x(before) + 8 >= boss {
                self.exception.get_or_insert("walk beyond blocker");
            }
        }
        if let Some(t) = self.second.landed {
            if row <= t + 2 && (x(before), before[0x49e]) != (x(now), now[0x49e]) {
                self.exception.get_or_insert("movement after landing");
            }
            return;
        }
        let first = self.first.landed.is_none();
        let flight = if first {
            &mut self.first
        } else {
            &mut self.second
        };
        let action = now[0x69];
        if action & 4 != 0 {
            flight.launch.get_or_insert(row);
            if action & 0x30 == 0x10 {
                flight.kick.get_or_insert(row);
            }
        }
        if flight.hit.is_none()
            && if first {
                now[0x4a5] < 48
            } else {
                now[0x4a5] >= 240
            }
        {
            flight.hit = Some(row);
            if first {
                self.boss = Some(boss_x(now));
                if !(6..=23).contains(&boss_x(now).saturating_sub(x(now))) || now[0x7b] != 2 {
                    self.exception.get_or_insert("first contact geometry");
                }
            }
            if !flight.kick.is_some_and(|t| row - t <= 7) {
                self.exception.get_or_insert("hit outside kick");
            }
        }
        if flight.hit.is_some() && before[0x69] & 4 != 0 && action & 4 == 0 {
            flight.landed = Some(row);
            if !flight.kick.is_some_and(|t| row == t + 17) {
                self.exception.get_or_insert("interrupted flight");
            }
            if now[0x67] != 0 || (now[0x36f] & 4 == 0 && now[0x38f] == 0) {
                self.exception.get_or_insert("landing with earlier input");
            }
        }
    }
}

fn advance(m: &mut Machine, events: &mut Events, row: usize, pad: u8) -> Result<(), String> {
    let before = *m.ram();
    let now = m
        .advance([pad, 0], Output::State)
        .map_err(|e| format!("row {row}: {e}"))?
        .ram;
    events.observe(row, &before, now);
    Ok(())
}

#[derive(Default)]
struct Counts {
    openings: usize,
    trials: usize,
    landed: usize,
    interrupted: usize,
    min_gap: Option<usize>,
    entered: usize,
    earliest: Option<usize>,
    with_control: usize,
    changes: std::collections::BTreeMap<&'static str, usize>,
    steps: usize,
}

fn boot(rom: &[u8], pads: &[u8], rows: usize) -> Result<Machine, String> {
    if hex::encode(Sha256::digest(pads)) != BEST {
        return Err("expected the two-frame turn recording".into());
    }
    let mut machine = Machine::load_with_ports(rom, true, true)?;
    for _ in 0..STARTUP_PICTURES {
        machine.advance([0, 0], Output::State)?;
    }
    for &input in &pads[..rows] {
        machine.advance([input, 0], Output::State)?;
    }
    Ok(machine)
}

fn run(rom: &[u8], pads: &[u8]) -> Result<(), String> {
    let machine = boot(rom, pads, PREFIX)?;
    let mut control = machine.clone();
    let mut original = Events::default();
    for row in PREFIX + 1..=STOP {
        advance(&mut control, &mut original, row, pads[row - 1])?;
        if original.stairs.is_some() || original.lost.is_some() {
            break;
        }
    }
    if (
        original.first.hit,
        original.second.hit,
        original.stairs,
        original.exception,
    ) != (Some(4285), Some(4309), Some(4481), None)
    {
        return Err(format!(
            "unexpected control hits {:?}/{:?}, stairs {:?}, exception {:?}",
            original.first.hit, original.second.hit, original.stairs, original.exception
        ));
    }

    // A tap can be ignored when the animation blocks dispatch. Measure
    // actual landings for the second checkpoint and retain duplicate requests.
    let mut counts = Counts::default();
    for jump in 4261..=4276 {
        for kick in jump + 10..=jump + 23 {
            let mut first = machine.clone();
            let mut opening = Events::default();
            for row in PREFIX + 1..4320 {
                advance(&mut first, &mut opening, row, pad(row, jump, kick))?;
                counts.steps += 1;
                if opening.first.landed.is_some() || opening.lost.is_some() {
                    break;
                }
            }
            let Some(landing) = opening.first.landed else {
                continue;
            };
            counts.openings += 1;
            for launch in landing + 1..=landing + 7 {
                for strike in launch + 10..=launch + 23 {
                    counts.trials += 1;
                    let mut second = first.clone();
                    let mut trial = opening.clone();
                    for row in landing + 1..=STOP {
                        advance(&mut second, &mut trial, row, pad(row, launch, strike))?;
                        counts.steps += 1;
                        if trial.stairs.is_some()
                            || trial.lost.is_some()
                            || (row >= strike + 21 && trial.second.landed.is_none())
                        {
                            break;
                        }
                    }
                    if trial.second.landed.is_none() {
                        continue;
                    }
                    counts.landed += 1;
                    let hit1 = trial.first.hit.expect("opening landed after first hit");
                    let hit2 = trial.second.hit.expect("second landing follows knockout");
                    let gap = hit2 - hit1;
                    if let (Some(t), Some(k)) = (trial.second.launch, trial.second.kick) {
                        if t < landing + 2 || !(10..=23).contains(&(k - t)) {
                            trial.exception.get_or_insert("different launch window");
                        }
                    } else {
                        trial.exception.get_or_insert("no second jump kick");
                    }
                    if let Some(problem) = trial.exception {
                        *counts.changes.entry(problem).or_default() += 1;
                        counts.interrupted += 1;
                    } else if gap < 22 {
                        return Err(format!(
                            "rows {jump}/{kick}/{launch}/{strike}: expected gap ≥22, observed {gap}"
                        ));
                    }
                    counts.min_gap = Some(counts.min_gap.map_or(gap, |before| before.min(gap)));
                    if let Some(entry) = trial.stairs {
                        counts.entered += 1;
                        counts.earliest =
                            Some(counts.earliest.map_or(entry, |before| before.min(entry)));
                        if entry == 4481 {
                            counts.with_control += 1;
                        }
                        if entry < 4481 {
                            println!(
                                "rows {jump}/{kick}/{launch}/{strike}: earlier stairs on frame {entry}"
                            );
                        }
                    }
                }
            }
        }
    }
    let show = |frame: Option<usize>| frame.map_or_else(|| "none".to_owned(), |n| n.to_string());
    println!(
        "{} opening landings, {} second attacks tried, {} branch frames",
        counts.openings, counts.trials, counts.steps
    );
    println!(
        "{} knockouts followed by landing, {} exceptions {:?}, shortest hit gap {} frames",
        counts.landed,
        counts.interrupted,
        counts.changes,
        show(counts.min_gap)
    );
    println!(
        "{} stair entries by frame {STOP}, {} ties, earliest {}",
        counts.entered,
        counts.with_control,
        show(counts.earliest)
    );
    Ok(())
}
// Screen page 1 is visible. $AD4D would remove an ordinary enemy on page
// 2 when the low byte lies in 40..216. Type 4 branches away at $AD28.
fn removal_zone(page: u8, column: u8) -> bool {
    page != 1 && (40..216).contains(&column)
}

fn retreat(rom: &[u8], pads: &[u8]) -> Result<(), String> {
    const MASKS: [u8; 15] = [
        0, 16, 32, 64, 80, 96, 128, 144, 160, 81, 82, 145, 146, 65, 66,
    ];
    let mut prefix = boot(rom, pads, 4180)?;
    let mut closest = u16::MAX;
    let mut farthest = 0;
    let mut hidden = 0;
    let mut removable = 0;
    let mut trials = 0;
    let mut lost = 0;
    let mut defeated = 0;
    let mut updates = 0;
    let mut max_right = 0;
    for cut in 4181..=4309 {
        prefix.advance([pads[cut - 1], 0], Output::State)?;
        let ram = prefix.ram();
        if cut == 4309 {
            if ram[0x4a5] < 240 {
                return Err("expected the control knockout on frame 4309".to_owned());
            }
            break;
        }
        if ram[0x7e] != 1 {
            continue;
        }
        if ram[0x4a5] >= 240 {
            return Err(format!("early control knockout on frame {cut}"));
        }
        for mask in MASKS {
            for duration in [24, 180, 420] {
                trials += 1;
                let mut branch = prefix.clone();
                let mut off = false;
                let mut zone = false;
                for row in cut + 1..=cut + 610 {
                    let pad = if row <= cut + duration { mask } else { 0x90 };
                    let r = branch.advance([pad, 0], Output::State)?.ram;
                    if r[0x4a6] > 48 || r[0x5c] < ram[0x5c] {
                        lost += 1;
                        break;
                    }
                    if r[0x4a5] >= 240 {
                        defeated += 1;
                        break;
                    }
                    if (r[0x7e], r[0x8c]) != (1, 4)
                        || r[0x85] == 0
                        || r[0x51] == 3
                        || x(r) >= boss_x(r)
                    {
                        return Err(format!(
                            "check row {row}, prefix {cut}, mask {mask}, duration {duration}: expected live blocker ahead, x={} boss={} active={} state={} kind={} mode={}",
                            x(r),
                            boss_x(r),
                            r[0x7e],
                            r[0x85],
                            r[0x8c],
                            r[0x51]
                        ));
                    }
                    updates += 1;
                    off |= r[0xa4] >= 2;
                    zone |= r[0xa4] == 2 && removal_zone(r[0xa4], r[0x93]);
                    max_right = max_right.max(u16::from_le_bytes([r[0x93], r[0xa4]]));
                    closest = closest.min(boss_x(r) - x(r));
                    farthest = farthest.max(x(r));
                }
                hidden += usize::from(off);
                removable += usize::from(zone);
            }
        }
    }
    println!(
        "{trials} trials, {updates} live observations, {lost} lethal player hits, {defeated} knockouts, {} still unresolved",
        trials - lost - defeated
    );
    println!(
        "{hidden} trials off the right edge, {removable} in the ordinary removal zone, maximum screen x = {} px",
        max_right - 256
    );
    println!("Smallest gap {closest} px, farthest Thomas x = {farthest} px");
    Ok(())
}

fn main() -> Result<(), String> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [rom, movie, rest @ ..] = args.as_slice() else {
        return Err("usage: boomerang ROM MOVIE [retreat]".into());
    };
    let (rom, pads) = load(Path::new(rom), Path::new(movie))?;
    match rest {
        [] => run(&rom, &pads),
        [op] if op == "retreat" => retreat(&rom, &pads),
        _ => Err("usage: boomerang ROM MOVIE [retreat]".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn require_an_airborne_transition_for_the_jump_checkpoint() {
        let mut e = Events::default();
        let mut r = [0; 2048];
        r[0x4a5] = 23;
        e.observe(1, &r, &r);
        assert_eq!(e.first.landed, None);
        let mut airborne = r;
        airborne[0x69] = 5;
        e.observe(2, &airborne, &r);
        assert_eq!(e.first.landed, Some(2));
    }

    #[test]
    fn carry_can_cover_two_pixels_only_from_outside_the_blocking_gap() {
        for (start, permitted) in [(91, true), (92, false)] {
            let mut e = Events {
                boss: Some(100),
                ..Events::default()
            };
            let mut r = [0; 2048];
            r[0x4a5] = 48;
            r[0x8c] = 4;
            r[0xd3] = 100;
            r[0xd4] = start;
            let mut next = r;
            next[0xd4] += 2;
            e.observe(1, &r, &next);
            assert_eq!(e.exception.is_none(), permitted);
        }
    }

    #[test]
    fn moving_the_thrower_leaves_the_stationary_model() {
        let mut e = Events {
            boss: Some(100),
            ..Events::default()
        };
        let mut r = [0; 2048];
        r[0x4a5] = 48;
        r[0x8c] = 4;
        r[0xd3] = 101;
        e.observe(1, &r, &r);
        assert_eq!(e.exception, Some("boss moved or changed type"));
    }
}

#[test]
fn ordinary_culling_skips_the_screen_and_both_margins() {
    assert!(!removal_zone(1, 100));
    assert!(!removal_zone(2, 39));
    assert!(removal_zone(2, 40));
    assert!(removal_zone(2, 215));
    assert!(!removal_zone(2, 216));
}
