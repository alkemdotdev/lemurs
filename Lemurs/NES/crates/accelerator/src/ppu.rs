//! Dot-for-dot renderer following PPU.lean and PPURender.lean.
//! Present the address pins before any data transfer or mirroring. Even
//! a discarded read can clock MMC3, including when output is disabled.
//! Lines carry their NTSC numbers in every region. See `beam`.
use crate::{board::Board, startup::Startup};
use catch_up::Shortcut;
pub use changes::Changes;

mod beam;
mod catch_up;
mod changes;
mod cpu;
mod horizon;
mod sprites;
#[cfg(test)]
mod tests;
mod um6578;

use beam::Beam;

include!(concat!(env!("OUT_DIR"), "/ppu_generated.rs"));

/// A row span has no backing storage until a caller requests pixels.
/// Both planes contain exactly `height * 256` bytes, with row zero at `first`.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
struct Video {
    first: u16,
    height: u16,
    pixels: Box<[u8]>,
    emphasis: Box<[u8]>,
    /// The emphasis that the mask register and every byte of the plane have had
    /// since the picture began. Nobody needs to store it again.
    tint: Option<u8>,
    /// What the border of the finished picture covers. See `draw_border`.
    covered: Vec<u8>,
    /// What the lines show, so that the next picture can leave them alone.
    shown: Shortcut<Option<Box<catch_up::Shown>>>,
    /// Which pixels are new, for readers that ask.
    log: Shortcut<changes::Log>,
}

impl Video {
    /// Copy the rows that both hold.
    fn take_rows(&mut self, other: &Self) {
        let end = (self.first + self.height).min(other.first + other.height);
        for row in self.first.max(other.first)..end {
            let bytes = |video: &Self| {
                let at = usize::from(row - video.first) * 256;
                at..at + 256
            };
            let (to, from) = (bytes(self), bytes(other));
            self.pixels[to.clone()].copy_from_slice(&other.pixels[from.clone()]);
            self.emphasis[to].copy_from_slice(&other.emphasis[from]);
        }
    }
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Ppu {
    pub(crate) scanline: u16,
    pub(crate) dot: u16,
    pub(crate) frame: u64,
    pub(crate) cycles: u64,
    pub(crate) status: u8,
    pub(crate) latch: u8,
    video: Video,
    /// The lines on which a reset drew before the caller chose rows, or nothing.
    head: Video,
    beam: &'static Beam,
    /// The line that holds the extra blank lines of this region, and its length.
    long_line: u16,
    long_line_dots: u16,
    /// What that adds to the places after line 240 and after line 260.
    extra_dots: [u32; 2],
    /// The dot of that line on which a refresh of sprite memory begins.
    refresh_from: u16,

    // Reset restarts the odd-dot phase without rewinding the frame count.
    odd: bool,
    ctrl: u8,
    mask: u8,
    warming: bool,
    /// The warm-up swallowed a write that asked for something. A zero asks for what
    /// the chip does anyway.
    pub(crate) lost_write: bool,
    suppress: bool,
    low_at: u64,
    bit5_at: u64,
    high_at: u64,
    v: u16,
    t: u16,
    fine_x: u8,
    second_write: bool,
    pending_addr: u16,
    addr_at: u64,
    pending_mask: u8,
    mask_at: u64,
    buffer: u8,
    refill_at: u64,
    /// The transfer at `refill_at` stores this byte instead of filling `buffer`.
    storing: Option<u8>,
    oam_addr: u8,
    oam_data: u8,
    oam: [u8; 256],
    sprites: sprites::Units,

    hit_pending: bool,
    fetch_addr: u16,
    tile: u8,
    tile_attr: u8,
    pattern: u8,
    bg_lo: u16,
    bg_hi: u16,
    attr_lo: u16,
    attr_hi: u16,
    palette: [u8; 32],
    painted: Shortcut<catch_up::Painted>,
    pub(crate) board: Board,
}

#[inline]
fn inc_x(v: u16) -> u16 {
    v ^ X_DELTA[usize::from(v & 31)]
}

#[inline]
fn inc_y(v: u16) -> u16 {
    let row = ((v >> 5) & 31) | ((v >> 7) & 0xe0);
    v ^ Y_DELTA[usize::from(row)]
}

#[inline]
fn palette_index(addr: u16) -> usize {
    usize::from(PALETTE_INDEX[usize::from(addr & 31)])
}

impl Ppu {
    #[cfg(test)]
    fn with_chr_ram(vertical: bool) -> Self {
        Self::from_board(Board::nrom_for_test(&[0; 8192], vertical, true))
    }

