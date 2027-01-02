//! First-clear observer for NTSC 1P Game A. The RAM path predicts the visible
//! events. Only a replay with pictures can confirm them (Timing.lean, Replay.lean).
use sha2::{Digest, Sha256};

const READY: u8 = 1;
const PLAY: u8 = 2;
const STAIRS: u8 = 3;
const RESCUE: u8 = 6;
const RESCUE_SHA: &str = "7055360b6392cb91a081c729fc57162cf3f6548da8c53955331d50ce98fe86ad";

/// One-based movie rows. Elapsed time is finish minus start.
/// The rescue confirms the run but does not extend the clock.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Clear {
    pub start: usize,
    pub finish: usize,
    pub rescue: usize,
}

#[derive(Clone, Copy)]
struct Sample {
    mode: u8,
    floor: u8,
    lives: u8,
    boss: u8,
    x: u16,
}

impl Sample {
    fn read(ram: &[u8; 2048]) -> Self {
        Self {
            mode: ram[0x51],
            floor: ram[0x5f],
            lives: ram[0x5c],
            boss: ram[0x4a5],
            x: u16::from_le_bytes([ram[0xd4], ram[0xe5]]),
        }
    }
}

fn ink(pixels: &[u8], x: usize, y: usize, w: usize, h: usize) -> usize {
    let background = pixels[115 * 256 + 38];
    (y..y + h)
        .map(|row| {
            let start = row * 256 + x;
            pixels[start..start + w]
                .iter()
                .filter(|&&c| c != background)
                .count()
        })
        .sum()
}

fn card_rows(pixels: &[u8]) -> impl Iterator<Item = &[u8]> {
    pixels[76 * 256..104 * 256]
        .chunks(256)
        .map(|line| &line[38..218])
}

#[derive(Default)]
pub struct Judge {
    row: usize,
    video: bool,
    previous: Option<Sample>,
    blank_due: bool,
    floors_started: u8,
    bosses: u8,
    stairs: u8,
    final_stairs: Option<usize>,
    start: Option<usize>,
    finish: Option<usize>,
    rescue: Option<usize>,
    card: Vec<u8>,
    done: bool,
}

impl Judge {
    /// Feed consecutive rows of a validated input, excluding startup pictures.
    /// Choose full native palette indices for every row or None for a
    /// provisional RAM-only prediction. Discard this judge on any error.
    pub fn step(
        &mut self,
        row: usize,
        pad: u8,
        ram: &[u8; 2048],
        colors: Option<&[u8]>,
    ) -> Result<Option<Clear>, String> {
        if self.done {
            return Ok(None);
        }
        if row != self.row + 1 {
            return Err(format!("expected row {}, saw {row}", self.row + 1));
        }
        if row == 1 {
            self.video = colors.is_some();
        }
        if self.video != colors.is_some() || colors.is_some_and(|p| p.len() != 256 * 240) {
            return Err(format!(
                "row {row}: expected consistent output and full 256 × 240 pictures for video"
            ));
        }
        self.row = row;
        self.observe(pad, ram, colors)
            .map_err(|reason| format!("row {row}: {reason}"))
    }

