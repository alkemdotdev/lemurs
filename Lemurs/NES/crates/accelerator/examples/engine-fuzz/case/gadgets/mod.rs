//! Program fragments. Each one aims at a rule that a faster engine could
//! break: when an interrupt is noticed, which dot sees a register write, what
//! a stalled read repeats, or which byte stays on a floating bus.
mod cpu;
mod interrupts;
mod mapper;
mod ports;
mod sound;
mod video;

use super::{
    asm::{Arg, Arg::*, Label, Line},
    board::{Board, Mapper},
    rng::Rng,
};

// Zero page shared by every program. Four digests record what it saw.
const DIGEST: u8 = 0x00;
const LOG: u8 = 0x04;
pub const NMIS: u8 = 0x05;
pub const IRQS: u8 = 0x06;
pub const SKIP: u8 = 0x07;
const SAVED: u8 = 0x08;
const SCRATCH: u8 = 0x20;
const POINTER: u8 = 0xf0;

type Gadget = fn(&mut Writer);

/// A fragment with its usual weight in ordinary code and in handlers.
type Row = (Gadget, usize, usize);

const CPU: &[Row] = &[
    (|w| w.delay(), 6, 6),
    (|w| w.crunch(), 3, 1),
    (|w| w.arithmetic(), 4, 3),
    (|w| w.undocumented(), 3, 2),
    (|w| w.branches(), 2, 2),
    (|w| w.jump_indirect(), 1, 1),
    (|w| w.stack(), 2, 1),
    (|w| w.subroutine(), 2, 2),
    (|w| w.ram_routine(), 3, 2),
    (|w| w.call_bank(), 1, 1),
    (|w| w.garbage(), 1, 0),
    (|w| w.jam(), 1, 0),
];

const INTERRUPTS: &[Row] = &[
    (|w| w.wait_for_interrupt(), 5, 0),
    (|w| w.jump_to_self(), 2, 0),
    (|w| w.storm(), 6, 1),
    (|w| w.interrupt_mask(), 3, 1),
    (|w| w.software_interrupt(), 2, 1),
    (|w| w.retrigger_nmi(), 2, 1),
];

const VIDEO: &[Row] = &[
    (|w| w.poll_status(), 5, 3),
    (|w| w.ppu_write(), 5, 5),
    (|w| w.ppu_read(), 3, 2),
    (|w| w.split(), 4, 8),
    (|w| w.raster(), 5, 3),
    (|w| w.race_beam(), 5, 0),
    (|w| w.blank_and_restore(), 3, 2),
    (|w| w.sprite_dma(), 5, 10),
    (|w| w.sprite_port(), 3, 2),
    (|w| w.move_sprites(), 2, 2),
    (|w| w.upload(), 4, 4),
    (|w| w.download(), 2, 1),
];

const SOUND: &[Row] = &[
    (|w| w.sound(), 5, 5),
    (|w| w.sample(), 4, 4),
    (|w| w.stop_sample(), 2, 1),
    (|w| w.end_sample(), 2, 0),
    (|w| w.sequencer(), 3, 2),
    (|w| w.sound_status(), 3, 2),
    (|w| w.time_length(), 3, 1),
    (|w| w.race_sequencer(), 4, 0),
];

const PORTS: &[Row] = &[
    (|w| w.controllers(), 4, 6),
    (|w| w.modify_register(), 3, 2),
    (|w| w.open_bus(), 3, 2),
    (|w| w.watch_ppu_bus_fade(), 1, 0),
    (|w| w.run_from_ppu(), 1, 1),
    (|w| w.run_open_bus(), 1, 0),
];

const CNROM: &[Row] = &[(|w| w.map_patterns(), 12, 12)];

const MMC3: &[Row] = &[
    (|w| w.map_patterns(), 8, 12),
    (|w| w.switch_program(), 6, 4),
    (|w| w.count_scanlines(), 10, 12),
    (|w| w.move_address_pin(), 4, 1),
    (|w| w.rewire(), 3, 2),
];

/// The fragments that one cartridge uses.
pub struct Menu {
    gadgets: Vec<Gadget>,
    weights: Vec<usize>,
}

impl Menu {
    /// One menu for ordinary code and one for handlers. Some cartridges leave
    /// a whole chip alone, so the fast paths for an idle chip get their turn.
    pub fn pair(rng: &mut Rng, mapper: Mapper, silent: bool) -> [Self; 2] {
        let mut rows = [CPU, INTERRUPTS].concat();
        if !silent {
            rows.extend(SOUND);
        }
        for topic in [VIDEO, PORTS] {
            if !rng.one_in(8) {
                rows.extend(topic);
            }
        }
        rows.extend(match mapper {
            Mapper::Nrom => &[],
            Mapper::Cnrom => CNROM,
            Mapper::Mmc3 | Mapper::Mmc6 => MMC3,
        });
        let ordinary = rows.iter().map(|row| (row.0, row.1));
        let handlers = rows.iter().map(|row| (row.0, row.2));
        [
            Self::new(rng, ordinary.unzip()),
            Self::new(rng, handlers.unzip()),
        ]
    }

    /// Keep about half of the fragments and often favor one. Any two rules
    /// then meet in some cases without every rule crowding every case.
    fn new(rng: &mut Rng, (gadgets, usual): (Vec<Gadget>, Vec<usize>)) -> Self {
        let mut weights: Vec<_> = usual
            .iter()
            .map(|w| w * rng.pick(&[0, 0, 0, 1, 1, 2, 4]))
            .collect();
        if rng.one_in(2) || weights.iter().all(|&w| w == 0) {
            weights[rng.weighted(&usual)] += weights.iter().sum::<usize>() + 1;
        }
        Self { gadgets, weights }
    }
}