    #[cfg(test)]
    fn new(chr: &[u8], vertical: bool) -> Self {
        Self::from_board(Board::nrom_for_test(chr, vertical, false))
    }

    pub(crate) fn from_board(board: Board) -> Self {
        let beam = &BEAMS[board.region() as usize];
        let (long_line, long_line_dots) = beam.long_line();
        Self {
            beam,
            long_line,
            long_line_dots,
            extra_dots: beam.extra_dots(),
            refresh_from: beam.refresh_from(),
            scanline: 0,
            dot: 0,
            frame: 0,
            cycles: 0,
            status: 0,
            latch: 0,
            video: Video::default(),
            head: Video::default(),
            odd: false,
            ctrl: 0,
            mask: 0,
            warming: board.startup() == Startup::Nes001,
            lost_write: false,
            suppress: false,
            low_at: 0,
            bit5_at: 0,
            high_at: 0,
            v: 0,
            t: 0,
            fine_x: 0,
            second_write: false,
            pending_addr: 0,
            addr_at: 0,
            pending_mask: 0,
            mask_at: 0,
            buffer: 0,
            refill_at: 0,
            storing: None,
            oam_addr: 0,
            oam_data: 0,
            oam: [0; 256],
            sprites: sprites::Units::new(),
            hit_pending: false,
            fetch_addr: 0,
            tile: 0,
            tile_attr: 0,
            pattern: 0,
            bg_lo: 0,
            bg_hi: 0,
            attr_lo: 0,
            attr_hi: 0,
            palette: [0; 32],
            painted: Shortcut::default(),
            board,
        }
    }

    /// PPU.softReset preserves v, OAM, palette, bus charge and elapsed time. The
    /// cartridge has its own reset.
    pub(crate) fn soft_reset(&mut self) {
        // The beam crosses the same lines again, still in the same frame.
        self.video.shown.0 = None;
        self.scanline = 0;
        self.dot = 0;
        self.odd = false;
        self.warming = true;
        self.ctrl = 0;
        self.mask = 0;
        self.status &= 0x80;
        self.suppress = false;
        self.t = 0;
        self.fine_x = 0;
        self.second_write = false;
        self.buffer = 0;
        self.refill_at = 0;
        self.storing = None;
        self.addr_at = 0;
        self.mask_at = 0;
        self.sprites = sprites::Units::new();
        self.hit_pending = false;
        self.fetch_addr = 0;
        self.tile = 0;
        self.tile_attr = 0;
        self.pattern = 0;
        self.bg_lo = 0;
        self.bg_hi = 0;
        self.attr_lo = 0;
        self.attr_hi = 0;
        self.present_v();
    }

