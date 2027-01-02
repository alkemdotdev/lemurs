//! Probe live-boss separation from a legal movie checkpoint. These are
//! observations after each frame, not a replacement for the finish grader.
#![forbid(unsafe_code)]
use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, legal_mask, load};
use sha2::{Digest, Sha256};
use std::{env, path::Path};

const USAGE: &str = "gate ROM MOVIE FIRST THROUGH HOLD [original | MASK] [--trace] [--scalar]";
type Ram = [u8; 2048];

fn world(r: &Ram, slot: usize) -> i32 {
    i32::from(u16::from_le_bytes([r[0xce + slot], r[0xdf + slot]]))
}

#[derive(Clone, Copy, Debug)]
struct Scene {
    floor: u8,
    lives: u8,
    mode: u8,
    health: u8,
    player_health: u8,
    retired: bool,
    present: bool,
    trick: u8,
    thomas: i32,
    boss: i32,
    double: Option<i32>,
}

impl Scene {
    fn read(r: &Ram) -> Self {
        Self {
            floor: r[0x5f],
            lives: r[0x5c],
            mode: r[0x51],
            health: r[0x4a5],
            player_health: r[0x4a6],
            // Slot 6 is freed at $B243. $B294 sets its high byte to $7F
            // while mode 2 and the previous life count are still visible.
            retired: r[0x388] != 0 || r[0xe5] == 0x7f,
            present: r[0x7e] == 1 && r[0x5f] <= 4 && r[0x8c] == r[0x5f] + 3,
            trick: r[0x7d],
            thomas: world(r, 6),
            boss: world(r, 5),
            double: (0..5).find(|&i| r[0x87 + i] == 8).map(|i| world(r, i)),
        }
    }
    fn living(self) -> bool {
        self.present && self.health <= 48
    }
    fn direction(self) -> u8 {
        if self.floor.is_multiple_of(2) {
            64
        } else {
            128
        }
    }
    fn gap(self, actor: i32) -> i32 {
        if self.direction() == 64 {
            self.thomas - actor
        } else {
            actor - self.thomas
        }
    }
    fn barrier(self) -> i32 {
        let gap = self.gap(self.boss);
        self.double.map_or(gap, |x| gap.max(self.gap(x)))
    }
}

#[derive(Default)]
struct Report {
    vanish: usize,
    double: usize,
    behind: usize,
    past_both: usize,
    ko: usize,
    stairs: usize,
    live_stairs: usize,
    loss: usize,
    lethal: usize,
    retired: usize,
    closest: Option<(i32, usize)>,
    live_frames: usize,
    last: usize,
}

impl Report {
    fn observe(&mut self, frame: usize, prev: Scene, now: Scene) -> bool {
        self.last = frame;
        if prev.health <= 48 && now.health >= 240 {
            self.ko = frame;
        }
        if now.lives < prev.lives {
            self.loss = frame;
        }
        if now.player_health > 48 && self.lethal == 0 {
            self.lethal = frame;
        }
        if now.retired && self.retired == 0 {
            self.retired = frame;
        }
        // Test the stair event even on a simultaneous lethal hit.
        if now.mode == 3 {
            self.stairs = frame;
            if prev.living() && now.living() {
                self.live_stairs = frame;
            }
        }
        if now.floor != prev.floor || now.mode != 2 || self.loss != 0 {
            return false;
        }
        if now.living() && now.player_health <= 48 && !now.retired {
            self.live_frames += 1;
            if now.trick == 3 && self.vanish == 0 {
                self.vanish = frame;
            }
            if now.double.is_some() && self.double == 0 {
                self.double = frame;
            }
            if now.gap(now.boss) < 0 && self.behind == 0 {
                self.behind = frame;
            }
            if now.barrier() < 0 && self.past_both == 0 {
                self.past_both = frame;
            }
            let candidate = (now.barrier(), frame);
            self.closest = Some(self.closest.map_or(candidate, |old| old.min(candidate)));
        }
        true
    }
}

fn choices(arg: Option<&str>) -> Result<Vec<Option<u8>>, String> {
    match arg {
        Some("original") => Ok(vec![None]),
        Some(s) => s
            .parse::<u8>()
            .ok()
            .filter(|&p| legal_mask(p))
            .map(|p| vec![Some(p)])
            .ok_or_else(|| "expected a legal decimal P1 mask".into()),
        None => Ok(std::iter::once(None)
            .chain((0..=255).filter(|&p| legal_mask(p)).map(Some))
            .collect()),
    }
}

