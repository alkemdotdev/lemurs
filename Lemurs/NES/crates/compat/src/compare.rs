//! Find each sampled picture of one recording in another one. Emulators
//! start and lag by a few frames, so look around the same script frame.
use crate::{
    calibration::{Calibration, canonical, shared_classes},
    recording::{Recording, digest, plain},
};
use serde::{Deserialize, Serialize};

/// Search for an identical picture this many frames either way.
pub const SEARCH: u32 = 60;
/// Measure similar pictures this many frames either way. Workers keep them.
pub const WINDOW: u32 = 8;

/// Pixels per line.
const WIDTH: usize = 256;

/// The best counterpart of one picture. A positive offset means that the
/// other emulator showed it later.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Best {
    pub offset: i32,
    /// Every pixel has the same color.
    pub exact: bool,
    /// Pixels with another color, out of 61,440.
    pub differing: u32,
    /// Share of the pixels outside the common background that agree, 0 to 1.
    pub pixels: f32,
    /// Share of the color counts outside that background that agree, 0 to 1.
    /// It ignores positions, so a moved sprite or a scrolled map still scores.
    pub colors: f32,
    /// The emphasis bits agree too.
    pub emphasis: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Moment {
    /// Script frame.
    pub at: u32,
    /// The first recording shows one color here.
    pub plain: bool,
    /// None when either recording ended before this moment.
    pub best: Option<Best>,
}

/// 0, 1, -1, 2, -2 and so on, so that the nearest match wins.
fn offsets(reach: u32) -> impl Iterator<Item = i32> {
    let reach = reach as i32;
    std::iter::once(0).chain((1..=reach).flat_map(|n| [n, -n]))
}

/// Compare each sampled picture of `a` with the pictures of `b`.
pub fn moments(
    (a, a_colors): (&Recording, &Calibration),
    (b, b_colors): (&Recording, &Calibration),
    at: &[u32],
) -> Vec<Moment> {
    let identity: [u8; 64] = std::array::from_fn(|color| color as u8);
    let classes = shared_classes(&a_colors.classes(), &b_colors.classes());
    let raw = classes == identity;
    let view = |picture: &[u8]| {
        if raw {
            picture.to_vec()
        } else {
            canonical(picture, &classes)
        }
    };
    let compare = |&at: &u32| {
        let frame = i64::from(at);
        // A run that ended early must not match on the moments it reached.
        let Some(ours) = a.picture(frame) else {
            return Moment {
                at,
                plain: false,
                best: None,
            };
        };
        let ours = view(ours);
        let plain = plain(&ours);
        let emphasis =
            |offset: i32| a.emphasis_digest(frame) == b.emphasis_digest(frame + i64::from(offset));
        let exact = |offset: i32| Best {
            offset,
            exact: true,
            differing: 0,
            pixels: 1.0,
            colors: 1.0,
            emphasis: emphasis(offset),
        };
        // Every step has a digest, but only for the colors it reported.
        let key = digest(&[&ours]);
        let same = |offset: &i32| b.color_digest(frame + i64::from(*offset)) == Some(key);
        if raw && let Some(offset) = offsets(SEARCH).find(same) {
            let best = Some(exact(offset));
            return Moment { at, plain, best };
        }
        let mut best: Option<Best> = None;
        for offset in offsets(WINDOW) {
            let Some(theirs) = b.picture(frame + i64::from(offset)) else {
                continue;
            };
            let theirs = view(theirs);
            if ours == theirs {
                best = Some(exact(offset));
                break;
            }
            let (pixels, colors) = agreement(&ours, &theirs);
            if best.is_none_or(|best| pixels > best.pixels) {
                let pairs = ours.iter().zip(&theirs);
                best = Some(Best {
                    offset,
                    exact: false,
                    differing: pairs.filter(|(a, b)| a != b).count() as u32,
                    pixels,
                    colors,
                    emphasis: emphasis(offset),
                });
            }
        }
        Moment { at, plain, best }
    };
    at.iter().map(compare).collect()
}

/// How much two pictures share outside the background of the first one.
/// Counting the background would score two unrelated title screens near 1.
pub fn agreement(a: &[u8], b: &[u8]) -> (f32, f32) {
    let (count_a, count_b) = (histogram(a), histogram(b));
    let background = (0..64)
        .max_by_key(|&color| (count_a[color], 64 - color))
        .expect("64 colors");
    let background_color = background as u8;
    let (mut same, mut drawn) = (0u32, 0u32);
    for (&x, &y) in a.iter().zip(b) {
        let visible = x != background_color || y != background_color;
        drawn += u32::from(visible);
        same += u32::from(visible && x == y);
    }
    let (mut shared, mut total) = (0, 0);
    for color in (0..64).filter(|&color| color != background) {
        shared += count_a[color].min(count_b[color]);
        total += count_a[color].max(count_b[color]);
    }
    let share = |part: u32, whole: u32| {
        if whole == 0 {
            1.0
        } else {
            part as f32 / whole as f32
        }
    };
    (share(same, drawn), share(shared, total))
}