    /// Select output before advancing to the next picture. Every emitted
    /// pixel is overwritten, including those produced during forced blank.
    pub(crate) fn prepare_rows(&mut self, first: u16, end: u16) {
        assert!(first < end && end <= 240);
        self.lift_border();
        let height = end - first;
        if height != self.video.height {
            let size = usize::from(height) * 256;
            self.video.pixels = vec![0; size].into_boxed_slice();
            self.video.emphasis = vec![0; size].into_boxed_slice();
            self.video.tint = Some(0);
        }
        if (first, height) != (self.video.first, self.video.height) {
            // Each row now stands for another line.
            self.video.shown.0 = None;
        }
        self.video.first = first;
        self.video.height = height;
        self.video.log.0.picture = 0;
        let head = std::mem::take(&mut self.head);
        if self.scanline < 240 {
            // This picture has begun. Show the lines that it drew and none of the last one.
            self.video.pixels.fill(0);
            self.video.emphasis.fill(0);
            self.video.take_rows(&head);
            self.video.tint = None;
            self.video.shown.0 = None;
        }
        let tint = self.mask >> 5;
        if self.video.tint != Some(tint) {
            let differ = (self.video.emphasis.iter()).fold(0, |bits, byte| bits | (byte ^ tint));
            self.video.tint = (differ == 0).then_some(tint);
        }
    }

    /// Draw the first line of the next picture aside, before the caller chooses its
    /// rows. A reset takes fewer dots than a line.
    pub(crate) fn begin_head(&mut self) {
        let blank = || vec![0; 256].into_boxed_slice();
        let head = Video {
            first: 0,
            height: 1,
            pixels: blank(),
            emphasis: blank(),
            tint: None,
            ..Video::default()
        };
        self.head = std::mem::replace(&mut self.video, head);
    }

    /// Go back to the rows of the last picture and keep the line for the next one.
    pub(crate) fn end_head(&mut self) {
        std::mem::swap(&mut self.video, &mut self.head);
    }

    pub(crate) fn prepare_video(&mut self) {
        self.prepare_rows(0, 240);
    }

    /// The same, and compare the new picture with the one in the planes.
    pub(crate) fn prepare_changes(&mut self) {
        // A reset may have begun this picture already and replaced some of the last one.
        let last = if self.scanline < 240 {
            0
        } else {
            self.video.log.0.picture
        };
        self.prepare_video();
        self.video.log.0.begin(last);
    }

    /// The color of a pixel and the dot on which the beam drew it, if it did so in
    /// this picture. The caller keeps all rows.
    pub(crate) fn drawn(&self, x: u8, y: u8) -> Option<(u8, u64)> {
        let beam = 341 * u32::from(self.scanline) + u32::from(self.dot);
        let age = beam.checked_sub(341 * u32::from(y) + u32::from(x) + 1)?;
        let color = self.video.pixels[usize::from(y) * 256 + usize::from(x)];
        Some((color, self.cycles - u64::from(age)))
    }

    /// Buffers persist across state-only pictures. Only expose them to
    /// callers after a complete picture with video enabled.
    pub(crate) fn planes(&self) -> Option<(&[u8], &[u8])> {
        (self.video.height != 0).then_some((&self.video.pixels, &self.video.emphasis))
    }

    /// The one emphasis of the whole plane, if nothing changed it on the way.
    /// A border has none.
    pub(crate) fn tint(&self) -> Option<u8> {
        (self.video.tint).filter(|&tint| tint == 0 || !self.beam.has_border)
    }

    pub(crate) fn changes(&self) -> Changes<'_> {
        self.video.changes()
    }

    #[inline]
    pub(crate) fn nmi(&self) -> bool {
        self.ctrl & self.status & 0x80 != 0
    }

    #[inline]
    pub(crate) fn rendering(&self) -> bool {
        self.mask & 0x18 != 0
    }

    #[inline]
    fn render_line(&self) -> bool {
        self.scanline < 240 || self.scanline == 261
    }

    #[inline]
    fn background_fetch(&self) -> bool {
        matches!(self.dot, 1..=256 | 321..=336)
    }

    #[inline]
    fn read(&self, addr: u16) -> u8 {
        self.board.ppu_read(addr)
    }

    /// Complete a read, which a mapper chip can follow.
    #[inline]
    fn fetch(&mut self, addr: u16) -> u8 {
        self.board.ppu_fetch(addr)
    }

    // The renderer owns the PPU bus during active scanlines, even when
    // the CPU updates v. Outside rendering, v drives the pins directly.
    #[inline]
    fn present_v(&mut self) {
        if !self.rendering() || !self.render_line() {
            self.board.observe(self.v & 0x3fff, self.cycles);
        }
    }

