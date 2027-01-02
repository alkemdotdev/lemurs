//! The picture processor of a UM6578 in the enhanced mode. Mirrors `Um6578.lean`.
//! Sprites, flags and the beam are those of the ordinary chip.
use super::{Ppu, Video, inc_x};
use crate::{board::Board, um6578::Chip};

/// The dot on which a line counts for the timer.
const LINE_DOT: u16 = 257;

/// The word in the name table for a scroll position.
fn name_address(select: u8, v: u16) -> u16 {
    let table = if select & 1 != 0 {
        0x2000
    } else {
        (v & 0xc00) << 1
    };
    table | (v & 0x3ff) << 1
}

/// Coarse Y wraps at row 31 with a name table toggle.
fn inc_y(v: u16) -> u16 {
    if v & 0x7000 != 0x7000 {
        v + 0x1000
    } else if v & 0x3e0 == 0x3e0 {
        v & 0x0c1f ^ 0x800
    } else {
        (v & 0x0fff) + 32
    }
}

/// Color numbers of eight pixels, the first in the top byte. Opaque pixels also set
/// bit 7.
fn pixels(board: &Board, select: u8, v: u16) -> u64 {
    let name = name_address(select, v);
    let word = [name, name + 1].map(|a| board.video_bus_read(a));
    let word = u16::from_le_bytes(word);
    let deep = select & 0x80 != 0;
    let first = word << 4 & if deep { 0xffe0 } else { 0xfff0 } | v >> 12 & 7;
    let planes: [u8; 4] = std::array::from_fn(|i| {
        if i < 2 || deep {
            board.video_bus_read(first + 8 * i as u16)
        } else {
            0
        }
    });
    let colors = if deep {
        word >> 14 << 4
    } else {
        word >> 12 << 2
    } as u8;
    u64::from_be_bytes(std::array::from_fn(|x| {
        let color = planes
            .iter()
            .rev()
            .fold(0, |sum, plane| sum << 1 | plane >> (7 - x) & 1);
        if color == 0 { 0 } else { 0x80 | colors | color }
    }))
}

impl Ppu {
    /// The reset pin reaches the whole chip. The beam goes on from its place.
    pub(crate) fn reset_um6578(&mut self, chip: &mut Chip) {
        if chip.unlocked {
            self.palette.copy_from_slice(&chip.palette[..32]);
        }
        let place = (self.scanline, self.dot, self.odd);
        self.soft_reset();
        (self.scanline, self.dot, self.odd) = place;
        self.warming = false;
        let palette = chip.palette;
        *chip = Chip::new();
        chip.palette = palette;
    }

    /// The program has unlocked the chip. Both modes share the first 32 colors.
    pub(crate) fn unlock_um6578(&mut self, chip: &mut Chip) {
        chip.unlocked = true;
        chip.palette[..32].copy_from_slice(&self.palette);
    }

    /// A long transfer ends somewhere in the next picture. Keep the rows that the beam has
    /// drawn there until the caller chooses the rows of that picture.
    pub(crate) fn keep_early_rows<const VIDEO: bool>(&mut self) {
        let first = self.video.first;
        let end = (first + self.video.height).min(self.scanline + 1);
        self.head = Video::default();
        if VIDEO && self.scanline < 240 && first < end {
            let bytes = usize::from(end - first) * 256;
            self.head = Video {
                first,
                height: end - first,
                pixels: self.video.pixels[..bytes].into(),
                emphasis: self.video.emphasis[..bytes].into(),
                tint: None,
            };
        }
    }

    /// Like `begin_head`, but behind the rows that `keep_early_rows` has kept.
    pub(crate) fn begin_um6578_head(&mut self) {
        let early = std::mem::take(&mut self.head);
        let line = if self.scanline < 240 {
            self.scanline
        } else {
            0
        };
        let first = if early.height == 0 { line } else { early.first };
        let height = (line + 2).min(240) - first;
        let blank = || vec![0; usize::from(height) * 256].into_boxed_slice();
        let mut head = Video {
            first,
            height,
            pixels: blank(),
            emphasis: blank(),
            tint: None,
        };
        head.take_rows(&early);
        self.head = std::mem::replace(&mut self.video, head);
    }

    /// Whether a transfer can write to the video RAM.
    pub(crate) fn video_bus_is_free(&self) -> bool {
        (241..261).contains(&self.scanline) || !self.rendering()
    }

    fn um6578_background(&mut self, chip: &mut Chip, clock: bool) {
        if !clock {
            return;
        }
        chip.shown = chip.shown << 8 | chip.next >> 56;
        chip.next <<= 8;
        if self.dot & 7 == 0 {
            chip.next = pixels(&self.board, chip.select, self.v);
            self.v = inc_x(self.v);
            if self.dot == 256 {
                self.v = inc_y(self.v);
            }
        }
    }

