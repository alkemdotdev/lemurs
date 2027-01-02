//! Controllers, register side effects and the floating processor bus.
use super::super::asm::Arg::*;
use super::Writer;

impl Writer<'_> {
    /// A PPU register, often through one of its mirrors.
    pub fn ppu(&mut self, register: u16) -> u16 {
        let mirror = if self.rng.one_in(2) {
            0
        } else {
            self.rng.below(1024) as u16
        };
        0x2000 + register + 8 * mirror
    }

    /// An address where a write or even a read may have an effect.
    pub fn device(&mut self) -> u16 {
        match self.rng.below(if self.env.silent { 6 } else { 9 }) {
            0..=3 => {
                let register = self.rng.below(8) as u16;
                self.ppu(register)
            }
            4 => 0x4016 + self.rng.below(2) as u16,
            // Bank registers on some boards.
            5 => 0x8000 + self.rng.below(0x8000) as u16,
            6 => 0x4015,
            _ => 0x4000 + self.rng.below(0x20) as u16,
        }
    }

    /// The strobe reaches the pads only on alternate cycles, and a read holds
    /// its pad until another address appears.
    pub fn controllers(&mut self) {
        match self.rng.below(5) {
            0 => {
                let name = self.rng.pick(&["INC", "DEC", "LSR", "slo", "isc"]);
                self.op(name, Abs(0x4016));
            }
            1 => self.store(0x4016, 1),
            _ => {
                self.op("LDA", Imm(1));
                self.op("STA", Abs(0x4016));
                for _ in 0..self.rng.below(3) {
                    self.filler();
                }
                let value = self.rng.byte() & 0xfe;
                self.op("LDA", Imm(value));
                self.op("STA", Abs(0x4016));
            }
        }
        let port = 0x4016 + self.rng.below(2) as u16;
        let count = self.rng.pick(&[1, 4, 8, 8, 10]);
        self.repeat(count, |w| {
            w.load(port);
            w.observe();
        });
    }

    pub fn modify_register(&mut self) {
        let name = self.rng.pick(&[
            "ASL", "LSR", "ROL", "ROR", "INC", "DEC", "slo", "rla", "sre", "rra", "dcp", "isc",
        ]);
        let address = self.device();
        if self.rng.one_in(2) {
            self.op(name, Abs(address));
        } else {
            let index = self.rng.byte();
            self.op("LDX", Imm(index));
            self.op(name, AbsX(address.wrapping_sub(index.into())));
        }
        self.observe_flags();
    }

    /// The PPU keeps the last byte on its own bus for about 36 pictures. A
    /// status read refreshes only three of its bits.
    pub fn watch_ppu_bus_fade(&mut self) {
        if !self.rng.one_in(8) {
            return self.ppu_read();
        }
        let status = self.rng.one_in(2);
        self.store(0x2003, 0xff);
        // Each lap takes at least 5,124 cycles.
        self.repeat(220, |w| {
            for _ in 0..4 {
                w.spin(0);
            }
            if status {
                w.op("BIT", Abs(0x2002));
            }
            w.load(0x2003);
            w.observe();
        });
    }

    /// Read where nothing answers. The result is whatever moved last.
    pub fn open_bus(&mut self) {
        for _ in 0..self.rng.range(1..=4) {
            let address = match self.rng.below(5) {
                0 => 0x4000 + self.rng.below(0x15) as u16,
                1 => 0x4018 + self.rng.below(0xe8) as u16,
                2 => 0x6000 + self.rng.below(0x2000) as u16,
                _ => 0x4100 + self.rng.below(0x1f00) as u16,
            };
            if self.rng.one_in(3) {
                let value = self.rng.byte();
                self.store(address, value);
            }
            self.load(address);
            self.observe();
        }
    }
}