    #[inline]
    fn present_fetch(&mut self, addr: u16) {
        self.fetch_addr = addr;
        self.board.observe(addr, self.cycles);
    }

    fn open_bus(&self) -> u8 {
        let retained = |last: u64, mask| {
            if self.cycles - last < DECAY_DOTS {
                self.latch & mask
            } else {
                0
            }
        };
        retained(self.low_at, 0x1f) | retained(self.bit5_at, 0x20) | retained(self.high_at, 0xc0)
    }

    fn drive(&mut self, value: u8) -> u8 {
        self.latch = value;
        self.low_at = self.cycles;
        self.bit5_at = self.cycles;
        self.high_at = self.cycles;
        value
    }

    fn increment(&mut self) {
        if self.rendering() && self.render_line() {
            self.v = inc_y(inc_x(self.v));
        } else {
            self.v = (self.v + if self.ctrl & 4 == 0 { 1 } else { 32 }) & 0x7fff;
            self.present_v();
        }
    }

    fn read_data(&mut self) -> u8 {
        if self.rendering() && self.render_line() {
            self.refill_at = self.cycles + 5;
            self.storing = None;
            return self.drive(self.buffer);
        }
        let addr = self.v & 0x3fff;
        let value = if addr >= 0x3f00 {
            let mask = if self.mask & 1 == 0 { 0x3f } else { 0x30 };
            let v = (self.open_bus() & 0xc0) | (self.palette[palette_index(addr)] & mask);
            self.buffer = self.read(addr - 0x1000);
            self.latch = v;
            self.low_at = self.cycles;
            self.bit5_at = self.cycles;
            v
        } else {
            let v = self.drive(self.buffer);
            self.buffer = self.fetch(addr);
            v
        };
        self.increment();
        value
    }

    /// Store a byte where `v` points. Only blanking puts `v` on the bus.
    fn store(&mut self, value: u8) {
        match self.v & 0x3fff {
            a @ 0x3f00..=0x3fff => self.palette[palette_index(a)] = value & 63,
            a => self.board.ppu_write(a, value),
        }
        self.increment();
    }

    /// Bits that always read as one in $2002, or zero.
    #[inline]
    pub(crate) fn signature(&self) -> u8 {
        self.board.video.wiring().signature
    }

    pub(crate) fn cpu_read(&mut self, addr: u16) -> u8 {
        match addr & 7 {
            2 => {
                self.suppress |= self.scanline == 241 && self.dot == 0;
                let signature = self.signature();
                let low = if signature == 0 {
                    self.open_bus() & 31
                } else {
                    self.low_at = self.cycles;
                    signature
                };
                self.latch = (self.status & 0xe0) | low;
                self.bit5_at = self.cycles;
                self.high_at = self.cycles;
                self.status &= 0x60;
                self.second_write = false;
                self.latch
            }
            4 => {
                let v = if self.rendering() && self.render_line() {
                    self.oam_data
                } else {
                    self.oam[usize::from(self.oam_addr)]
                };
                self.drive(v)
            }
            7 => self.read_data(),
            _ => self.open_bus(),
        }
    }