/// Choices that hold for a whole cartridge.
pub struct Env {
    pub board: Board,
    /// $8000 or $C000, the half of program memory with the tables and code.
    pub half: u16,
    pub ctrl: u8,
    pub mask: u8,
    /// The usual values of the two MMC3 bits that swap memory windows.
    pub window: u8,
    /// Leave the sound chip alone but for one note.
    pub silent: bool,
    pub main: Menu,
    pub handlers: Menu,
    /// Code in RAM.
    pub routines: Vec<u16>,
    pub subroutines: Vec<Label>,
}

pub struct Writer<'a> {
    pub rng: &'a mut Rng,
    pub env: &'a Env,
    pub lines: Vec<Line>,
    pub labels: &'a mut u16,
    /// The next free loop counter in zero page.
    pub counter: u8,
    /// Only the main loop may wait forever. Handlers and routines must return.
    pub waits: bool,
}

impl Writer<'_> {
    pub fn op(&mut self, name: &str, arg: Arg) {
        self.lines.push(Line::new(name, arg));
    }

    pub fn label(&mut self) -> Label {
        *self.labels += 1;
        Label(*self.labels)
    }

    pub fn place(&mut self, label: Label) {
        self.lines.push(Line::Label(label));
    }

    pub fn here(&mut self) -> Label {
        let label = self.label();
        self.place(label);
        label
    }

    pub fn size(&self) -> u16 {
        self.lines.iter().map(Line::size).sum()
    }

    /// One fragment chosen with the cartridge's weights.
    pub fn gadget(&mut self) {
        let menu = if self.waits {
            &self.env.main
        } else {
            &self.env.handlers
        };
        menu.gadgets[self.rng.weighted(&menu.weights)](self);
    }

    fn repeat(&mut self, count: u8, body: impl FnOnce(&mut Self)) {
        let cell = self.counter;
        self.counter += 1;
        self.op("LDA", Imm(count));
        self.op("STA", Zp(cell));
        let top = self.here();
        let start = self.size();
        body(self);
        self.op("DEC", Zp(cell));
        if self.size() - start < 120 {
            self.op("BNE", To(top));
        } else {
            // Too far for a branch.
            let out = self.label();
            self.op("BEQ", To(out));
            self.op("JMP", To(top));
            self.place(out);
        }
        self.counter = cell;
    }

    /// Fold A into a digest in RAM. Any difference survives to the frame end.
    pub fn observe(&mut self) {
        let cell = Zp(DIGEST + self.rng.below(4) as u8);
        if self.rng.one_in(6) {
            self.op("LDX", Zp(LOG));
            self.op("STA", AbsX(0x0300));
            self.op("INC", Zp(LOG));
        }
        self.op("EOR", cell);
        self.op("ASL", Not);
        self.op("ADC", Imm(0xa3));
        self.op("STA", cell);
    }

    fn observe_flags(&mut self) {
        self.op("PHP", Not);
        self.op("PLA", Not);
        self.observe();
    }

    fn pointer(&mut self, address: u16) {
        let [low, high] = address.to_le_bytes();
        self.op("LDA", Imm(low));
        self.op("STA", Zp(POINTER));
        self.op("LDA", Imm(high));
        self.op("STA", Zp(POINTER + 1));
    }

    /// Store through any form that reaches the address. Indexed forms read
    /// first, and a page crossing sends that read to a different address.
    fn store(&mut self, address: u16, value: u8) {
        let index = self.rng.byte();
        let base = address.wrapping_sub(index.into());
        match self.rng.below(10) {
            0 => {
                self.op("LDX", Imm(value));
                self.op("STX", Abs(address));
            }
            1 => {
                self.op("LDY", Imm(value));
                self.op("STY", Abs(address));
            }
            2 => {
                self.op("LDX", Imm(index));
                self.op("LDA", Imm(value));
                self.op("STA", AbsX(base));
            }
            3 => {
                self.op("LDY", Imm(index));
                self.op("LDA", Imm(value));
                self.op("STA", AbsY(base));
            }
            4 => {
                self.pointer(base);
                self.op("LDY", Imm(index));
                self.op("LDA", Imm(value));
                self.op("STA", IndY(POINTER));
            }
            5 => {
                self.op("LDA", Imm(value));
                self.op("LDX", Imm(0xff));
                self.op("sax", Abs(address));
            }
            _ => {
                self.op("LDA", Imm(value));
                self.op("STA", Abs(address));
            }
        }
    }

    /// Load A from an address through any form that reaches it.
    fn load(&mut self, address: u16) {
        let index = self.rng.byte();
        let base = address.wrapping_sub(index.into());
        match self.rng.below(12) {
            0 => {
                self.op("LDX", Abs(address));
                self.op("TXA", Not);
            }
            1 => {
                self.op("LDY", Abs(address));
                self.op("TYA", Not);
            }
            2 => {
                self.op("LDX", Imm(index));
                self.op("LDA", AbsX(base));
            }
            3 => {
                self.op("LDY", Imm(index));
                self.op("LDA", AbsY(base));
            }
            4 => {
                self.pointer(base);
                self.op("LDY", Imm(index));
                self.op("LDA", IndY(POINTER));
            }
            5 => {
                self.pointer(address);
                self.op("LDX", Imm(index));
                self.op("LDA", IndX(POINTER.wrapping_sub(index)));
            }
            6 => self.op("lax", Abs(address)),
            7 => {
                let name = self.rng.pick(&["EOR", "ADC", "ORA", "SBC"]);
                self.op(name, Abs(address));
            }
            _ => self.op("LDA", Abs(address)),
        }
    }
}