fn run() -> Result<(), String> {
    let args: Vec<_> = env::args().skip(1).collect();
    let [rom, movie, first, through, hold, rest @ ..] = &args[..] else {
        return Err(USAGE.into());
    };
    let num = |s: &str| s.parse::<usize>().map_err(|_| USAGE.to_string());
    let (first, through, hold) = (num(first)?, num(through)?, num(hold)?);
    let mut trace = false;
    let mut scalar = false;
    let mut selector = None;
    for a in rest {
        match a.as_str() {
            "--trace" => trace = true,
            "--scalar" => scalar = true,
            s if selector.is_none() => selector = Some(s),
            _ => return Err(USAGE.into()),
        }
    }
    let options = choices(selector)?;
    let (image, pads) = load(Path::new(rom), Path::new(movie))?;
    if first == 0
        || through < first
        || through > pads.len()
        || hold == 0
        || hold > through - first + 1
    {
        return Err("window must be inside movie, with 1 <= HOLD <= THROUGH-FIRST+1".into());
    }
    let mut root = if scalar {
        Machine::load(&image)?
    } else {
        Machine::load_with_ports(&image, true, true)?
    };
    let output = if scalar { Output::Full } else { Output::State };
    for _ in 0..STARTUP_PICTURES {
        root.advance([0, 0], output)?;
    }
    let mut lives = None;
    for (i, &pad) in pads[..first - 1].iter().enumerate() {
        let r = root.advance([pad, 0], output)?.ram;
        if pad == 8 && (r[0x51], r[0x5f], r[0x5c]) != (1, 0, 3) {
            return Err(format!("frame {}: Start did not begin floor 1", i + 1));
        }
        if lives.is_some_and(|n| r[0x5c] < n) {
            return Err(format!("frame {}: lost a life before checkpoint", i + 1));
        }
        if lives.is_some() || pad == 8 {
            lives = Some(r[0x5c]);
        }
    }
    let before = Scene::read(root.ram());
    if !before.living()
        || before.retired
        || before.player_health > 48
        || before.mode != 2
        || root.ram()[0x50] != 1
        || lives.is_none()
        || root.ram()[0x53] != 0
        || root.ram()[0xbe] != 0
    {
        return Err("checkpoint must be in play with a live floor boss after Start".into());
    }
    eprintln!(
        "P1 SHA-256 {}, floor {}, change at frame {first}, hold {hold} frames then walk through frame {through}",
        hex::encode(Sha256::digest(&pads)),
        before.floor + 1
    );
    println!(
        "mask,vanish,double,behind,past_both,min_gap,min_frame,live_frames,ko,stairs,live_stairs,loss,last,ram_sha256,lethal,retired"
    );
    let single = options.len() == 1;
    for trial in options {
        // A single selection continues from power-on without cloning.
        let mut branch;
        let machine = if single {
            &mut root
        } else {
            branch = root.clone();
            &mut branch
        };
        let mut prev = before;
        let mut report = Report::default();
        let mut sha = Sha256::new();
        let label = trial.map_or_else(|| "original".to_owned(), |p| p.to_string());
        for frame in first..=through {
            let pad = match trial {
                None => pads[frame - 1],
                Some(mask) if frame - first < hold => mask,
                Some(_) => before.direction(),
            };
            let r = machine
                .advance([pad, 0], output)
                .map_err(|e| format!("mask {label}, frame {frame}: {e}"))?
                .ram;
            sha.update(r);
            let now = Scene::read(r);
            if trace {
                eprintln!(
                    "{label} {frame} Thomas={} boss={} double={:?} HP={} trick={} active={} state={} playerHP={} mode={} scroll={} wait={} scene={} range={}",
                    now.thomas,
                    now.boss,
                    now.double,
                    now.health,
                    now.trick,
                    r[0x7e],
                    r[0x85],
                    r[0x4a6],
                    now.mode,
                    u16::from_le_bytes([r[0x12], r[0x65]]),
                    r[0x3c],
                    r[0x38],
                    r[0x39d]
                );
            }
            if !report.observe(frame, prev, now) {
                break;
            }
            prev = now;
        }
        let (gap, at) = report
            .closest
            .map_or((String::new(), 0), |(x, f)| (x.to_string(), f));
        println!(
            "{label},{},{},{},{},{gap},{at},{},{},{},{},{},{},{},{},{}",
            report.vanish,
            report.double,
            report.behind,
            report.past_both,
            report.live_frames,
            report.ko,
            report.stairs,
            report.live_stairs,
            report.loss,
            report.last,
            hex::encode(sha.finalize()),
            report.lethal,
            report.retired
        );
    }
    Ok(())
}
fn main() -> Result<(), String> {
    run()
}