    pub(crate) fn cpu_write(&mut self, addr: u16, value: u8) {
        self.drive(value);
        let b = u16::from(value);
        match addr & 7 {
            0 | 1 | 5 | 6 if self.warming => self.lost_write |= value != 0,
            0 => {
                self.ctrl = value;
                self.t = (self.t & 0x73ff) | ((b & 3) << 10);
            }
            1 => {
                // Keep red, green and blue in the same order in every region.
                let emphasis = self.beam.emphasis[usize::from(value >> 5)];
                self.pending_mask = value & 0x1f | emphasis << 5;
                self.mask_at = self.cycles + 2;
            }
            3 => self.oam_addr = value,
            4 if self.uses_sprites() => {
                self.oam_addr = self.oam_addr.wrapping_add(4) & 0xfc;
            }
            4 => {
                self.oam[usize::from(self.oam_addr)] = if self.oam_addr & 3 == 2 {
                    value & 0xe3
                } else {
                    value
                };
                self.oam_addr = self.oam_addr.wrapping_add(1);
            }
            5 => {
                if self.second_write {
                    self.t = (self.t & 0x0c1f) | ((b >> 3) << 5) | ((b & 7) << 12);
                } else {
                    self.t = (self.t & 0x7fe0) | (b >> 3);
                    self.fine_x = value & 7;
                }
                self.second_write = !self.second_write;
            }
            6 => {
                if self.second_write {
                    self.t = (self.t & 0x7f00) | b;
                    self.pending_addr = self.t;
                    self.addr_at = self.cycles + 2;
                } else {
                    self.t = (self.t & 255) | ((b & 63) << 8);
                }
                self.second_write = !self.second_write;
            }
            7 if self.rendering() && self.render_line() => {
                // The transfer takes as long as a read.
                self.refill_at = self.cycles + 5;
                self.storing = Some(value);
                if self.scanline < 240 {
                    self.board.note_late_write();
                }
            }
            7 => self.store(value),
            _ => {}
        }
    }

    #[inline]
    fn background_addr(&self, phase: u16) -> u16 {
        let v = self.v;
        match phase {
            1 => 0x2000 | (v & 0xfff),
            3 => 0x23c0 | (v & 0xc00) | ((v >> 4) & 0x38) | ((v >> 2) & 7),
            _ => {
                (u16::from(self.ctrl & 16) << 8)
                    | (u16::from(self.tile) << 4)
                    | (if phase == 7 { 8 } else { 0 })
                    | ((v >> 12) & 7)
            }
        }
    }

    #[inline]
    fn background_tick(&mut self, clock: bool) {
        if clock {
            self.bg_lo <<= 1;
            self.bg_hi = (self.bg_hi << 1) | 1;
            self.attr_lo <<= 1;
            self.attr_hi <<= 1;
        }
        let phase = self.dot & 7;
        if phase & 1 != 0 {
            if self.rendering() {
                self.present_fetch(self.background_addr(phase));
            }
        } else if clock {
            let data = self.fetch(self.fetch_addr);
            match phase {
                2 => self.tile = data,
                4 => {
                    let quadrant = ((self.v >> 4) & 4) | (self.v & 2);
                    self.tile_attr = (data >> quadrant) & 3;
                }
                6 => self.pattern = data,
                _ => {
                    self.v = inc_x(self.v);
                    if self.dot == 256 {
                        self.v = inc_y(self.v);
                    }
                    self.bg_lo = (self.bg_lo & 0xff00) | u16::from(self.pattern);
                    self.bg_hi = (self.bg_hi & 0xff00) | u16::from(data);
                    self.attr_lo = (self.attr_lo & 0xff00) | (u16::from(self.tile_attr & 1) * 255);
                    self.attr_hi = (self.attr_hi & 0xff00) | (u16::from(self.tile_attr >> 1) * 255);
                }
            }
        }
    }

    #[inline]
    fn output(&mut self, index: usize) {
        let row = self.scanline.wrapping_sub(self.video.first);
        if row < self.video.height {
            let i = usize::from(row) * 256 + usize::from(self.dot) - 1;
            self.video.pixels[i] =
                self.palette[index] & if self.mask & 1 == 0 { 0x3f } else { 0x30 };
            self.video.emphasis[i] = self.mask >> 5;
        }
    }

