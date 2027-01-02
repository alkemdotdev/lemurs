//! Name what differs between two pictures of the same moment, so that similar
//! failures land in one group.
use serde::{Deserialize, Serialize};
use std::fmt;

const WIDTH: usize = 256;
const HEIGHT: usize = 240;
/// At least this share of the drawn pixels must fit an explanation.
const FIT: f32 = 0.98;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Kind {
    /// The CPU jammed or the engine gave up.
    Stopped,
    /// Lemurs shows a single color.
    Blank,
    /// The reference shows the same picture, but more than a second away.
    Clock,
    /// Every color turns into one other color.
    Recolored,
    /// The same picture, moved.
    Moved,
    /// At most 256 pixels differ.
    Small,
    /// More pixels differ, all in at most 32 lines.
    Lines,
    /// More than 32 lines and less than half of the picture.
    Part,
    /// At least half of the picture.
    Whole,
}

impl fmt::Display for Kind {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::Stopped => "stops",
            Self::Blank => "blank",
            Self::Clock => "other speed",
            Self::Recolored => "other colors",
            Self::Moved => "moved",
            Self::Small => "up to 256 pixels",
            Self::Lines => "up to 32 lines",
            Self::Part => "part of the picture",
            Self::Whole => "whole picture",
        })
    }
}

impl Kind {
    /// Compare two different pictures.
    pub fn of(ours: &[u8], theirs: &[u8]) -> Self {
        let differing = ours.iter().zip(theirs).filter(|(a, b)| a != b).count();
        if differing <= 256 {
            return Self::Small;
        }
        if recolored(ours, theirs) {
            return Self::Recolored;
        }
        if moved(ours, theirs) {
            return Self::Moved;
        }
        let rows = ours.chunks(WIDTH).zip(theirs.chunks(WIDTH));
        match rows.filter(|(a, b)| a != b).count() {
            0..=32 => Self::Lines,
            _ if differing * 2 < ours.len() => Self::Part,
            _ => Self::Whole,
        }
    }
}

/// Whether one table of colors turns the first picture into the second. Two
/// flat pictures would always pass, so the first one needs three colors.
fn recolored(ours: &[u8], theirs: &[u8]) -> bool {
    let mut pairs = vec![[0u32; 64]; 64];
    for (&a, &b) in ours.iter().zip(theirs) {
        pairs[usize::from(a & 63)][usize::from(b & 63)] += 1;
    }
    let used = pairs.iter().filter(|row| row.iter().any(|&n| n != 0));
    if used.count() < 3 {
        return false;
    }
    let explained: u32 = pairs.iter().map(|row| row.iter().max().unwrap()).sum();
    explained as f32 >= FIT * ours.len() as f32 && {
        // Two colors that merge lose a shape. That is no recoloring.
        let mut targets: Vec<_> = (pairs.iter().filter(|row| row.iter().any(|&n| n != 0)))
            .map(|row| (0..64).max_by_key(|&color| row[color]).unwrap())
            .collect();
        let all = targets.len();
        targets.sort_unstable();
        targets.dedup();
        targets.len() == all
    }
}

/// Whether a shift along one axis explains the difference. Ignore the edge
/// that the shift uncovers.
fn moved(ours: &[u8], theirs: &[u8]) -> bool {
    let background = most_common(ours);
    let fits = |dx: isize, dy: isize| {
        let (mut drawn, mut same) = (0u32, 0u32);
        for y in 0..HEIGHT {
            let Some(from) = y.checked_add_signed(dy).filter(|&from| from < HEIGHT) else {
                continue;
            };
            for x in 0..WIDTH {
                let Some(source) = x.checked_add_signed(dx).filter(|&x| x < WIDTH) else {
                    continue;
                };
                let (a, b) = (ours[y * WIDTH + x], theirs[from * WIDTH + source]);
                if a != background || b != background {
                    drawn += 1;
                    same += u32::from(a == b);
                }
            }
        }
        drawn > 1024 && same as f32 >= FIT * drawn as f32
    };
    (1..=32).any(|n| fits(n, 0) || fits(-n, 0) || fits(0, n) || fits(0, -n))
}

fn most_common(picture: &[u8]) -> u8 {
    let mut counts = [0u32; 64];
    for &color in picture {
        counts[usize::from(color & 63)] += 1;
    }
    (0..64).max_by_key(|&color| counts[color]).unwrap() as u8
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Some blocks in four colors on a dark screen.
    fn scene() -> Vec<u8> {
        let block = |x: usize, y: usize| match (x / 16 * 7 + y / 16 * 3) % 11 {
            0 => 0x21,
            1 => 0x16,
            2 => 0x30,
            _ => 0x0f,
        };
        (0..WIDTH * HEIGHT)
            .map(|i| block(i % WIDTH, i / WIDTH))
            .collect()
    }

    #[test]
    fn each_kind_has_an_example() {
        let scene = scene();
        let mut spot = scene.clone();
        spot[..200].fill(0x2a);
        assert_eq!(Kind::of(&scene, &spot), Kind::Small);

        let tint = scene.iter().map(|&c| if c == 0x0f { 0x0f } else { c ^ 1 });
        let tint: Vec<_> = tint.collect();
        assert_eq!(Kind::of(&scene, &tint), Kind::Recolored);

        let right: Vec<_> = (0..WIDTH * HEIGHT)
            .map(|i| if i % WIDTH < 5 { 0x0f } else { scene[i - 5] })
            .collect();
        assert_eq!(Kind::of(&scene, &right), Kind::Moved);

        let noise = |lines: std::ops::Range<usize>| {
            let mut other = scene.clone();
            let noisy = lines.start * WIDTH..lines.end * WIDTH;
            for (i, pixel) in other[noisy].iter_mut().enumerate() {
                *pixel = (i * 31 % 61) as u8;
            }
            other
        };
        assert_eq!(Kind::of(&scene, &noise(100..120)), Kind::Lines);
        assert_eq!(Kind::of(&scene, &noise(100..200)), Kind::Part);
        assert_eq!(Kind::of(&scene, &noise(0..240)), Kind::Whole);
    }

    #[test]
    fn merged_colors_are_not_a_new_palette() {
        let scene = scene();
        let merged = scene.iter().map(|&c| if c == 0x16 { 0x21 } else { c });
        let merged: Vec<_> = merged.collect();
        assert_eq!(Kind::of(&scene, &merged), Kind::Part);
    }
}
