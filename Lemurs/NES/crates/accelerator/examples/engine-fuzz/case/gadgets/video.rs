//! Picture registers, sprite memory and video memory.
use super::super::{
    Region,
    asm::Arg::*,
    board::Mapper,
    tables::{NAMES, NOISE, PALETTE, SPRITES, TILES},
};
use super::Writer;

impl Writer<'_> {
    /// Mostly the cartridge's own setting, so pictures keep some content.
    pub fn mask(&mut self) -> u8 {
        match self.rng.below(8) {
            0..=2 => self.env.mask,
            3 => 0x1e,
            4 => self
                .rng
                .pick(&[0, 0x08, 0x10, 0x18, 0x0a, 0x14, 0x1a, 0x1c]),
            5 => 0,
            _ => self.rng.byte() | self.rng.pick(&[0x08, 0x10, 0x18]),
        }
    }

    pub fn ctrl(&mut self) -> u8 {
        match self.rng.below(4) {
            0..=1 => self.env.ctrl ^ self.rng.below(4) as u8,
            2 => self.env.ctrl ^ self.rng.pick(&[0x04, 0x08, 0x10, 0x20, 0x80]),
            _ => self.rng.byte(),
        }
    }

    pub fn vram(&mut self) -> u16 {
        let low = u16::from(self.rng.byte());
        match self.rng.below(8) {
            0..=2 => 0x2000 + self.rng.below(0x1000) as u16,
            3 => 0x23c0 | (self.rng.below(4) as u16) << 10 | low & 0x3f,
            4 => 0x3f00 | low,
            5 => self.rng.below(0x2000) as u16,
            6 => 0x3fc0 | low,
            _ => self.rng.below(0x10000) as u16,
        }
    }

    pub fn ppu_write(&mut self) {
        for _ in 0..self.rng.range(1..=3) {
            let register = self.rng.below(8) as u16;
            let value = match register {
                0 => self.ctrl(),
                1 => self.mask(),
                3 => self.rng.byte() & self.rng.pick(&[0, 3, 0xff, 0xfc]),
                _ => self.rng.byte(),
            };
            let address = self.ppu(register);
            self.store(address, value);
            if self.rng.one_in(2) {
                self.filler();
            }
        }
    }

    pub fn ppu_read(&mut self) {
        for _ in 0..self.rng.range(1..=4) {
            let register = self.rng.pick(&[2, 4, 4, 7, 7, 2, 0, 1, 3, 5, 6]);
            let address = self.ppu(register);
            self.load(address);
            self.observe();
        }
    }

    /// Change the scroll, the tables or the mask while the picture is drawn.
    pub fn split(&mut self) {
        let [a, b] = [self.rng.byte(), self.rng.byte()];
        let banks = self.env.board.mapper != Mapper::Nrom;
        match self.rng.below(if banks { 10 } else { 7 }) {
            0 => {
                self.store(0x2005, a);
                self.store(0x2005, b);
            }
            1 => {
                let address = self.vram();
                self.seek(address);
            }
            2 => {
                // Nametable, Y, X and the low address byte, as in many games.
                self.store(0x2006, a & 0x0c);
                self.store(0x2005, b);
                self.store(0x2005, a);
                self.store(0x2006, (b & 0xf8) << 2 | a >> 3);
            }
            3 => {
                let ctrl = self.ctrl();
                self.store(0x2000, ctrl);
            }
            4 => {
                let mask = self.mask();
                self.store(0x2001, mask);
            }
            5 => self.store(0x2003, a),
            6 => {
                let register = self.rng.pick(&[0x2005, 0x2006, 0x2007, 0x2004]);
                self.store(register, a);
            }
            _ => self.map_patterns(),
        }
    }

    /// Repeat a split with an arbitrary lap. The write drifts through every
    /// dot because a lap is rarely a whole number of scanlines.
    pub fn raster(&mut self) {
        let count = self.rng.range(2..=120) as u8;
        let pause = self.rng.below(28) as u8;
        self.repeat(count, |w| {
            w.split();
            if w.rng.one_in(3) {
                w.split();
            }
            if pause > 0 {
                w.spin(pause);
            }
            if w.rng.one_in(3) {
                let register = w.rng.pick(&[2, 4, 7]);
                let address = w.ppu(register);
                w.load(address);
                w.observe();
            }
        });
    }

    /// Wait for vertical blank, then touch a register within a few dots of a
    /// place where the picture unit changes state. Random rasters rarely land
    /// there.
    pub fn race_beam(&mut self) {
        let line = self.rng.below(240);
        let region = self.env.board.region;
        let [blank, last] = match region {
            Region::Ntsc => [241, 261],
            Region::Pal => [241, 311],
            Region::Dendy => [291, 311],
        };
        // PAL refreshes sprite memory from line 265 on.
        let special = if region == Region::Pal {
            (265, 0)
        } else {
            (last, 338)
        };
        let (line, dot) = self.rng.pick(&[
            (blank, 0),  // vertical blank begins
            (last, 1),   // the flags clear
            (last, 257), // the horizontal scroll returns
            (last, 280), // the vertical scroll returns
            (last, 304),
            (last, 338), // a short frame skips a dot
            special,
            (0, 0), // stale sprites meet the first pixel
            (line, 0),
            (line, 64), // sprite evaluation begins
            (line, 256),
            (line, 320), // sprite fetches end
            (239, 340),
        ]);
        let lines = last + 1;
        let lines_after_blank = (line + lines - blank - 1) % lines + 1;
        let dots = lines_after_blank * 341 + dot;
        let cycles = if region == Region::Pal {
            dots * 5 / 16
        } else {
            dots / 3
        };
        let status = self.ppu(2);
        // Turn rendering off there, or on.
        let mask = self.env.mask;
        let off = mask & self.rng.pick(&[0xe7, 0xe7, 0xef, 0xf7]);
        let [before, after] = self.rng.pick(&[[mask, off], [off, mask]]);
        let laps = self.rng.range(1..=6);
        let early = self.rng.below(24) + 5 * laps;
        self.repeat(laps as u8, |w| {
            w.op("BIT", Abs(status));
            let top = w.here();
            w.op("BIT", Abs(status));
            w.op("BPL", To(top));
            w.store(0x2001, before);
            w.pause(cycles - early);
            // The lap counter adds five cycles per remaining lap.
            w.op("LDX", Zp(w.counter - 1));
            let top = w.here();
            w.op("DEX", Not);
            w.op("BNE", To(top));
            match w.rng.below(8) {
                0..=2 => w.store(0x2001, after),
                3 | 4 => w.split(),
                5 => w.ppu_read(),
                6 => {
                    let start = w.rng.byte();
                    w.store(0x2003, start);
                }
                _ => w.sprite_dma(),
            }
            w.ppu_read();
        });
        self.store(0x2001, mask);
    }

    pub fn blank_and_restore(&mut self) {
        let off = self.rng.pick(&[0, 0, 0x06, 0xe1]);
        self.store(0x2001, off);
        for _ in 0..self.rng.below(4) {
            match self.rng.below(4) {
                0 => self.filler(),
                1 => self.ppu_read(),
                2 => self.sprite_port(),
                _ => {
                    let count = self.rng.below(40) as u8 + 1;
                    self.spin(count);
                }
            }
        }
        let mask = self.env.mask;
        self.store(0x2001, mask);
    }

    pub fn sprite_dma(&mut self) {
        if self.rng.one_in(2) {
            let start = self.rng.byte() & self.rng.pick(&[0, 0, 0xff, 0xfc, 3]);
            self.store(0x2003, start);
        }
        let [_, rom] = (self.env.half + SPRITES).to_le_bytes();
        let page = match self.rng.below(12) {
            0..=5 => 2,
            6 | 7 => rom + self.rng.below(2) as u8,
            8 => rom + self.rng.below(16) as u8,
            9 => self.rng.pick(&[0x20, 0x40, 0x50, 0x3f, 0x60, 0x0a]),
            10 => self.rng.below(8) as u8,
            _ => self.rng.byte(),
        };
        match self.rng.below(8) {
            0 => {
                // Two writes on consecutive cycles. The second page wins.
                let name = self.rng.pick(&["ASL", "ROL", "LSR", "INC"]);
                self.op(name, Abs(0x4014));
            }
            1 => {
                self.op("LDA", Imm(page));
                self.op("STA", Abs(0x4014));
                self.op("STA", Abs(0x4014));
            }
            _ => self.store(0x4014, page),
        }
        if self.rng.one_in(3) {
            // The first read after the transfer repeats while it is stalled.
            let address = self.device();
            self.load(address);
            self.observe();
        }
    }

    pub fn sprite_port(&mut self) {
        if self.rng.one_in(2) {
            let start = self.rng.byte();
            self.store(0x2003, start);
        }
        for _ in 0..self.rng.range(1..=6) {
            let port = self.ppu(4);
            if self.rng.one_in(2) {
                let value = self.rng.byte();
                self.store(port, value);
            } else {
                self.load(port);
                self.observe();
            }
        }
    }

    pub fn move_sprites(&mut self) {
        let field = self.rng.below(4) as u16;
        let step = self.rng.pick(&[1, 2, 0xff, 8, 0x40, 0x80]);
        let count = self.rng.pick(&[1, 8, 64]);
        self.op("LDX", Imm(0));
        self.op("LDY", Imm(count));
        let top = self.here();
        self.op("LDA", AbsX(0x0200 + field));
        self.op("CLC", Not);
        self.op("ADC", Imm(step));
        self.op("STA", AbsX(0x0200 + field));
        for _ in 0..4 {
            self.op("INX", Not);
        }
        self.op("DEY", Not);
        self.op("BNE", To(top));
    }

    pub fn seek(&mut self, address: u16) {
        let port = self.ppu(6);
        self.store(port, (address >> 8) as u8);
        self.store(port, address as u8);
    }

    /// Copy a table through $2007 in either direction of the nametable. With
    /// rendering on, each access moves the scroll instead.
    pub fn upload(&mut self) {
        let blank = self.rng.one_in(2);
        if blank {
            self.store(0x2001, 0);
        }
        let ctrl = self.env.ctrl ^ self.rng.pick(&[0, 4]);
        self.store(0x2000, ctrl);
        if self.rng.one_in(2) {
            self.op("BIT", Abs(0x2002));
        }
        let address = self.vram();
        self.seek(address);
        let table = self.env.half
            + self
                .rng
                .pick(&[TILES, TILES + 0x100, NAMES, PALETTE, NOISE]);
        let start = self.rng.pick(&[0, 0xe0, 0xf0, 0xc0, 0x80]);
        let data = self.ppu(7);
        self.op("LDX", Imm(start));
        let top = self.here();
        self.op("LDA", AbsX(table));
        self.op("STA", Abs(data));
        self.op("INX", Not);
        self.op("BNE", To(top));
        if blank {
            let mask = self.env.mask;
            self.store(0x2001, mask);
        }
    }

    /// Read video memory back. With rendering off the palette answers at once,
    /// through the grey filter.
    pub fn download(&mut self) {
        let blank = self.rng.one_in(2);
        if blank {
            let off = self.rng.pick(&[0, 1]);
            self.store(0x2001, off);
        }
        if self.rng.one_in(2) {
            let address = self.vram();
            self.seek(address);
        }
        let port = self.ppu(7);
        let count = self.rng.range(1..=40) as u8;
        self.repeat(count, |w| {
            w.load(port);
            w.observe();
        });
        if blank {
            let mask = self.env.mask;
            self.store(0x2001, mask);
        }
    }
}