    #[inline]
    fn visible_pixel<const VIDEO: bool>(&mut self) {
        let left = self.dot <= 8;
        let bg = if self.mask & 8 != 0 && (!left || self.mask & 2 != 0) {
            let bit = 0x8000 >> self.fine_x;
            u8::from(self.bg_lo & bit != 0)
                | (u8::from(self.bg_hi & bit != 0) << 1)
                | (u8::from(self.attr_lo & bit != 0) << 2)
                | (u8::from(self.attr_hi & bit != 0) << 3)
        } else {
            0
        };
        let early = self.dot == 1 && self.follows_short_picture();
        let enabled = self.mask & 16 != 0 && (!left || self.mask & 4 != 0);
        let sp = self.sprites.pixel_and_shift(early, enabled);
        let mixed = MIX[(usize::from(sp) << 4) | usize::from(bg)];
        self.hit_pending = mixed & 0x80 != 0 && self.dot != 256;
        if VIDEO {
            self.output(usize::from(mixed & 31));
        }
    }

    #[inline]
    fn render_tick<const VIDEO: bool>(&mut self, bg_clock: bool) {
        if self.hit_pending {
            self.status |= 0x40;
            self.hit_pending = false;
        }
        if !self.rendering() {
            if bg_clock && self.background_fetch() {
                self.background_tick(true);
            }
            self.sprites.step_secondary();
            if self.scanline < 240 && (1..=256).contains(&self.dot) {
                self.sprites.blank();
                if VIDEO {
                    let i = if self.v & 0x3f00 == 0x3f00 {
                        palette_index(self.v)
                    } else {
                        0
                    };
                    self.output(i);
                }
            }
        } else {
            match self.dot {
                0 => {
                    self.sprite_idle();
                    if self.follows_short_picture() {
                        // On a short frame, the final dummy nametable read
                        // replaces the idle pattern address.
                        self.fetch(self.fetch_addr);
                    } else if self.scanline != 261 {
                        // Do not latch the idle address.
                        self.board.observe(self.background_addr(5), self.cycles);
                    }
                }
                1..=256 => {
                    if self.scanline < 240 {
                        self.visible_pixel::<VIDEO>();
                    }
                    self.evaluate_sprites();
                    self.background_tick(bg_clock);
                }
                257..=320 => {
                    if self.scanline == 261 && (280..=304).contains(&self.dot) {
                        self.v = (self.v & 0x041f) | (self.t & 0x7be0);
                    }
                    self.fetch_sprite(bg_clock);
                }
                _ => {
                    self.sprite_idle();
                    if self.dot <= 336 {
                        self.background_tick(bg_clock);
                    } else if self.dot & 1 != 0 {
                        self.present_fetch(self.background_addr(1));
                    } else {
                        // Nobody uses this byte, but an MMC5 finds the end of
                        // the line by it.
                        self.tile = self.fetch(self.fetch_addr);
                    }
                }
            }
        }
    }

    #[cold]
    fn apply_mask(&mut self) {
        if self.rendering() && self.pending_mask & 0x18 == 0 && self.render_line() && self.dot <= 64
        {
            // The step of an even dot in the clearing phase still completes.
            self.sprites.addr = ((self.dot >> 1) & 31) as u8;
        }
        if (self.mask ^ self.pending_mask) >> 5 != 0 {
            self.video.tint = None;
        }
        self.mask = self.pending_mask;
        self.present_v();
    }

    /// Copy `t` to `v`. `copyAddress` in PPU.lean tells what happens if the renderer
    /// steps `v` on the same dot.
    fn copy_address(&mut self) {
        let stepped = self.v;
        self.v = self.pending_addr;
        if self.rendering()
            && self.render_line()
            && self.background_fetch()
            && self.dot.is_multiple_of(8)
        {
            let kept = if self.dot == 256 {
                stepped
            } else {
                stepped | 0x7be0
            };
            self.v &= kept;
            self.t &= kept;
        }
    }

    #[cold]
    fn apply_address(&mut self) {
        self.copy_address();
        if self.rendering() && self.render_line() && self.dot & 1 != 0 && self.fetch_addr >= 0x2000
        {
            let high = if self.dot & 7 == 3 && self.background_fetch() {
                0x2300 | (self.v & 0xc00)
            } else {
                0x2000 | (self.v & 0xf00)
            };
            self.fetch_addr = high | (self.fetch_addr & 255);
        } else {
            self.present_v();
        }
    }

