//! Where sprite overflow and sprite zero raise their flags on whole lines.
//!
//! Both follow from memory alone while nobody touches a register. Neither
//! needs the pixels of a line, so a picture without output stays cheap.
use super::paint::{leading, spread};
use crate::ppu::Ppu;
use std::ops::Range;

/// The scroll position `lines` lines further down, at most one picture.
pub(super) fn down(v: u16, lines: u16) -> u16 {
    // Rows 240 to 255 lie in the attribute table. They wrap to the top of the
    // same nametable, and the picture itself wraps to the one below.
    let y = (v >> 12) | ((v >> 2) & 0xf8);
    let (height, below) = if y < 240 { (240, 0x800) } else { (256, 0) };
    let y = y + lines;
    let (y, below) = if y < height {
        (y, 0)
    } else {
        (y - height, below)
    };
    ((v & 0x0c1f) ^ below) | ((y & 7) << 12) | ((y & 0xf8) << 2)
}

impl Ppu {
    /// The scroll position at which a later line of this picture starts. The
    /// beam has fetched the sprites of the next line already.
    pub(super) fn scroll_at(&self, line: u16) -> u16 {
        let next = if self.scanline == 261 {
            0
        } else {
            self.scanline + 1
        };
        down((self.v & 0x7be0) | (self.t & 0x041f), line - next)
    }

    /// The first of `lines` whose evaluation raises the overflow flag, and the
    /// dot on which it does.
    pub(in crate::ppu) fn first_overflow(&self, lines: Range<u16>) -> Option<(u16, u16)> {
        if self.status & 0x20 != 0 {
            return None;
        }
        // Count how many sprites each line finds before looking closer.
        let mut marks = [0i8; 272];
        let height = self.sprite_height();
        for [y, ..] in self.oam.as_chunks::<4>().0 {
            let y = u16::from(*y);
            marks[usize::from(y.max(lines.start))] += 1;
            marks[usize::from((y + height).max(lines.start))] -= 1;
        }
        let mut found = 0;
        lines.into_iter().find_map(|line| {
            found += marks[usize::from(line)];
            if found < 8 {
                return None;
            }
            let dot = self.overflow_dot(line, self.sprites_in_range(line, 0, 64))?;
            Some((line, dot))
        })
    }

    /// The dot on which evaluation of `line` raises the overflow flag, if it
    /// finds these eight or more sprites. After eight the chip steps
    /// diagonally through sprite memory and compares the wrong bytes.
    fn overflow_dot(&self, line: u16, sprites: u64) -> Option<u16> {
        let eighth = (0..7).fold(sprites, |rest, _| rest & (rest - 1));
        let next = eighth.trailing_zeros() as usize + 1;
        let height = self.sprite_height();
        let step = (next..64).enumerate().position(|(step, sprite)| {
            let compared = self.oam[sprite * 4 + step % 4];
            line.wrapping_sub(u16::from(compared)) < height
        })?;
        // A pair of dots for each sprite, and three more for each copied one.
        Some((64 + 2 * (next + 3 * 8 + step + 1)) as u16)
    }

    /// The first of `lines` on which sprite zero meets the background, and the
    /// pixel where it does.
    pub(in crate::ppu) fn first_collision(&self, lines: Range<u16>) -> Option<(u16, u16)> {
        if self.status & 0x40 != 0 || self.mask & 0x18 != 0x18 {
            return None;
        }
        let top = u16::from(self.oam[0]) + 1;
        let shown = top.max(lines.start)..(top + self.sprite_height()).min(lines.end);
        shown
            .into_iter()
            .find_map(|line| Some((line, self.collision_on(line)?)))
    }

    /// The first pixel on which sprite zero meets the background of a later
    /// line that shows it.
    fn collision_on(&self, line: u16) -> Option<u16> {
        let sprite = self.oam.as_chunks::<4>().0[0];
        let x = usize::from(sprite[3]);
        let [lo, hi] = self.sprite_planes(sprite, line);
        // The last pixel never collides, nor does a hidden left column.
        let mut opaque = (lo | hi) & leading(255 - x);
        if x < 8 && self.mask & 6 != 6 {
            opaque &= !leading(8 - x);
        }
        if opaque == 0 {
            return None;
        }
        // The sprite covers parts of two neighboring tiles.
        let v = self.scroll_at(line);
        let from = x as u16 + u16::from(self.fine_x);
        let tile = |offset: u16| {
            let column = (v & 31) + from / 8 + offset;
            let at = ((v & !31) | (column & 31)) ^ ((column & 32) << 5);
            let name = u16::from(self.board.ppu_read(0x2000 | (at & 0xfff)));
            let address = (u16::from(self.ctrl & 16) << 8) | (name << 4) | (at >> 12);
            spread(self.board.ppu_read(address) | self.board.ppu_read(address | 8))
        };
        let shift = 8 * u32::from(from % 8);
        let behind = (tile(0) >> shift) | (tile(1) << (63 - shift) << 1);
        let first = (opaque & behind).trailing_zeros() / 8;
        (first < 8).then(|| (x as u32 + first) as u16)
    }
}

#[test]
fn whole_steps_match_single_lines() {
    for start in 0..0x8000 {
        let mut v = start;
        for lines in 0..=240 {
            assert_eq!(down(start, lines), v, "{lines} lines below {start:04x}");
            v = crate::ppu::inc_y(v);
        }
    }
}