    fn observe(
        &mut self,
        pad: u8,
        ram: &[u8; 2048],
        pixels: Option<&[u8]>,
    ) -> Result<Option<Clear>, String> {
        let now = Sample::read(ram);
        let Some(old) = self.previous else {
            if pad == 8 {
                if (now.mode, now.floor, now.lives) != (READY, 0, 3) {
                    return Err("Start did not enter Game A".into());
                }
                self.previous = Some(now);
            } else if pad != 0 || (self.row > 2 && now.mode != 0) {
                return Err("expected title before Start".into());
            }
            return Ok(None);
        };
        self.previous = Some(now);
        if now.lives < old.lives {
            return Err("lost a life".into());
        }
        if now.floor != old.floor
            && (now.floor != old.floor + 1
                || now.floor >= 5
                || self.stairs != now.floor
                || now.mode != READY)
        {
            return Err(format!("unexpected floor index {}", now.floor));
        }
        if self.blank_due {
            if now.mode != PLAY || pixels.is_some_and(|p| ink(p, 56, 120, 144, 16) != 0) {
                return Err("READY did not disappear".into());
            }
            self.start.get_or_insert(self.row);
            self.floors_started += 1;
            self.blank_due = false;
        }
        if old.mode == READY && now.mode == PLAY {
            if self.floors_started != now.floor
                || now.boss != 48
                || pixels.is_some_and(|p| ink(p, 56, 120, 144, 16) != 1600)
            {
                return Err("expected READY and full boss health".into());
            }
            self.blank_due = true;
        }
        if now.mode == PLAY && old.boss <= 48 && now.boss >= 240 {
            if self.floors_started != now.floor + 1 || self.bosses != now.floor {
                return Err("unexpected boss knockout".into());
            }
            self.bosses += 1;
        }
        if old.mode == PLAY && now.mode == STAIRS {
            if self.bosses != now.floor + 1 || self.stairs != now.floor || now.boss < 240 {
                return Err("stairs without a confirmed boss defeat".into());
            }
            if now.floor == 4 {
                if now.x != 80 || !matches!(old.x, 80 | 81) {
                    return Err(format!(
                        "expected final step from 80 or 81 to 80, saw {} to {}",
                        old.x, now.x
                    ));
                }
                self.final_stairs = Some(self.row);
            }
            self.stairs += 1;
        }
        if let Some(entry) = self.final_stairs {
            let age = self.row - entry;
            if age <= 4 {
                if (now.mode, now.floor, now.x) != (STAIRS, 4, 80) {
                    return Err("left final stairs".into());
                }
                // Two occupied pictures, then a blank exit and two stable blanks.
                if let Some(p) = pixels {
                    let count = ink(p, 88, 138, 127, 44);
                    if (count == 0) != (age >= 2) {
                        return Err(format!(
                            "expected exit to clear two frames after stairs, saw {count} foreground pixels at offset {age}"
                        ));
                    }
                }
                if age == 2 {
                    self.finish = Some(self.row);
                }
            }
        }
        if self.finish.is_some() && (self.rescue.is_some() || old.mode == RESCUE) {
            self.observe_rescue(ram, pixels)?;
        }
        if let (Some(start), Some(finish), Some(rescue)) = (self.start, self.finish, self.rescue)
            && self.row == rescue + 40
        {
            self.done = true;
            return Ok(Some(Clear {
                start,
                finish,
                rescue,
            }));
        }
        Ok(None)
    }

