//! The reset routine and both interrupt handlers around the random code.
use super::{
    asm::{Arg::*, Section},
    board::Mapper,
    gadgets::{IRQS, NMIS, SKIP, Writer},
    tables::{NAMES, PALETTE, SPRITES, TILES, ZERO_PAGE},
};

impl Writer<'_> {
    fn save(&mut self) {
        for name in ["PHA", "TXA", "PHA", "TYA", "PHA"] {
            self.op(name, Not);
        }
    }

    pub fn leave(&mut self, saved: bool) {
        if saved {
            for name in ["PLA", "TAY", "PLA", "TAX", "PLA"] {
                self.op(name, Not);
            }
        }
        self.op("RTI", Not);
    }

    /// Count the interrupt. If the program waits on a JMP to itself, move the
    /// return address past the three bytes of that loop.
    pub fn enter_nmi(&mut self, save: bool) {
        if save {
            self.save();
        }
        self.op("INC", Zp(NMIS));
        let done = self.label();
        self.op("LDA", Zp(SKIP));
        self.op("BEQ", To(done));
        self.op("DEC", Zp(SKIP));
        self.op("TSX", Not);
        let pc = if save { 0x0105 } else { 0x0102 };
        self.op("LDA", AbsX(pc));
        self.op("CLC", Not);
        self.op("ADC", Imm(3));
        self.op("STA", AbsX(pc));
        self.op("BCC", To(done));
        self.op("INC", AbsX(pc + 1));
        self.place(done);
    }

    /// Count the interrupt and quiet its source in most programs. In the rest
    /// the line stays high and the handler runs again after one instruction.
    pub fn enter_irq(&mut self, save: bool) {
        if save {
            self.save();
        }
        self.op("INC", Zp(IRQS));
        let style = self.rng.below(8);
        if style != 0 {
            self.op("LDA", Abs(0x4015));
        }
        if style > 1 {
            let channels = self.rng.pick(&[0x0f, 0x0f, 0x1f, 0]);
            self.op("LDA", Imm(channels));
            self.op("STA", Abs(0x4015));
        }
        if self.env.board.mapper == Mapper::Mmc3 && style > 0 {
            self.acknowledge();
        }
    }

    fn copy_page(&mut self, from: u16, to: u16) {
        self.op("LDX", Imm(0));
        let top = self.here();
        self.op("LDA", AbsX(from));
        self.op("STA", AbsX(to));
        self.op("INX", Not);
        self.op("BNE", To(top));
    }

    pub fn boot(&mut self, routines: &[Section]) {
        let half = self.env.half;
        if !self.rng.one_in(4) {
            self.op("SEI", Not);
        }
        let decimal = self.rng.pick(&["CLD", "CLD", "SED"]);
        self.op(decimal, Not);
        let sp = self.rng.pick(&[0xff, 0xff, 0xfd, 1, 0, 0x80]);
        self.op("LDX", Imm(sp));
        self.op("TXS", Not);
        let modes = [Some(0x40), Some(0xc0), Some(0x40), Some(0), None];
        let mode = self.rng.pick(&modes[..if self.env.silent { 2 } else { 5 }]);
        if let Some(mode) = mode {
            self.op("LDA", Imm(mode));
            self.op("STA", Abs(0x4017));
        }
        if self.env.board.mapper == Mapper::Mmc3 {
            self.wake_mmc3();
        }
        self.copy_page(half + ZERO_PAGE, 0);
        self.copy_page(half + SPRITES, 0x0200);
        for routine in routines {
            self.copy_page(routine.origin, routine.runs_at);
        }
        self.warm_up();
        self.fill_video();
        if !self.rng.one_in(4) {
            self.op("LDA", Imm(2));
            self.op("STA", Abs(0x4014));
        }
        if !self.env.silent && self.rng.one_in(2) {
            self.start_voices();
        }
        let ctrl = self.env.ctrl | self.rng.pick(&[0x80, 0x80, 0x80, 0]);
        let mask = self.env.mask;
        for (register, value) in [(0x2005, 0), (0x2005, 0), (0x2000, ctrl), (0x2001, mask)] {
            self.op("LDA", Imm(value));
            self.op("STA", Abs(register));
        }
        if self.rng.one_in(2) {
            self.op("CLI", Not);
        }
    }

    /// The PPU ignores most writes until the end of its first picture.
    fn warm_up(&mut self) {
        let waits = self.rng.pick(&[2, 2, 1, 0]);
        for _ in 0..waits {
            let top = self.here();
            self.op("BIT", Abs(0x2002));
            self.op("BPL", To(top));
        }
        if waits == 1 {
            self.op("LDY", Imm(2));
            let top = self.here();
            self.spin(0);
            self.op("DEY", Not);
            self.op("BNE", To(top));
        }
    }

    fn fill(&mut self, address: u16, table: u16, pages: u16) {
        self.seek(address);
        for page in 0..pages {
            self.op("LDX", Imm(0));
            let top = self.here();
            self.op("LDA", AbsX(self.env.half + table + page * 0x100));
            self.op("STA", Abs(0x2007));
            self.op("INX", Not);
            self.op("BNE", To(top));
        }
    }

    fn fill_video(&mut self) {
        self.fill(0x3f00, PALETTE, 1);
        // A page in each nametable shows a change of the mirroring.
        for table in 0..self.rng.range(1..=4) as u16 {
            let page = self.rng.below(4) as u16;
            self.fill(0x2000 + table * 0x400 + page * 0x100, NAMES, 1);
        }
        if self.env.board.pattern_ram {
            let pages = self.rng.range(1..=4) as u16;
            let table = self.rng.pick(&[0, 0x1000]);
            self.fill(table, TILES, pages);
        }
    }
}