#[cfg(test)]
mod tests {
    use super::*;
    fn encounter(floor: u8, thomas: u8, boss: u8) -> Ram {
        let mut r = [0; 2048];
        r[0x5f] = floor - 1;
        r[0x51] = 2;
        r[0x7e] = 1;
        r[0x8c] = floor + 2;
        r[0x4a5] = 48;
        r[0xd3] = boss;
        r[0xd4] = thomas;
        r
    }

    #[test]
    fn trial_zero_preserves_recording_and_all_36_pads_are_legal() {
        let all = choices(None).unwrap();
        assert_eq!(all.len(), 37);
        assert_eq!(all[0], None);
        assert_eq!(all[1], Some(0));
        assert_eq!(all[36], Some(163));
        for p in 0..=255 {
            assert_eq!(choices(Some(&p.to_string())).is_ok(), legal_mask(p));
        }
        assert!(choices(Some("256")).is_err());
    }

    #[test]
    fn world_gap_is_signed_and_tracks_the_exit_direction_across_a_page() {
        let mut r = encounter(5, 4, 242);
        r[0xe5] = 1;
        let mr_x = Scene::read(&r);
        assert_eq!(mr_x.barrier(), 18);
        r[0x5f] = 3;
        assert_eq!(Scene::read(&r).barrier(), -18);
        assert!(!Scene::read(&r).living()); // wrong boss type
    }

    #[test]
    fn passing_slot_five_does_not_imply_passing_the_double() {
        let mut r = encounter(4, 100, 122);
        let old = Scene::read(&r);
        r[0xd3] = 78;
        r[0x87] = 8;
        r[0xce] = 122;
        let mut report = Report::default();
        let swap = Scene::read(&r);
        assert!(report.observe(1, old, swap));
        assert_eq!((report.behind, report.past_both), (1, 0));
        assert_eq!(report.closest, Some((22, 1)));
        r[0xce] = 100;
        let tie = Scene::read(&r);
        assert!(report.observe(2, swap, tie));
        assert_eq!(report.past_both, 0);
        r[0xce] = 99;
        assert!(report.observe(3, tie, Scene::read(&r)));
        assert_eq!(report.past_both, 3);
    }

    #[test]
    fn removing_thomas_must_not_count_as_passing_the_wizard() {
        let mut r = encounter(4, 127, 144);
        r[0xe5] = 6;
        r[0xe4] = 6;
        let player = Scene::read(&r);
        let mut report = Report::default();
        assert!(report.observe(1, player, player));
        r[0x4a6] = 255;
        let hit = Scene::read(&r);
        assert!(report.observe(2, player, hit));
        r[0xe5] = 0x7f;
        r[0x388] = 16;
        let removed = Scene::read(&r);
        assert!(removed.barrier() < 0);
        assert!(report.observe(3, hit, removed));
        assert_eq!(report.closest, Some((17, 1)));
        assert_eq!(
            (
                report.lethal,
                report.retired,
                report.behind,
                report.past_both
            ),
            (2, 3, 0, 0)
        );
        let mut simultaneous = Report::default();
        assert!(!simultaneous.observe(4, player, Scene { mode: 3, ..hit }));
        assert_eq!((simultaneous.lethal, simultaneous.live_stairs), (4, 4));
    }

    #[test]
    fn a_lingering_boss_sprite_after_knockout_is_not_a_live_entry() {
        let mut r = encounter(3, 80, 90);
        let old = Scene::read(&r);
        for (hp, expected) in [(0, 1), (48, 1), (255, 0)] {
            r[0x4a5] = hp;
            r[0x51] = 3;
            let mut report = Report::default();
            assert!(!report.observe(1, old, Scene::read(&r)));
            assert_eq!(report.stairs, 1);
            assert_eq!(report.live_stairs, expected);
            assert_eq!(report.ko, usize::from(hp == 255));
        }
    }
}