    fn um6578_output(&mut self, color: u8) {
        let row = self.scanline.wrapping_sub(self.video.first);
        if row < self.video.height {
            let i = usize::from(row) * 256 + usize::from(self.dot) - 1;
            self.video.pixels[i] = color & if self.mask & 1 == 0 { 0x3f } else { 0x30 };
            self.video.emphasis[i] = self.mask >> 5;
        }
    }

    fn um6578_pixel<const VIDEO: bool>(&mut self, chip: &Chip) {
        let left = self.dot <= 8;
        let bg = if self.mask & 8 != 0 && (!left || self.mask & 2 != 0) {
            (chip.shown >> (56 - 8 * self.fine_x)) as u8
        } else {
            0
        };
        let early = self.dot == 1 && self.follows_short_picture();
        let enabled = self.mask & 16 != 0 && (!left || self.mask & 4 != 0);
        let sp = self.sprites.pixel_and_shift(early, enabled);
        // The flags say that the sprite is number zero, and that it lies behind.
        self.hit_pending = sp & 0x40 != 0 && bg != 0 && self.dot != 256;
        let index = if sp != 0 && (bg == 0 || sp & 0x20 == 0) {
            sp & 31
        } else {
            bg & 63
        };
        if VIDEO {
            self.um6578_output(chip.palette[usize::from(index)]);
        }
    }

    fn um6578_sprite(&mut self, chip: &Chip, clock: bool) {
        self.fetch_sprite(clock);
        if (self.dot - 1) & 5 == 4 {
            self.fetch_addr = u16::from(chip.select & 0x0c) << 10 | self.fetch_addr & 0xfff;
        }
    }

    fn um6578_line<const VIDEO: bool>(&mut self, chip: &mut Chip, clock: bool) {
        if self.hit_pending {
            self.status |= 0x40;
            self.hit_pending = false;
        }
        let fetches = self.background_fetch();
        if !self.rendering() {
            if fetches {
                self.um6578_background(chip, clock);
            }
            self.sprites.step_secondary();
            if self.scanline < 240 && (1..=256).contains(&self.dot) {
                self.sprites.blank();
                if VIDEO {
                    self.um6578_output(chip.palette[0]);
                }
            }
            return;
        }
        match self.dot {
            1..=256 => {
                if self.scanline < 240 {
                    self.um6578_pixel::<VIDEO>(chip);
                }
                self.evaluate_sprites();
                self.um6578_background(chip, clock);
            }
            257..=320 => {
                if self.scanline == 261 && (280..=304).contains(&self.dot) {
                    self.v = self.v & 0x041f | self.t & 0x7be0;
                }
                self.um6578_sprite(chip, clock);
            }
            _ => {
                self.sprite_idle();
                if fetches {
                    self.um6578_background(chip, clock);
                }
            }
        }
    }

    /// One dot, in the order of `Ppu::tick`.
    pub(crate) fn tick_um6578<const VIDEO: bool>(&mut self, chip: &mut Chip) {
        self.cycles += 1;
        self.dot += 1;
        if self.dot >= 341
            || (self.dot == 340 && self.scanline == 261 && self.ends_short() && self.rendering())
        {
            self.end_line();
        } else if self.dot == 1 {
            if self.scanline == 241 {
                if !self.suppress {
                    self.status |= 0x80;
                }
                self.suppress = false;
            } else if self.scanline == 261 {
                self.status = 0;
                self.warming = false;
            }
        }
        let clock = self.rendering();
        if self.cycles == self.mask_at {
            self.apply_mask();
        }
        if self.render_line() {
            self.um6578_line::<VIDEO>(chip, clock);
        }
        // The extra blank lines of a region extend one line.
        if self.dot % 341 == LINE_DOT {
            chip.tick(true);
        }
        if self.cycles == self.addr_at {
            self.v = self.pending_addr;
        }
    }

    fn advance_um6578(&mut self) {
        self.v = if self.rendering() && self.render_line() {
            inc_y(inc_x(self.v))
        } else {
            self.v.wrapping_add(if self.ctrl & 4 == 0 { 1 } else { 32 })
        };
    }

    /// $2000 to $2007.
    pub(crate) fn read_um6578(&mut self, a: u16) -> u8 {
        if a != 0x2007 {
            return self.cpu_read(a);
        }
        let value = self.drive(self.buffer);
        self.buffer = self.board.video_bus_read(self.v);
        self.advance_um6578();
        value
    }

    pub(crate) fn write_um6578(&mut self, a: u16, value: u8) {
        match a {
            0x2006 => {
                self.drive(value);
                let mut t = self.t.to_le_bytes();
                t[usize::from(!self.second_write)] = value;
                self.t = u16::from_le_bytes(t);
                if self.second_write {
                    self.pending_addr = self.t;
                    self.addr_at = self.cycles + 2;
                }
                self.second_write = !self.second_write;
            }
            0x2007 => {
                self.drive(value);
                self.board.video_bus_write(self.v, value);
                self.advance_um6578();
            }
            _ => self.cpu_write(a, value),
        }
    }
}
