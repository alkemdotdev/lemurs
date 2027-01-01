//! Whole visible scanlines on NROM. The bus flushes pending dots before
//! any CPU write through $2007, so CHR stays stable throughout a batch.
//! Reads of pattern memory have no mapper side effects. Stop before
//! CPU access and use the per-dot path for partial lines and pending events.
use crate::ppu::{MIX, Ppu, inc_x, inc_y};

// Expand a bit plane to eight lanes.
const fn expand_planes() -> [u64; 256] {
    let mut a = [0; 256];
    let mut n = 0;
    while n < 256 {
        let mut i = 0;
        while i < 8 {
            a[n] |= (((n as u64) >> (7 - i)) & 1) << (i * 8);
            i += 1;
        }
        n += 1;
    }
    a
}
const PLANES: [u64; 256] = expand_planes();

impl Ppu {
    #[inline(never)]
    pub(crate) fn catch_up<const VIDEO: bool>(&mut self, mut n: u32) {
        while n > 0 {
            if n >= 340
                && self.dot == 0
                && self.scanline > 0
                && self.scanline < 240
                && self.rendering()
                && self.sprites.counting
                && !self.hit_pending
                && self.addr_at <= self.cycles
                && self.mask_at <= self.cycles
                && self.refill_at <= self.cycles
            {
                self.stable_line::<VIDEO>();
                n -= 340;
            } else {
                self.tick::<VIDEO>();
                n -= 1;
            }
        }
    }

    // Copy only sprites in range. The ninth-sprite overflow bug and
    // misaligned addressing still run through the exact evaluation loop.
    #[inline(never)]
    fn select_row(&mut self) {
        if self.oam_addr != 0 || self.sprites.addr != 0 {
            for dot in 1..=256 {
                self.dot = dot;
                self.evaluate_sprites();
            }
            return;
        }
        let p = &mut self.sprites;
        p.secondary.fill(255);
        p.used = 0;
        p.done = false;
        p.zero_selected = false;
        p.overflow_reads = 0;
        p.full = false;
        let height = if self.ctrl & 0x20 == 0 { 8 } else { 16 };
        for (i, sprite) in self.oam.as_chunks::<4>().0.iter().enumerate() {
            let dest = usize::from(p.used);
            let y = sprite[0];
            if self.scanline.wrapping_sub(u16::from(y)) < height {
                p.secondary[dest..dest + 4].copy_from_slice(sprite);
                p.used += 4;
                p.zero_selected |= i == 0;
                if p.used == 32 {
                    // Retain the dot implementation for diagonal overflow reads.
                    self.oam_addr = ((i + 1) * 4) as u8;
                    p.done = i == 63;
                    p.full = true;
                    p.addr = 0;
                    let dot = 64 + 2 * (i + 1 + 3 * 8);
                    for j in dot + 1..=256 {
                        self.dot = j as u16;
                        self.evaluate_sprites();
                    }
                    return;
                }
            } else {
                p.secondary[dest] = y;
            }
        }
        p.done = true;
        p.addr = 0;
        p.full = false;
        self.oam_data = p.secondary[usize::from(p.used)];
        self.oam_addr = ((96 - 64 - 3 * (usize::from(p.used) / 4)) * 4) as u8;
        self.dot = 256;
    }

    // All 8 x counters, sprite planes and attribute lanes are fully replaced
    // in dots 257..320. A whole line can project current values directly.
    #[inline(never)]
    fn stable_line<const VIDEO: bool>(&mut self) {
        let row = self.scanline.wrapping_sub(self.video.first);
        let draw = VIDEO && row < self.video.height;
        let mut sprites = [0u8; 264];
        if self.mask & 16 != 0 {
            for k in (0..8).rev() {
                let shift = k * 8;
                let low = (self.sprites.lo >> shift) as u8;
                let high = (self.sprites.hi >> shift) as u8;
                if (low | high) == 0 {
                    continue;
                }
                let x = usize::from((self.sprites.x >> shift) as u8);
                let flags = (self.sprites.flags >> shift) as u8;
                let codes =
                    (PLANES[usize::from(low)] | (PLANES[usize::from(high)] << 1)).to_le_bytes();
                for (i, c) in codes.into_iter().enumerate() {
                    if c != 0 {
                        sprites[x + i] = flags | c;
                    }
                }
            }
            if self.mask & 4 == 0 {
                sprites[..8].fill(0);
            }
        }
        let mut hit = false;
        let mut v = self.v;
        let mut lo = self.bg_lo;
        let mut hi = self.bg_hi;
        let mut al = self.attr_lo;
        let mut ah = self.attr_hi;
        let shift = 8 - self.fine_x;
        let m = if self.mask & 1 == 0 { 63 } else { 48 };
        let base = usize::from(row) * 256;
        if draw {
            self.video.emphasis[base..base + 256].fill(self.mask >> 5);
        }
        for column in 0..32 {
            let encoded = if self.mask & 8 != 0 && (column != 0 || self.mask & 2 != 0) {
                let index = |plane: u16| usize::from((plane >> shift) as u8);
                PLANES[index(lo)]
                    | (PLANES[index(hi)] << 1)
                    | (PLANES[index(al)] << 2)
                    | (PLANES[index(ah)] << 3)
            } else {
                0
            };
            let x = column * 8;
            let empty = sprites[x..x + 8] == [0; 8];
            if empty && draw {
                let mut buf = [0u8; 8];
                for (i, bg) in encoded.to_le_bytes().into_iter().enumerate() {
                    let slot = if bg & 3 == 0 { 0 } else { bg };
                    buf[i] = self.palette[usize::from(slot)] & m;
                }
                self.video.pixels[base + x..base + x + 8].copy_from_slice(&buf);
            } else if !empty {
                for (i, bg) in encoded.to_le_bytes().into_iter().enumerate() {
                    let sp = sprites[x + i];
                    let mix = MIX[(usize::from(sp) << 4) | usize::from(bg)];
                    hit |= (mix & 128 != 0) && x + i != 255;
                    if draw {
                        self.video.pixels[base + x + i] = self.palette[usize::from(mix & 31)] & m;
                    }
                }
            }
            // The original shift registers consume one tile and fetch the next.
            let tile = self.ciram[self.nt_offset(v)];
            let attr = self.ciram
                [self.nt_offset(0x3c0 | (v & 0xc00) | ((v >> 4) & 0x38) | ((v >> 2) & 7))];
            let attr = (attr >> (((v >> 4) & 4) | (v & 2))) & 3;
            let ptr = usize::from(
                (u16::from(self.ctrl & 16) << 8) | (u16::from(tile) << 4) | ((v >> 12) & 7),
            );
            lo = (lo << 8) | u16::from(self.chr[ptr]);
            hi = (hi << 8) | u16::from(self.chr[ptr + 8]);
            al = (al << 8) | (u16::from(attr & 1) * 255);
            ah = (ah << 8) | (u16::from(attr >> 1) * 255);
            v = inc_x(v);
        }
        self.bg_lo = lo;
        self.bg_hi = hi;
        self.attr_lo = al;
        self.attr_hi = ah;
        self.v = inc_y(v);
        if hit {
            self.status |= 0x40;
        }
        self.hit_pending = false;
        self.select_row();
        self.sprites.counting = false;
        // Restore the next line's sprite lanes, pattern latches, scroll
        // and bus state with the same fetches as the scalar implementation.
        for dot in 257..=340 {
            self.dot = dot;
            self.render_tick::<VIDEO>(true);
        }
        self.cycles += 340;
    }
}
