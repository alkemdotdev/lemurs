//! Lines that still show the right pixels.
//!
//! The planes keep the last picture, and most lines of the next one look just
//! like it. A line stays the same if its setup, its scroll position, the names
//! and attributes behind it and its sprites are what they were one picture ago.
//! The beam crosses a line once per picture, so nobody has drawn over it since.
use super::SpritesByLine;
use std::ops::Range;

/// One bit for every eight pixels of a line, leftmost lowest.
pub(in crate::ppu) type Columns = u32;
pub(in crate::ppu) const ALL: Columns = Columns::MAX;

/// All that decides the background of lines that cross the same row of tiles.
#[derive(Clone, PartialEq)]
pub(super) struct Scene {
    /// The dot on which the setup appeared.
    pub(super) setup: u64,
    /// The scroll position of the first line.
    pub(super) v: u16,
    pub(super) fine_x: u8,
    /// Names and attributes in this nametable and in its horizontal neighbor.
    pub(super) tiles: [([u8; 32], [u8; 8]); 2],
}

/// Some lines that were drawn together, and the picture that had them last.
#[derive(Clone)]
struct Band {
    frame: u64,
    count: usize,
    scene: Scene,
}

/// What whole lines have drawn into the planes.
pub(in crate::ppu) struct Shown {
    /// Each under its first line.
    bands: Box<[Option<Band>]>,
    oam: [u8; 256],
    height: usize,
    /// The sprites that reach each line, one bit each.
    pub(super) sprites: SpritesByLine,
    /// The columns of each line that do not show the right pixels.
    pub(super) stale: [Columns; 273],
}

impl Shown {
    pub(super) fn new() -> Box<Self> {
        Box::new(Self {
            bands: vec![None; 240].into(),
            // Sprites without height reach no line.
            oam: [0; 256],
            height: 0,
            sprites: [0; 273],
            stale: [0; 273],
        })
    }

    /// Move the sprites. Mark the columns that they leave and enter.
    pub(super) fn follow_sprites(&mut self, oam: &[u8; 256], height: usize) {
        if (&self.oam, self.height) == (oam, height) {
            return;
        }
        let old = self.oam.as_chunks::<4>().0.iter();
        for (i, (old, new)) in old.zip(oam.as_chunks::<4>().0).enumerate() {
            if old == new && self.height == height {
                continue;
            }
            for (&[y, _, _, x], height) in [(old, self.height), (new, height)] {
                let top = usize::from(y) + 1;
                for sprites in &mut self.sprites[top..top + height] {
                    *sprites ^= 1 << i;
                }
                for stale in &mut self.stale[top..top + height] {
                    // Eight pixels can reach into a second column.
                    *stale |= 0b11 << (x / 8);
                }
            }
        }
        (self.oam, self.height) = (*oam, height);
    }

    /// Show a scene on these lines from now on. Return the columns that need
    /// drawing for that and trust the caller to draw them.
    #[inline(always)]
    pub(super) fn turn_to(&mut self, scene: Scene, frame: u64, lines: Range<usize>) -> Columns {
        let band = &mut self.bands[lines.start];
        let count = lines.len();
        let still = band.as_ref().is_some_and(|band| {
            band.frame + 1 == frame && band.count >= count && band.scene == scene
        });
        *band = Some(Band {
            frame,
            count,
            scene,
        });
        let marks = self.stale[lines].iter_mut().map(std::mem::take);
        let marked = marks.fold(0, |any, columns| any | columns);
        if still { marked } else { ALL }
    }
}

#[cfg(test)]
mod tests;
