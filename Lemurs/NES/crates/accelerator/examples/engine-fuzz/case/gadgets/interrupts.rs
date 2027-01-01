//! Waiting for interrupts, racing them and changing when they may arrive.
use super::super::{asm::Arg::*, board::Mapper, tables::NOISE};
use super::{IRQS, NMIS, SAVED, SCRATCH, SKIP, Writer};

impl Writer<'_> {
    /// Poll vertical blank, sprite zero or overflow. Short laps sweep the
    /// race on the dot that sets the flag.
    pub fn poll_status(&mut self) {
        let status = self.ppu(2);
        let bounded = !self.waits || !self.rng.one_in(3);
        if bounded {
            let limit = self.rng.byte();
            self.op("LDX", Imm(limit));
            let value = self.rng.range(1..=8) as u8;
            self.op("LDY", Imm(value));
        }
        if self.rng.one_in(2) {
            // Wait for the old sprite-zero flag to clear first. It always does.
            let top = self.here();
            if self.rng.one_in(2) {
                self.op("INC", Zp(SCRATCH));
            }
            self.op("BIT", Abs(status));
            self.op("BVS", To(top));
        }
        let out = self.label();
        let top = self.here();
        let (again, done) = match self.rng.below(5) {
            0 => {
                self.op("BIT", Abs(status));
                ("BPL", "BMI")
            }
            1 => {
                self.op("LDA", Abs(status));
                ("BPL", "BMI")
            }
            2 => {
                self.op("BIT", Abs(status));
                ("BVC", "BVS")
            }
            3 => {
                let flag = self.rng.pick(&[0x20, 0x40, 0x80, 0xc0]);
                self.op("LDA", Abs(status));
                self.op("AND", Imm(flag));
                ("BEQ", "BNE")
            }
            _ => {
                let flag = self.rng.pick(&[0x20, 0x40, 0x80]);
                self.op("LDA", Imm(flag));
                self.op("BIT", Abs(status));
                ("BEQ", "BNE")
            }
        };
        if bounded {
            self.op(done, To(out));
            self.op("DEX", Not);
            self.op("BNE", To(top));
            self.op("DEY", Not);
            self.op("BNE", To(top));
            self.place(out);
            // The lap that ended the wait pins the flag to a few dots.
            self.op("TXA", Not);
            self.observe();
        } else {
            for _ in 0..self.rng.below(3) {
                self.op("NOP", Not);
            }
            self.op(again, To(top));
            self.place(out);
        }
    }

    fn arm_nmi(&mut self) {
        let ctrl = self.env.ctrl | 0x80;
        self.store(0x2000, ctrl);
    }

    /// Ask for an IRQ soon, if this cartridge uses a chip that raises one.
    fn arm_irq(&mut self) -> bool {
        let silent = self.env.silent;
        let mmc3 = self.env.board.mapper == Mapper::Mmc3;
        match self.rng.below(4) {
            0 if !silent => {
                let rate = self.rng.byte() & 15;
                self.store(0x4010, 0x80 | rate);
                let size = self.rng.below(3) as u8;
                self.store(0x4013, size);
                self.store(0x4015, 0x1f);
            }
            1 if !silent => self.store(0x4017, 0),
            _ if mmc3 => self.count_scanlines(),
            _ if silent => return false,
            _ => self.store(0x4017, 0),
        }
        self.op("CLI", Not);
        true
    }

    /// The read-only loop of a program that has finished its frame.
    pub fn wait_for_interrupt(&mut self) {
        let cell = if self.rng.one_in(3) && self.arm_irq() {
            IRQS
        } else {
            self.arm_nmi();
            NMIS
        };
        if self.waits && self.rng.one_in(4) {
            // Start anywhere in the picture, even just before it ends.
            let cycles = self.rng.below(27_000);
            self.pause(cycles);
        }
        let mirror = Abs(u16::from(cell) + 0x0800 * self.rng.below(4) as u16);
        let form = self.rng.below(6);
        let bounded = !self.waits;
        if bounded {
            self.op("LDY", Imm(0));
        }
        self.op("LDA", Zp(cell));
        if form >= 3 {
            self.op("STA", Zp(SAVED));
        }
        let out = self.label();
        let top = self.here();
        for _ in 0..[0, 0, 1, 3][self.rng.below(4)] {
            // Read-only, and indifferent to A.
            let quiet = self.rng.pick(&[
                ("NOP", Not),
                ("BIT", Abs(self.env.half + NOISE)),
                ("LDX", Zp(SCRATCH)),
                ("CLC", Not),
                ("nop", AbsX(0x02ff)),
                ("LDX", Abs(0x0600)),
            ]);
            self.op(quiet.0, quiet.1);
        }
        match form {
            0 => self.op("CMP", Zp(cell)),
            1 => self.op("CMP", mirror),
            2 => {
                self.op("EOR", Imm(0xff));
                self.op("EOR", Imm(0xff));
                self.op("CMP", Zp(cell));
            }
            3 => {
                self.op("LDA", Zp(cell));
                self.op("CMP", Zp(SAVED));
            }
            4 => {
                self.op("LDX", mirror);
                self.op("CPX", Zp(SAVED));
            }
            _ => {
                self.op("LDA", mirror);
                self.op("EOR", Zp(SAVED));
            }
        }
        if bounded {
            self.op("BNE", To(out));
            self.op("DEY", Not);
            self.op("BNE", To(top));
        } else if self.rng.one_in(3) {
            self.op("BNE", To(out));
            self.op("JMP", To(top));
        } else {
            self.op("BEQ", To(top));
        }
        self.place(out);
    }

    /// The handler moves the return address past the loop.
    pub fn jump_to_self(&mut self) {
        if !self.waits {
            return self.delay();
        }
        self.arm_nmi();
        self.op("LDA", Imm(1));
        self.op("STA", Zp(SKIP));
        let top = self.here();
        self.op("JMP", To(top));
    }

    /// CLI, SEI and PLP act one instruction late. RTI acts at once.
    pub fn interrupt_mask(&mut self) {
        if self.rng.one_in(3) {
            self.arm_irq();
        }
        for _ in 0..self.rng.range(1..=4) {
            match self.rng.below(5) {
                0 => self.op("CLI", Not),
                1 => self.op("SEI", Not),
                2 => {
                    let value = self.rng.byte();
                    self.op("LDA", Imm(value));
                    self.op("PHA", Not);
                    self.op("PLP", Not);
                }
                3 => {
                    // Return to the next instruction with new flags.
                    let next = self.label();
                    self.op("LDA", High(next));
                    self.op("PHA", Not);
                    self.op("LDA", Low(next));
                    self.op("PHA", Not);
                    let value = self.rng.byte() & 0xfb;
                    self.op("LDA", Imm(value));
                    self.op("PHA", Not);
                    self.op("RTI", Not);
                    self.place(next);
                }
                _ => {
                    self.op("CLI", Not);
                    let name = self.rng.pick(&["SEI", "INX", "PHP"]);
                    self.op(name, Not);
                }
            }
            for _ in 0..self.rng.below(3) {
                let name = self.rng.pick(&["INX", "INY", "NOP"]);
                self.op(name, Not);
            }
        }
        self.op("TXA", Not);
        self.observe();
    }

    pub fn software_interrupt(&mut self) {
        self.op("BRK", Not);
        // BRK skips a byte. An interrupt that replaces it does not.
        let name = self.rng.pick(&["INX", "INY", "NOP"]);
        self.op(name, Not);
    }

    /// Toggling the enable bit during blanking makes another edge.
    pub fn retrigger_nmi(&mut self) {
        let count = self.rng.range(1..=60) as u8;
        let ctrl = self.env.ctrl;
        self.repeat(count, |w| {
            w.op("LDA", Imm(ctrl & 0x7f));
            w.op("STA", Abs(0x2000));
            for _ in 0..w.rng.below(3) {
                w.filler();
            }
            w.op("LDA", Imm(ctrl | 0x80));
            w.op("STA", Abs(0x2000));
        });
    }

    /// A tight loop. Events from every device land on all of its cycles.
    pub fn storm(&mut self) {
        let count = self.rng.range(8..=255) as u8;
        self.repeat(count, |w| {
            for _ in 0..w.rng.range(1..=4) {
                w.atom();
            }
        });
    }

    pub fn atom(&mut self) {
        match self.rng.below(15) {
            0 | 1 => {
                let address = self.device();
                self.op("LDA", Abs(address));
                self.observe();
            }
            2 => {
                let address = self.device();
                self.load(address);
                self.observe();
            }
            3 => {
                let address = self.device();
                let value = match address {
                    0x2000..=0x3fff if address & 7 == 0 => self.ctrl(),
                    0x2000..=0x3fff if address & 7 == 1 => self.mask(),
                    _ => self.sound_value(address),
                };
                self.store(address, value);
            }
            4 => {
                let name = self.rng.pick(&["CLI", "SEI"]);
                self.op(name, Not);
            }
            5 => {
                self.op("CLI", Not);
                self.op("SEI", Not);
            }
            6 => {
                self.op("PHP", Not);
                self.op("CLI", Not);
                self.op("PLP", Not);
            }
            7 => self.software_interrupt(),
            8 => self.branches(),
            9 => {
                // A stall changes the byte these stores write.
                let name = self.rng.pick(&["shx", "ahx"]);
                self.op("LDX", Imm(0xff));
                let value = self.rng.byte();
                self.op("LDY", Imm(value));
                let base = 0x0600 + self.rng.below(0x40) as u16;
                self.op(name, AbsY(base));
                self.op("LDA", AbsY(base));
                self.observe();
            }
            10 => {
                let name = self.rng.pick(&["BIT", "LDA"]);
                let status = self.ppu(2);
                self.op(name, Abs(status));
                self.observe_flags();
            }
            11 => {
                let modes = [0x40, 0xc0, 0, 0x80];
                let mode = self.rng.pick(&modes[..if self.env.silent { 2 } else { 4 }]);
                self.store(0x4017, mode);
            }
            12 => self.subroutine(),
            _ => self.compute(false),
        }
    }
}