    fn observe_rescue(&mut self, ram: &[u8; 2048], pixels: Option<&[u8]>) -> Result<(), String> {
        if self.rescue.is_some() {
            if ram[0x51] != RESCUE
                || pixels.is_some_and(|p| !card_rows(p).flatten().eq(self.card.iter()))
            {
                return Err("unstable rescue text".into());
            }
        } else if ram[0x51] == RESCUE {
            if let Some(p) = pixels {
                let mut hash = Sha256::new();
                for line in card_rows(p) {
                    hash.update(line);
                }
                if hex::encode(hash.finalize()) == RESCUE_SHA {
                    self.card.extend(card_rows(p).flatten());
                    self.rescue = Some(self.row);
                }
            } else if ram[0x50] == 1 && ram[0x49] == 2 {
                // $8718 enables the scene and resets $49. The second
                // running tick coincides with the card on the tested runs.
                self.rescue = Some(self.row);
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample(mode: u8, floor: u8, boss: u8) -> [u8; 2048] {
        let mut ram = [0; 2048];
        ram[0x51] = mode;
        ram[0x5f] = floor;
        ram[0x5c] = 3;
        ram[0x4a5] = boss;
        ram[0xd4] = 80;
        ram
    }

    #[test]
    fn ready_must_vanish_on_the_next_picture() {
        let mut judge = Judge::default();
        let mut picture = vec![0; 256 * 240];
        judge
            .step(1, 8, &sample(READY, 0, 48), Some(&picture))
            .unwrap();
        for line in picture.chunks_mut(256).skip(120).take(16) {
            line[56..156].fill(1);
        }
        let play = sample(PLAY, 0, 48);
        judge.step(2, 0, &play, Some(&picture)).unwrap();
        picture.fill(0);
        picture[120 * 256 + 56] = 1;
        assert_eq!(
            judge.step(3, 0, &play, Some(&picture)).unwrap_err(),
            "row 3: READY did not disappear"
        );
    }

    fn approach(x: u16, bosses: u8) -> Judge {
        Judge {
            start: Some(1),
            floors_started: 5,
            stairs: 4,
            row: 20,
            video: true,
            previous: Some(Sample {
                x,
                ..Sample::read(&sample(PLAY, 4, 255))
            }),
            bosses,
            ..Judge::default()
        }
    }

    #[test]
    fn reaching_the_edge_requires_a_defeat_and_a_visible_exit() {
        let stairs = sample(STAIRS, 4, 255);
        let mut picture = vec![0; 256 * 240];
        assert!(
            approach(80, 5)
                .step(21, 0, &stairs, Some(&picture))
                .is_err()
        );
        picture[138 * 256 + 88] = 1;
        for (x, bosses) in [(80, 4), (82, 5)] {
            assert!(
                approach(x, bosses)
                    .step(21, 0, &stairs, Some(&picture))
                    .is_err()
            );
        }
        let mut judge = approach(81, 5);
        for row in 21..=22 {
            judge.step(row, 0, &stairs, Some(&picture)).unwrap();
        }
        picture.fill(0);
        judge.step(23, 0, &stairs, Some(&picture)).unwrap();
        assert_eq!(judge.finish, Some(23));
        picture[138 * 256 + 88] = 1;
        assert!(judge.step(24, 0, &stairs, Some(&picture)).is_err());
    }

    #[test]
    fn provisional_clear_waits_for_all_five_floors_and_the_rescue() {
        let mut judge = Judge::default();
        for floor in 0..5 {
            let row = 5 * usize::from(floor) + 1;
            for (offset, (mode, boss)) in [
                (READY, 48),
                (PLAY, 48),
                (PLAY, 48),
                (PLAY, 255),
                (STAIRS, 255),
            ]
            .into_iter()
            .enumerate()
            {
                let pad = if row + offset == 1 { 8 } else { 0 };
                assert_eq!(
                    judge
                        .step(row + offset, pad, &sample(mode, floor, boss), None)
                        .unwrap(),
                    None
                );
            }
        }
        for row in 26..=29 {
            assert_eq!(
                judge.step(row, 0, &sample(STAIRS, 4, 255), None).unwrap(),
                None
            );
        }
        let mut ram = sample(RESCUE, 4, 255);
        for row in 30..=76 {
            if row >= 34 {
                ram[0x50] = 1;
                ram[0x49] = (row - 34) as u8;
            }
            let got = judge.step(row, 0, &ram, None).unwrap();
            assert_eq!(
                got,
                (row == 76).then_some(Clear {
                    start: 3,
                    finish: 27,
                    rescue: 36
                })
            );
        }
        assert_eq!(judge.step(77, 0, &ram, None).unwrap(), None);
    }

    #[test]
    fn rescue_mode_alone_cannot_confirm_the_picture() {
        let mut judge = Judge::default();
        let mut card = sample(RESCUE, 4, 255);
        card[0x50] = 1;
        card[0x49] = 2;
        let mut picture = vec![0; 256 * 240];
        judge.observe_rescue(&card, Some(&picture)).unwrap();
        assert_eq!(judge.rescue, None);
        // Start from a synthetic accepted card to test the full 180 × 28 crop.
        judge.rescue = Some(1);
        judge.card = vec![0; 180 * 28];
        picture[103 * 256 + 218] = 1;
        judge.observe_rescue(&card, Some(&picture)).unwrap();
        picture[103 * 256 + 217] = 1;
        assert!(judge.observe_rescue(&card, Some(&picture)).is_err());
    }

    #[test]
    fn reject_missing_rows_and_missing_video() {
        let ready = sample(READY, 0, 48);
        assert!(Judge::default().step(2, 8, &ready, None).is_err());
        assert!(Judge::default().step(1, 8, &ready, Some(&[])).is_err());
        let mut judge = Judge::default();
        judge.step(1, 8, &ready, Some(&vec![0; 256 * 240])).unwrap();
        assert!(judge.step(2, 0, &ready, None).is_err());
    }
}
