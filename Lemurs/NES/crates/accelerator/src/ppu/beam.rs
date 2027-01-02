//! Where the beam stands, and how the regions move it.
//!
//! A PAL or Dendy picture has 50 more blank lines than an NTSC one. Nothing but a
//! refresh of sprite memory happens in them, so they extend one blank line here.
//! Its dots count on past 340. A Dendy extends line 240, which delays vertical
//! blank. PAL extends line 260, which makes it longer. Every other line keeps
//! its NTSC number, 241 for the vertical blank flag and 261 for the last line, so
//! the rest of the renderer needs no other constants.
use super::Ppu;
use std::ops::Range;

/// What one region's beam does differently, from Lean. Lines count as on the chip.
#[cfg_attr(test, derive(Debug))]
#[derive(PartialEq, Eq)]
pub(super) struct Beam {
    pub(super) vblank_line: u16,
    pub(super) pre_render_line: u16,
    /// The lines on which a 2C07 reads through sprite memory.
    pub(super) refreshed_lines: Range<u16>,
    /// Odd rendered pictures are one dot shorter.
    pub(super) skips_dot: bool,
    pub(super) has_border: bool,
    /// Rendering that starts at a stray address overwrites a row of sprites.
    pub(super) corrupts_sprites: bool,
    /// Red, green and blue from bit 0 up, for bits 5 to 7 of $2001.
    pub(super) emphasis: [u8; 8],
}

const LINE: u16 = 341;
const VBLANK: u16 = 241;
const PRE_RENDER: u16 = 261;
/// No line has that many dots.
const NEVER: u16 = u16::MAX;

impl Beam {
    /// The dot of the extended line on which the refresh begins, or `NEVER`.
    pub(super) fn refresh_from(&self) -> u16 {
        let lines = &self.refreshed_lines;
        if lines.is_empty() {
            NEVER
        } else {
            (lines.start - self.long_line().0) * LINE
        }
    }

    /// The extended line and its length in dots.
    pub(super) fn long_line(&self) -> (u16, u16) {
        let before_flag = self.vblank_line - VBLANK;
        let before_end = self.pre_render_line - PRE_RENDER;
        if before_flag != 0 {
            (VBLANK - 1, (1 + before_flag) * LINE)
        } else {
            (PRE_RENDER - 1, (1 + before_end) * LINE)
        }
    }

    /// Extra dots before lines 241 to 260, and before the later ones.
    pub(super) fn extra_dots(&self) -> [u32; 2] {
        let extra = |lines: u16| u32::from(lines * LINE);
        [
            extra(self.vblank_line - VBLANK),
            extra(self.pre_render_line - PRE_RENDER),
        ]
    }

    /// The pre-render line compares stale sprites with its real number.
    #[inline]
    pub(super) fn fetched_line(&self, line: u16) -> u16 {
        if line == PRE_RENDER {
            self.pre_render_line
        } else {
            line
        }
    }
}

impl Ppu {
    /// The line and the dot as the chip counts them.
    pub(crate) fn beam(&self) -> (u16, u16) {
        let extra = self.long_line_dots / LINE - 1;
        let line = self.scanline
            + if self.scanline > self.long_line {
                extra
            } else {
                0
            };
        (line + self.dot / LINE, self.dot % LINE)
    }

    /// Dots from the top of the picture to some place in it.
    #[inline(always)]
    pub(super) fn place_of(&self, line: u32, dot: u32) -> u32 {
        // The callers mostly name a fixed line, which leaves one of the three cases.
        let extra = if line <= 240 {
            0
        } else if line <= 260 {
            self.extra_dots[0]
        } else {
            self.extra_dots[1]
        };
        line * u32::from(LINE) + dot + extra
    }

    /// Dots in an even picture.
    #[inline(always)]
    pub(super) fn picture_dots(&self) -> u32 {
        self.place_of(262, 0)
    }

    #[inline(always)]
    pub(super) fn place(&self) -> u32 {
        self.place_of(self.scanline.into(), self.dot.into())
    }

    /// Move the beam to a place that `place_of` measured.
    #[inline(always)]
    pub(super) fn stand_at(&mut self, place: u32) {
        let line = u32::from(LINE);
        if self.long_line_dots != LINE {
            return self.stand_near_long_line(place);
        }
        self.scanline = (place / line) as u16;
        self.dot = (place % line) as u16;
    }

    #[cold]
    fn stand_near_long_line(&mut self, place: u32) {
        let line = u32::from(LINE);
        let long = u32::from(self.long_line) * line;
        let end = long + u32::from(self.long_line_dots);
        let (scanline, dot) = if place < long {
            (place / line, place % line)
        } else if place < end {
            (self.long_line.into(), place - long)
        } else {
            let after = place - end;
            (u32::from(self.long_line) + 1 + after / line, after % line)
        };
        (self.scanline, self.dot) = (scanline as u16, dot as u16);
    }