    /// $2007 steps both halves of `v` at once while the chip draws. A step that the
    /// renderer takes on the same dot counts only once.
    fn step_both(&mut self, bg_clock: bool) {
        if !(bg_clock && self.background_fetch() && self.dot & 7 == 0) {
            self.v = inc_x(self.v);
        }
        if !(bg_clock && self.dot == 256) {
            self.v = inc_y(self.v);
        }
    }

    /// Finish a write that began while the chip drew. The byte lands in the fetch that is
    /// under way and never reaches the palette. `finishStore` in PPU.lean gives the sources.
    fn finish_store<const VIDEO: bool>(&mut self, value: u8, bg_clock: bool) {
        if self.render_line() && self.rendering() {
            self.board.ppu_write(self.fetch_addr, value);
            self.render_tick::<VIDEO>(bg_clock);
            self.step_both(bg_clock);
        } else {
            self.store(value);
            if self.render_line() {
                self.render_tick::<VIDEO>(bg_clock);
            }
        }
    }

    #[cold]
    fn refill<const VIDEO: bool>(&mut self, bg_clock: bool) {
        if let Some(value) = self.storing.take() {
            return self.finish_store::<VIDEO>(value, bg_clock);
        }
        if !self.render_line() || !self.rendering() {
            let a = self.v & 0x3fff;
            self.buffer = self.fetch(if a >= 0x3f00 { a - 0x1000 } else { a });
            self.increment();
            if self.render_line() {
                self.render_tick::<VIDEO>(bg_clock);
            }
            return;
        }
        // A coincident data dot and refill sample one bus transfer, so both see
        // the mapping from before the renderer's fetch.
        let old = self.fetch_addr;
        let shared = (self.dot & 1 == 0 && self.dot != 0).then(|| self.read(old));
        self.render_tick::<VIDEO>(bg_clock);
        if self.dot & 1 != 0 {
            self.fetch_addr = (self.fetch_addr & 0x3f00) | u16::from(self.read(old));
        }
        self.buffer = match shared {
            Some(byte) => byte,
            None => self.fetch(self.fetch_addr),
        };
        self.step_both(bg_clock);
    }

    /// Events occur at the new position, before a same-dot CPU access.
    /// VIDEO controls only output stores. Sprite-zero collisions, counters,
    /// fetches and all register side effects remain active in either mode.
    #[inline(always)]
    pub(crate) fn tick<const VIDEO: bool>(&mut self) {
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
        let bg_clock = self.rendering();
        if self.cycles == self.mask_at {
            self.apply_mask();
        }
        if self.cycles == self.refill_at {
            self.refill::<VIDEO>(bg_clock);
        } else if self.render_line() {
            self.render_tick::<VIDEO>(bg_clock);
        } else if self.scanline == 240 && self.dot == 0 {
            self.present_v();
        }
        if self.cycles == self.addr_at {
            self.apply_address();
        }
    }
}

// The next picture replaces `video` and `head`. The region decides the beam.
crate::state::state!(Ppu {
    scanline, dot, frame, cycles, status, latch, odd, ctrl, mask, warming, lost_write, suppress,
    low_at, bit5_at, high_at, v, t, fine_x, second_write, pending_addr, addr_at, pending_mask,
    mask_at, buffer, refill_at, storing, oam_addr, oam_data, oam, sprites, hit_pending,
    fetch_addr, tile, tile_attr, pattern, bg_lo, bg_hi, attr_lo, attr_hi, palette, board;
    video, head, beam, long_line, long_line_dots, extra_dots, refresh_from, painted,
});

impl Ppu {
    /// Forget what belongs to the time before a state was loaded.
    pub(crate) fn restored(&mut self) {
        self.painted = Shortcut::default();
        self.video.shown.0 = None;
        self.video.tint = None;
        self.head = Video::default();
        self.board.restored();
    }
}
