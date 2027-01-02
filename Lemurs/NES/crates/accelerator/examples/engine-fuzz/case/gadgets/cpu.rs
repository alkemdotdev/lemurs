//! Plain instructions, the stack and unusual places to run code.
use super::super::{
    asm::{self, Arg::*, Line, Mode},
    tables::{NOISE, POINTERS},
};
use super::{DIGEST, NMIS, SCRATCH, Writer};

impl Writer<'_> {
    /// Burn cycles without a device. Lengths span every CPU and DMA phase.
    pub fn delay(&mut self) {
        match self.rng.below(6) {
            0 | 1 => {
                for _ in 0..self.rng.range(1..=6) {
                    self.filler();
                }
            }
            2 | 3 => {
                let count = self.rng.byte() | 1;
                self.spin(count);
            }
            4 => {
                let outer = self.rng.range(1..=22) as u8;
                self.op("LDY", Imm(outer));
                let top = self.here();
                let inner = self.rng.byte();
                self.spin(inner);
                self.op("DEY", Not);
                self.op("BNE", To(top));
            }
            _ => {
                let count = self.rng.range(2..=60) as u8;
                self.repeat(count, |w| {
                    for _ in 0..w.rng.range(1..=5) {
                        w.filler();
                    }
                });
            }
        }
    }

    pub fn spin(&mut self, count: u8) {
        self.op("LDX", Imm(count));
        let top = self.here();
        self.op("DEX", Not);
        self.op("BNE", To(top));
    }

    /// Burn close to this many cycles. A branch across a page adds some.
    pub fn pause(&mut self, cycles: usize) {
        let outer = cycles / 1286;
        if outer > 0 {
            self.op("LDY", Imm(outer as u8));
            let top = self.here();
            self.spin(0);
            self.op("DEY", Not);
            self.op("BNE", To(top));
        }
        let inner = (cycles % 1286 / 5).clamp(1, 255);
        self.spin(inner as u8);
        for _ in 0..cycles % 5 {
            self.op("NOP", Not);
        }
    }

    /// Two to seven cycles. Some forms write RAM and so end a read-only loop.
    pub fn filler(&mut self) {
        let cell = SCRATCH + self.rng.below(32) as u8;
        match self.rng.below(12) {
            0 | 1 => self.op("NOP", Not),
            2 => self.op("BIT", Zp(cell)),
            3 => self.op("LDA", ZpX(cell)),
            4 => self.op("nop", Zp(cell)),
            5 => self.op("LDA", Abs(0x0800 + u16::from(cell))),
            6 => self.op("nop", AbsX(0x02f0)),
            7 => self.op("INC", Zp(cell)),
            8 => self.op("ROL", ZpX(cell)),
            9 => self.op("STA", Zp(cell)),
            10 => {
                self.op("PHA", Not);
                self.op("PLA", Not);
            }
            _ => self.op("LDA", AbsY(self.env.half + NOISE + 0x80)),
        }
    }

    /// A busy loop over memory, like the work a game does between pictures.
    pub fn crunch(&mut self) {
        let source = self
            .rng
            .pick(&[0x0200, 0x0300, 0x0600, self.env.half + NOISE]);
        let target = self.rng.pick(&[0x0600, 0x0e00, 0x0700, 0x1f00]);
        let start = self.rng.byte();
        self.op("LDX", Imm(start));
        let top = self.here();
        self.op("LDA", AbsX(source));
        for _ in 0..self.rng.range(1..=4) {
            let name = self.rng.pick(&["EOR", "ADC", "SBC", "AND", "ORA", "CMP"]);
            let cell = self.rng.below(8) as u8;
            self.op(name, Zp(cell));
            if self.rng.one_in(3) {
                let name = self.rng.pick(&["ROL", "LSR", "ASL", "ROR", "CLC", "SEC"]);
                self.op(name, Not);
            }
        }
        self.op("STA", AbsX(target));
        let name = self.rng.pick(&["INX", "DEX"]);
        self.op(name, Not);
        self.op("BNE", To(top));
    }

    pub fn arithmetic(&mut self) {
        for _ in 0..self.rng.range(2..=12) {
            self.compute(false);
        }
    }

    pub fn undocumented(&mut self) {
        for _ in 0..self.rng.range(1..=6) {
            self.compute(true);
        }
        if self.rng.one_in(2) {
            self.observe_flags();
        }
    }

    /// A random instruction that keeps control flow and devices alone.
    pub fn compute(&mut self, undocumented: bool) {
        let (op, name, mode) = loop {
            let op = self.rng.byte();
            let (name, mode) = asm::describe(op);
            let lowercase = name.starts_with(|c: char| c.is_ascii_lowercase());
            let control = matches!(name, "BRK" | "JSR" | "RTI" | "RTS" | "JMP" | "kil" | "SED");
            let risky = matches!(name, "TXS" | "PLP" | "CLI" | "SEI" | "tas" | "las")
                && !self.rng.one_in(8);
            if lowercase == undocumented && !control && !risky && mode != Mode::Relative {
                break (op, name, mode);
            }
        };
        let byte = self.rng.byte();
        let cell = SCRATCH + (byte & 31);
        let writes = matches!(
            name,
            "STA" | "STX" | "STY" | "ASL" | "LSR" | "ROL" | "ROR" | "INC" | "DEC"
        ) || (undocumented && !matches!(name, "nop" | "lax" | "las"));
        let page = if writes {
            self.rng.pick(&[0x0300, 0x0600, 0x0700, 0x0e00, 0x1600])
        } else {
            let wild = u16::from(self.rng.byte()) << 8;
            // Leave devices to the fragments that set them up.
            if (0x2000..0x6000).contains(&wild) {
                wild & 0x1f00
            } else {
                wild
            }
        };
        let page = if self.env.board.has_open_ram() && self.rng.one_in(6) {
            0x6000 + u16::from(byte & 15) * 0x100
        } else if self.rng.one_in(12) {
            self.env.half + NOISE
        } else {
            page
        };
        // The high byte of a pointer at $FF comes from $00. Only read there.
        let pointer = if !writes && self.rng.one_in(8) {
            0xff
        } else {
            POINTERS + (byte & 0x1e)
        };
        let arg = match mode {
            Mode::Implied => Not,
            Mode::Immediate => Imm(byte),
            Mode::Zero => Zp(cell),
            Mode::ZeroX | Mode::ZeroY => {
                let index = self.rng.byte();
                let base = cell.wrapping_sub(index);
                if mode == Mode::ZeroX {
                    self.op("LDX", Imm(index));
                    ZpX(base)
                } else {
                    self.op("LDY", Imm(index));
                    ZpY(base)
                }
            }
            Mode::Absolute => Abs(page + u16::from(byte)),
            Mode::AbsoluteX => AbsX(page + u16::from(byte)),
            Mode::AbsoluteY => AbsY(page + u16::from(byte)),
            Mode::IndirectX => {
                let index = self.rng.byte();
                self.op("LDX", Imm(index));
                IndX(pointer.wrapping_sub(index))
            }
            Mode::IndirectY => IndY(pointer),
            Mode::Indirect | Mode::Relative => unreachable!("control flow is excluded"),
        };
        self.lines.push(Line::Code(op, arg));
    }

    /// Taken and untaken branches. A page boundary can fall anywhere, and a
    /// taken branch polls for interrupts on fewer cycles than it runs.
    pub fn branches(&mut self) {
        for _ in 0..self.rng.range(2..=8) {
            let name = self
                .rng
                .pick(&["BPL", "BMI", "BVC", "BVS", "BCC", "BCS", "BNE", "BEQ"]);
            let over = self.label();
            self.op(name, To(over));
            for _ in 0..self.rng.below(4) {
                let name = self
                    .rng
                    .pick(&["INX", "INY", "CLC", "SEC", "DEX", "LSR", "CLV", "TXA"]);
                self.op(name, Not);
            }
            self.place(over);
            let name = self.rng.pick(&["INX", "ASL", "DEY", "TYA", "NOP"]);
            self.op(name, Not);
        }
    }

    /// The high byte comes from the start of the same page.
    pub fn jump_indirect(&mut self) {
        let next = self.label();
        let low: u8 = self.rng.pick(&[0xff, 0xff, 0x40]);
        for (at, half) in [(low, Low(next)), (low.wrapping_add(1), High(next))] {
            self.op("LDA", half);
            self.op("STA", Abs(0x0600 + u16::from(at)));
        }
        self.op("JMP", Ind(0x0600 + u16::from(low)));
        self.place(next);
    }

    /// Code in RAM can change the operand it is about to execute.
    pub fn mutate(&mut self) {
        let target = self.label();
        self.op("INC", At(target, 1));
        self.place(target);
        let value = self.rng.byte();
        self.op("LDA", Imm(value));
        self.op("STA", Zp(DIGEST + 3));
    }

    pub fn stack(&mut self) {
        match self.rng.below(4) {
            0 => {
                let sp = self.rng.pick(&[0, 1, 2, 0xff, 0x80, 0xfe]);
                self.op("LDX", Imm(sp));
                self.op("TXS", Not);
            }
            1 => {
                self.op("TSX", Not);
                self.op("TXA", Not);
                self.observe();
            }
            _ => {}
        }
        let depth = self.rng.range(1..=5);
        for _ in 0..depth {
            let name = self.rng.pick(&["PHA", "PHP"]);
            self.op(name, Not);
        }
        for _ in 0..depth {
            self.op("PLA", Not);
            self.observe();
        }
    }

    pub fn subroutine(&mut self) {
        match self.env.subroutines.as_slice() {
            [] => self.filler(),
            list => {
                let label = self.rng.pick(list);
                self.op("JSR", To(label));
            }
        }
    }

    pub fn ram_routine(&mut self) {
        match self.env.routines.as_slice() {
            [] => self.filler(),
            list => {
                let address = self.rng.pick(list);
                // Work RAM answers at four addresses.
                let mirrors = if address < 0x0800 { 4 } else { 1 };
                let mirror = self.rng.below(mirrors) as u16;
                self.op("JSR", Abs(address + 0x0800 * mirror));
            }
        }
    }

    /// The PPU's own latch answers the fetch with the RTS just written.
    pub fn run_from_ppu(&mut self) {
        self.op("LDA", Imm(0x60));
        self.op("STA", Abs(0x2003));
        let port = self.rng.pick(&[0, 1, 3, 5, 6]);
        let address = self.ppu(port);
        self.op("JSR", Abs(address));
    }

    /// The address bytes of the call stay on the bus and run as code.
    pub fn run_open_bus(&mut self) {
        if !self.env.board.has_open_ram() || !self.rng.one_in(3) {
            return self.open_bus();
        }
        // Land in cartridge RAM again with a return in place.
        self.store(0x6000, 0x60);
        self.store(0x6001, 0x60);
        let high = self.rng.pick(&[0x41, 0x50, 0x5a, 0x58]);
        let low = self.rng.byte();
        self.op("JSR", Abs(u16::from_be_bytes([high, low])));
    }

    /// Run a table of random bytes. An RTS comes up sooner or later.
    pub fn garbage(&mut self) {
        if !self.rng.one_in(4) {
            return self.undocumented();
        }
        let entry = self.env.half + NOISE + u16::from(self.rng.byte());
        self.op("JSR", Abs(entry));
    }

    pub fn jam(&mut self) {
        if !self.rng.one_in(12) {
            return self.delay();
        }
        let over = self.label();
        self.op("LDA", Zp(NMIS));
        let value = self.rng.pick(&[3, 7, 15]);
        self.op("AND", Imm(value));
        self.op("BNE", To(over));
        let stuck = self.rng.pick(&[0x02, 0x12, 0x32, 0x92, 0xf2]);
        self.lines.push(Line::Code(stuck, Not));
        self.place(over);
    }
}