    /// The last dot of the current line, apart from the missing one.
    pub(super) fn last_dot(&self) -> u16 {
        let dots = if self.scanline == self.long_line {
            self.long_line_dots
        } else {
            LINE
        };
        dots - 1
    }

    /// The beam has passed dot 340, or dot 339 of a short picture.
    #[inline]
    pub(super) fn end_line(&mut self) {
        if self.scanline == self.long_line && self.dot < self.long_line_dots {
            return self.extend_line();
        }
        self.dot = 0;
        self.scanline += 1;
        if self.scanline == PRE_RENDER + 1 {
            self.scanline = 0;
            self.frame += 1;
            self.odd = !self.odd;
        }
    }

    #[cold]
    fn extend_line(&mut self) {
        let bytes = self.refreshed_bytes();
        self.dot -= 1;
        let before = self.refreshed_bytes();
        self.dot += 1;
        self.oam_addr = self.oam_addr.wrapping_add((bytes - before) as u8);
    }

    /// Neither the chips of the other regions nor the RGB chips skip a dot.
    #[inline]
    fn skips_dot(&self) -> bool {
        self.beam.skips_dot && self.board.video.wiring().skips_dot
    }

    /// An odd picture loses its last dot if rendering is on by then.
    #[inline]
    pub(super) fn ends_short(&self) -> bool {
        self.odd && self.skips_dot()
    }

    /// The top line comes after an odd picture.
    #[inline]
    pub(super) fn follows_short_picture(&self) -> bool {
        self.scanline == 0 && !self.odd && self.skips_dot()
    }

    /// Bytes that the refresh has read since it began in this picture. It reads
    /// one in two dots and moves the sprite address each time.
    fn refreshed_bytes(&self) -> u16 {
        if !self.is_refreshing() {
            return 0;
        }
        let dots = self.dot - self.refresh_from;
        dots / LINE * (LINE / 2) + dots % LINE / 2
    }

    /// Cross blank lines and refresh sprite memory on the way.
    #[inline(always)]
    pub(super) fn cross_blank(&mut self, there: u32) {
        if self.refresh_from == NEVER {
            self.stand_at(there);
        } else {
            self.cross_refresh(there);
        }
    }

    #[cold]
    fn cross_refresh(&mut self, there: u32) {
        let before = self.refreshed_bytes();
        self.stand_at(there);
        let bytes = self.refreshed_bytes() - before;
        self.oam_addr = self.oam_addr.wrapping_add(bytes as u8);
    }

    /// Dots that the refresh still leaves to the CPU.
    #[inline(always)]
    pub(super) fn dots_to_refresh(&self) -> u32 {
        if self.refresh_from == NEVER {
            return u32::MAX;
        }
        self.dots_to(self.long_line.into(), self.refresh_from.into()) - 1
    }

    #[inline(always)]
    fn is_refreshing(&self) -> bool {
        self.dot >= self.refresh_from && self.scanline == self.long_line
    }

    /// The chip itself moves through sprite memory and ignores the CPU's writes.
    #[inline]
    pub(super) fn uses_sprites(&self) -> bool {
        if self.scanline < 240 || self.scanline == PRE_RENDER {
            return self.rendering();
        }
        self.is_refreshing()
    }

    /// The PAL encoders black out the border. Do so once the picture is complete.
    /// A light gun still sees the colors behind it, and the next picture leaves
    /// pixels alone that stay the same. So keep what the border covers.
    pub(crate) fn draw_border(&mut self) {
        if !self.beam.has_border {
            return;
        }
        const BLACK: u8 = 0x0e;
        let video = &mut self.video;
        for (plane, value) in [(&mut video.pixels, BLACK), (&mut video.emphasis, 0)] {
            for side in border(plane, video.first) {
                video.covered.extend_from_slice(side);
                side.fill(value);
            }
        }
    }

    /// Show what the border covers.
    pub(super) fn lift_border(&mut self) {
        let video = &mut self.video;
        let mut covered = &std::mem::take(&mut video.covered)[..];
        if covered.is_empty() {
            return;
        }
        for plane in [&mut video.pixels, &mut video.emphasis] {
            for side in border(plane, video.first) {
                side.copy_from_slice(covered.split_off(..side.len()).unwrap());
            }
        }
    }
}

/// The left and right half of the top line, and two pixels at either side of the
/// others.
fn border(plane: &mut [u8], first: u16) -> impl Iterator<Item = &mut [u8]> {
    let rows = plane.as_chunks_mut::<256>().0.iter_mut();
    rows.zip(first..).flat_map(|(row, line)| {
        let width = if line == 0 { 128 } else { 2 };
        let (left, right) = row.split_at_mut(128);
        [&mut left[..width], &mut right[128 - width..]]
    })
}
