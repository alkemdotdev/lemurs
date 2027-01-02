//! Bank switches, the MMC3 scanline counter and the wiring that MMC3 controls.
use super::super::{
    asm::Arg::*,
    board::Mapper,
    tables::{BANKED, CROSSING, NOISE},
};
use super::Writer;

impl Writer<'_> {
    /// Each MMC3 register answers at every other address of an 8 KiB range.
    fn mapper_register(&mut self, register: u16) -> u16 {
        register + 2 * self.rng.below(0x1000) as u16
    }

    fn mapper_write(&mut self, register: u16, value: u8) {
        let address = self.mapper_register(register);
        self.store(address, value);
    }

    /// Point one of the eight MMC3 bank registers at a bank. The select byte
    /// also holds the two bits that swap the halves of each memory.
    fn map(&mut self, register: u8, bank: u8) {
        let window = if self.rng.one_in(6) {
            self.rng.byte() & 0xc0
        } else {
            self.env.window
        };
        // Selecting a bank without bit 5 also shuts the RAM inside an MMC6.
        let mmc6 = self.env.board.mapper == Mapper::Mmc6;
        let open = if mmc6 && !self.rng.one_in(4) { 0x20 } else { 0 };
        self.mapper_write(0x8000, window | open | register);
        self.mapper_write(0x8001, bank);
    }

    /// Change the pattern tables, often between two fetches of one tile.
    pub fn map_patterns(&mut self) {
        let bank = self.rng.byte();
        if self.env.board.mapper.is_mmc3() {
            let register = self.rng.below(6) as u8;
            self.map(register, bank);
        } else {
            // CNROM listens to all of program memory, and that memory can
            // pull bits low. NROM ignores the write.
            let address = 0x8000 + self.rng.below(0x8000) as u16;
            self.store(address, bank);
        }
    }

    /// Change program memory anywhere but in its last 8 KiB, which hold this
    /// code. Other boards see a pattern switch or nothing.
    pub fn map_program(&mut self) {
        let bank = self.rng.byte();
        if self.env.board.mapper.is_mmc3() {
            let register = self.rng.pick(&[6, 7]);
            self.map(register, bank);
        } else {
            self.map_patterns();
        }
    }

    /// Switch a bank, then read it or run its copy of the banked routine.
    pub fn switch_program(&mut self) {
        self.map_program();
        if self.rng.one_in(2) {
            self.call_bank();
        } else {
            let address = 0x8000 + self.rng.below(0x6000) as u16;
            self.load(address);
            self.observe();
        }
    }

    /// One routine stays inside its window. The other starts in one window and
    /// ends in the next, which may show any other bank.
    pub fn call_bank(&mut self) {
        let window = self.rng.pick(&[0x8000, 0xa000, 0xc000]);
        let routine = self.rng.pick(&[BANKED, CROSSING]);
        self.op("JSR", Abs(window + routine));
    }

    /// Set up interrupts from the scanline counter. Short latches split one
    /// picture several times. The usual order comes first, then odd ones.
    pub fn count_scanlines(&mut self) {
        let latch = match self.rng.below(5) {
            0 => self.rng.below(4) as u8,
            1 | 2 => self.rng.below(40) as u8,
            3 => self.rng.below(240) as u8,
            _ => self.rng.byte(),
        };
        let mut registers = vec![0xe000, 0xc000, 0xc001, 0xe001];
        match self.rng.below(6) {
            0 => drop(registers.remove(self.rng.below(4))),
            1 => registers.swap(self.rng.below(4), self.rng.below(4)),
            2 => registers.insert(self.rng.below(5), 0xc001),
            _ => {}
        }
        for register in registers {
            self.mapper_write(register, latch);
            if self.rng.one_in(6) {
                self.filler();
            }
        }
        if self.rng.one_in(2) {
            self.op("CLI", Not);
        }
    }

    /// The handler clears the request and usually asks for another one.
    pub fn acknowledge(&mut self) {
        self.mapper_write(0xe000, 0);
        if self.rng.one_in(3) {
            let latch = self.rng.pick(&[0, 1, 7, 15, 30, 60, 120]);
            self.mapper_write(0xc000, latch);
            if self.rng.one_in(2) {
                self.mapper_write(0xc001, 0);
            }
        }
        if !self.rng.one_in(4) {
            self.mapper_write(0xe001, 0);
        }
    }

    /// The counter watches one PPU address pin. Outside rendering a program
    /// moves that pin itself through $2006 and $2007. Short pulses do not
    /// count, so sweep the time between two moves.
    pub fn move_address_pin(&mut self) {
        let blank = !self.rng.one_in(4);
        if blank {
            self.store(0x2001, 0);
        }
        if self.rng.one_in(2) {
            self.op("BIT", Abs(0x2002));
        }
        let low = self.rng.below(0x1000) as u16 + self.rng.pick(&[0, 0, 0x2000]);
        let edge = self.rng.pick(&[0x0ffe, 0x0fff, 0x0fe0, 0x2fff]);
        let count = self.rng.range(1..=40) as u8;
        let style = self.rng.below(3);
        self.repeat(count, |w| match style {
            0 => {
                // Each access moves the address by 1 or 32 and crosses the pin.
                w.seek(edge);
                for _ in 0..w.rng.range(1..=4) {
                    let name = w.rng.pick(&["BIT", "STA", "INC"]);
                    w.op(name, Abs(0x2007));
                }
            }
            1 => {
                // Two writes on consecutive cycles load both address bytes.
                let name = w.rng.pick(&["INC", "ASL", "DEC", "ROR"]);
                for _ in 0..w.rng.range(1..=4) {
                    w.op(name, Abs(0x2006));
                }
            }
            _ => {
                w.seek(low);
                for _ in 0..w.rng.below(3) {
                    w.filler();
                }
                w.seek(low | 0x1000);
            }
        });
        if blank {
            let mask = self.env.mask;
            self.store(0x2001, mask);
        }
    }

    /// Nametable mirroring and the two protection bits of cartridge RAM.
    pub fn rewire(&mut self) {
        if self.rng.one_in(2) {
            let value = self.rng.byte();
            return self.mapper_write(0xa000, value);
        }
        if self.env.board.mapper == Mapper::Mmc6 {
            return self.use_mmc6_ram();
        }
        let protect = self.rng.pick(&[0, 0x40, 0xc0]);
        self.mapper_write(0xa001, protect);
        let address = 0x6000 + self.rng.below(0x100) as u16;
        let value = self.rng.byte();
        self.store(address, value);
        self.load(address);
        self.observe();
        self.mapper_write(0xa001, 0x80);
    }

    /// The RAM inside an MMC6 answers from $7000 to $7FFF. Bit 5 of $8000 opens
    /// it, and each half has its own bits for reading and writing in $A001.
    fn use_mmc6_ram(&mut self) {
        let open = self.rng.pick(&[0x20, 0x20, 0x20, 0]);
        let window = self.env.window;
        self.mapper_write(0x8000, window | open);
        let permissions = self.rng.byte();
        self.mapper_write(0xa001, permissions);
        for _ in 0..self.rng.range(1..=5) {
            let address = 0x6f00 + self.rng.below(0x1100) as u16;
            match self.rng.below(4) {
                0 | 1 => {
                    let value = self.rng.byte();
                    self.store(address, value);
                }
                2 => {
                    let name = self.rng.pick(&["INC", "ASL", "DEC"]);
                    self.op(name, Abs(address));
                }
                _ => {}
            }
            // Its four copies show the same byte.
            let copy = self.rng.pick(&[0, 0x400, 0x800, 0xc00]);
            self.load(if address < 0x7000 {
                address
            } else {
                0x7000 | (address + copy) & 0xfff
            });
            self.observe();
        }
    }

    /// Start from a known program mapping. A soft reset changes no bank.
    pub fn wake_mmc3(&mut self) {
        self.op("LDA", Imm(0));
        self.op("STA", Abs(0x8000));
        if !self.rng.one_in(4) {
            self.op("STA", Abs(0xe000));
        }
        if self.rng.one_in(2) {
            self.op("LDA", Imm(0x80));
            self.op("STA", Abs(0xa001));
        }
        if self.rng.one_in(3) {
            return;
        }
        // Eight random banks from a table.
        self.op("LDX", Imm(7));
        let top = self.here();
        self.op("STX", Abs(0x8000));
        self.op("LDA", AbsX(self.env.half + NOISE));
        self.op("STA", Abs(0x8001));
        self.op("DEX", Not);
        self.op("BPL", To(top));
    }
}