/// Where two pictures differ, for a private look at one image.
pub fn describe(ours: &[u8], theirs: &[u8]) -> Option<String> {
    let pairs = ours.iter().zip(theirs).enumerate();
    let differing: Vec<_> = (pairs.filter(|(_, (a, b))| a != b))
        .map(|(i, _)| (i % WIDTH, i / WIDTH))
        .collect();
    let &(x, y) = differing.first()?;
    let columns = differing.iter().map(|&(x, _)| x);
    let (left, right) = (columns.clone().min()?, columns.max()?);
    let bottom = differing.last()?.1;
    let at = y * WIDTH + x;
    let count = match differing.len() {
        1 => "1 pixel differs".to_owned(),
        n => format!("{n} pixels differ"),
    };
    Some(format!(
        "{count} in columns {left} to {right}, lines {y} to {bottom}. \
         First at x = {x}, y = {y}: color ${:02x} on Lemurs, ${:02x} there",
        ours[at], theirs[at]
    ))
}

fn histogram(picture: &[u8]) -> [u32; 64] {
    let mut counts = [0; 64];
    for &color in picture {
        counts[usize::from(color & 63)] += 1;
    }
    counts
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::recording::Meta;
    use lemurs_nes_accelerator::AREA;
    use std::collections::HashMap;

    /// A recording with one square at a position that depends on the frame.
    fn recording(lead: u32, frames: u32, position: impl Fn(u32) -> usize) -> Recording {
        let mut pictures = HashMap::new();
        let mut meta = Meta {
            lead,
            ..Meta::default()
        };
        for step in 0..lead + frames {
            let mut picture = vec![0x0f; AREA];
            let start = position(step.saturating_sub(lead));
            picture[start..start + 100].fill(0x21);
            let key = digest(&[&picture]);
            meta.colors.push(key);
            meta.emphasis.push(0);
            pictures.insert(key, picture);
        }
        Recording { meta, pictures }
    }

    fn compare(a: &Recording, b: &Recording, at: &[u32]) -> Vec<Moment> {
        let raw = Calibration::default();
        moments((a, &raw), (b, &raw), at)
    }

    #[test]
    fn a_late_start_is_found_with_its_offset() {
        let a = recording(3, 100, |frame| frame as usize * 10);
        let b = recording(5, 100, |frame| frame.saturating_sub(7) as usize * 10);
        let found = compare(&a, &b, &[20, 60]);
        let best = found.iter().map(|m| m.best.unwrap());
        assert!(best.clone().all(|b| b.exact && b.offset == 7 && b.emphasis));
        assert_eq!(best.count(), 2);
    }

    #[test]
    fn a_different_picture_gets_a_score_and_a_missing_one_gets_none() {
        let a = recording(0, 100, |_| 1000);
        let b = recording(0, 30, |_| 1050);
        let found = compare(&a, &b, &[20, 90]);
        let best = found[0].best.unwrap();
        assert!(!best.exact);
        assert_eq!(best.differing, 100);
        // 50 of the 150 drawn pixels overlap. The color counts agree.
        assert!((best.pixels - 1.0 / 3.0).abs() < 1e-6);
        assert_eq!(best.colors, 1.0);
        assert_eq!(found[1].best, None);
        // The short recording as the first one. Its missing moment stays.
        let found = compare(&b, &b, &[20, 90]);
        assert!(found[0].best.unwrap().exact);
        assert_eq!(found[1].best, None);
    }

    #[test]
    fn an_empty_background_earns_no_credit() {
        let mut a = vec![0x0f; AREA];
        let mut b = a.clone();
        a[..100].fill(0x30);
        b[200..300].fill(0x16);
        assert_eq!(agreement(&a, &b), (0.0, 0.0));
        assert_eq!(agreement(&b, &b), (1.0, 1.0));
    }

    #[test]
    fn a_difference_names_its_box_and_first_pixel() {
        let ours = vec![0x0f; AREA];
        let mut theirs = ours.clone();
        assert_eq!(describe(&ours, &theirs), None);
        theirs[3 * WIDTH + 200] = 0x21;
        theirs[9 * WIDTH + 7] = 0x21;
        let text = describe(&ours, &theirs).unwrap();
        assert!(text.contains("2 pixels differ in columns 7 to 200, lines 3 to 9"));
        assert!(text.contains("x = 200, y = 3: color $0f on Lemurs, $21 there"));
    }

    #[test]
    fn a_palette_with_twins_still_matches() {
        let a = recording(0, 30, |_| 0);
        let mut b = a.clone();
        for picture in b.pictures.values_mut() {
            (picture.iter_mut().filter(|color| **color == 0x0f)).for_each(|color| *color = 0x0d);
        }
        let mut twins = Calibration {
            pixels: (0..512).collect(),
            ..Calibration::default()
        };
        twins.pixels[0x0f] = 0x0d;
        let raw = Calibration::default();
        let found = moments((&a, &raw), (&b, &twins), &[10]);
        assert!(found[0].best.unwrap().exact);
    }
}
