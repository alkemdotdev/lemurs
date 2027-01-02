//! A random but purposeful cartridge and the script of pictures to play.
//! The release fuzzer, the shadow test inside the crate and the Lean check
//! all build their programs here, so a seed names the same case everywhere.
pub mod asm;
pub mod board;
mod boot;
mod gadgets;
pub mod rng;
mod tables;

use super::{Machine, Mmc3Chip, Options, Output, Phase, Region, Startup};
use asm::{Arg, Label, Line, Section, Symbols};
use board::{Board, Loader, Mapper};
use gadgets::{Env, Menu, Writer};
use rng::Rng;

const NMI: Label = Label(0);
const RESET: Label = Label(1);
const IRQ: Label = Label(2);
const MAIN: Label = Label(3);

/// The unit in which MMC3 switches program memory.
const BANK: usize = 0x2000;

/// Settings that hold for every seed of a run.
#[derive(Clone, Copy, Debug)]
pub struct Plan {
    /// Pictures per case.
    pub frames: usize,
    /// Produce PCM in every case. About half of them do so anyway.
    pub sound: bool,
    /// Use one board family.
    pub mapper: Option<Mapper>,
    /// The console that every case asks for. A seed keeps its program.
    pub region: Region,
    /// Replace the usual startup of that console.
    pub startup: Option<Startup>,
}

/// One picture. A reset happens before the picture starts.
#[derive(Clone, Copy, Debug)]
pub struct Step {
    pub reset: bool,
    pub pads: [u8; 2],
    pub output: Output,
}

/// What the console does before the program runs.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct PowerOn {
    pub startup: Option<Startup>,
    pub phase: Option<Phase>,
}

/// A cartridge image and the pictures to play on it.
pub struct Script {
    pub rom: Vec<u8>,
    pub loader: Loader,
    pub power: PowerOn,
    pub steps: Vec<Step>,
}

impl Script {
    pub fn load(&self, event_driven: bool) -> Result<Machine, String> {
        self.loader.load(&self.rom, self.power, event_driven)
    }
}

#[derive(Clone)]
pub struct Case {
    pub board: Board,
    pub loader: Loader,
    pub power: PowerOn,
    /// Tables and filler. Code and vectors go on top.
    pub program: Vec<u8>,
    /// Empty on a board with pattern RAM.
    pub patterns: Vec<u8>,
    /// 512 bytes that some boards find at $7000.
    pub trainer: Vec<u8>,
    pub sections: Vec<Section>,
    pub steps: Vec<Step>,
}

/// Half of the cases start like FCEUX.
pub fn phase(rng: &mut Rng) -> Option<Phase> {
    rng.one_in(2).then(|| rng.pick(&Phase::ALL))
}

impl Case {
    pub fn new(seed: u64, plan: &Plan) -> Self {
        let rng = &mut Rng::new(seed);
        let board = Board::new(rng, plan.mapper, plan.region);
        let loader = board.loader(rng, plan.sound);
        let half = match board.mapper {
            Mapper::Mmc3 | Mapper::Mmc6 => 0xc000,
            _ => rng.pick(&[0x8000, 0xc000]),
        };
        let mut program = tables::filler(rng, board.program);
        tables::write(rng, &mut program[board.program_offset(half)..][..BANK]);
        let patterns = if board.pattern_ram { 0 } else { board.pattern };
        Self {
            program,
            patterns: tables::patterns(rng, patterns),
            trainer: rng.bytes(if board.trainer { 512 } else { 0 }),
            sections: code(rng, &board, half),
            steps: script(rng, plan.frames, loader),
            board,
            loader,
            power: PowerOn {
                startup: plan.startup,
                phase: phase(rng),
            },
        }
    }

    pub fn script(&self) -> Script {
        Script {
            rom: self.rom(),
            loader: self.loader,
            power: self.power,
            steps: self.steps.clone(),
        }
    }

    pub fn symbols(&self) -> Symbols {
        let mut symbols = Symbols::new();
        for section in &self.sections {
            section.define(&mut symbols);
        }
        symbols
    }

    /// The whole cartridge image.
    pub fn rom(&self) -> Vec<u8> {
        let symbols = self.symbols();
        let mut program = self.program.clone();
        let size = program.len();
        let mut put = |at: usize, bytes: &[u8]| {
            for (i, byte) in bytes.iter().enumerate() {
                program[(at + i) % size] = *byte;
            }
        };
        for section in &self.sections {
            let at = self.board.program_offset(section.origin);
            if section.every_bank {
                for bank in 0..self.board.program / BANK {
                    let code = section.assemble(&symbols, bank as u8);
                    put(bank * BANK + at % BANK, &code);
                }
            } else {
                put(at, &section.assemble(&symbols, 0));
            }
        }
        for (vector, label) in [(0xfffa, NMI), (0xfffc, RESET), (0xfffe, IRQ)] {
            let at = self.board.program_offset(vector);
            put(at, &symbols[&label].to_le_bytes());
        }
        [
            &self.board.header(),
            &self.trainer,
            &program,
            &self.patterns,
        ]
        .map(Vec::as_slice)
        .concat()
    }

    /// Instructions that do something, and waits.
    pub fn instructions(&self) -> [usize; 2] {
        let mut counts = [0; 2];
        for line in self.sections.iter().flat_map(|s| &s.lines) {
            if line.size() > 0 {
                counts[usize::from(line.is_wait())] += 1;
            }
        }
        counts
    }
}

/// Collects code sections that share one set of labels.
struct Code<'a> {
    rng: &'a mut Rng,
    env: Env,
    labels: u16,
    sections: Vec<Section>,
}

impl Code<'_> {
    /// Loop counters start at a different cell in each kind of code, so an
    /// interrupt cannot lengthen the loop it lands in.
    fn section(
        &mut self,
        name: &'static str,
        counter: u8,
        entry: Label,
        body: impl FnOnce(&mut Writer),
    ) -> &mut Section {
        let mut writer = Writer {
            rng: self.rng,
            env: &self.env,
            lines: vec![Line::Label(entry)],
            labels: &mut self.labels,
            counter,
            waits: name == "main",
        };
        body(&mut writer);
        let lines = writer.lines;
        self.sections.push(Section {
            name,
            origin: 0,
            runs_at: 0,
            every_bank: false,
            lines,
        });
        self.sections.last_mut().unwrap()
    }

    fn new_label(&mut self) -> Label {
        self.labels += 1;
        Label(self.labels)
    }

    /// Code that runs from RAM, sometimes rewriting itself.
    fn ram_routines(&mut self) {
        for (i, runs_at) in [0x0400, 0x0500, 0x6100].into_iter().enumerate() {
            if self.rng.one_in(2) || (runs_at >= 0x6000 && !self.env.board.has_open_ram()) {
                continue;
            }
            let entry = self.new_label();
            let origin = self.env.half + tables::ROUTINES + i as u16 * 0x100;
            let section = self.section("RAM routine", 0x14, entry, |w| {
                for _ in 0..w.rng.range(1..=3) {
                    if w.rng.one_in(2) {
                        w.mutate();
                    }
                    w.gadget();
                }
                w.op("RTS", Arg::Not);
            });
            section.origin = origin;
            section.runs_at = runs_at;
            if section.size() > 0x100 {
                self.sections.pop();
            } else {
                self.env.routines.push(runs_at);
            }
        }
    }

    fn subroutines(&mut self) {
        for _ in 0..self.rng.below(4) {
            let entry = self.new_label();
            self.section("subroutine", 0x14, entry, |w| {
                for _ in 0..w.rng.range(1..=3) {
                    w.gadget();
                }
                w.op("RTS", Arg::Not);
            });
            // Only code written after this can call it, so calls never recurse.
            self.env.subroutines.push(entry);
        }
    }

    /// All copies hold the same instructions, so a routine survives a switch
    /// of the bank that it runs from. Its constants tell the banks apart.
    fn banked_routines(&mut self) {
        for offset in [tables::BANKED, tables::CROSSING] {
            let entry = self.new_label();
            let section = self.section("banked routine", 0x14, entry, |w| {
                let long = offset == tables::BANKED;
                for _ in 0..w.rng.range(1..=if long { 3 } else { 1 }) {
                    if long {
                        w.map_program();
                    }
                    let tag = w.rng.byte();
                    w.op("LDA", Arg::Bank(tag));
                    w.observe();
                }
                w.op("RTS", Arg::Not);
            });
            section.origin = 0x8000 + offset;
            section.runs_at = section.origin;
            section.every_bank = true;
        }
    }

    /// Many games do their work in the NMI handler and idle in the main loop.
    fn main_loop(&mut self) {
        let idle = self.rng.one_in(3);
        let length = self.rng.range(if idle { 0..=6 } else { 6..=60 });
        self.section("main", 0x10, MAIN, |w| {
            for _ in 0..length {
                w.gadget();
                if w.size() > 0x1000 {
                    break;
                }
            }
            if w.env.silent {
                w.break_silence();
            }
            if idle {
                w.wait_for_interrupt();
            }
            w.op("JMP", Arg::To(MAIN));
        });
    }

    fn handlers(&mut self) {
        let length = self.rng.pick(&[0, 1, 2, 3, 5, 8]);
        let save = !self.rng.one_in(6);
        self.section("NMI", 0x18, NMI, |w| {
            w.enter_nmi(save);
            for _ in 0..length {
                w.gadget();
            }
            w.leave(save);
        });
        // On MMC3 this handler splits the screen.
        let length = match self.env.board.mapper {
            Mapper::Mmc3 | Mapper::Mmc6 => self.rng.pick(&[0, 1, 1, 2, 3]),
            _ => self.rng.pick(&[0, 0, 0, 1, 2, 3]),
        };
        let save = !self.rng.one_in(6);
        self.section("IRQ", 0x1c, IRQ, |w| {
            w.enter_irq(save);
            for _ in 0..length {
                w.gadget();
            }
            w.leave(save);
        });
    }

    /// Random gaps bring every branch and table read near a page edge in some
    /// case.
    fn place(&mut self) {
        let start = self.env.half + tables::CODE;
        let end = self.env.half + tables::CODE_END;
        let mut cursor = start + self.rng.below(0x100) as u16;
        for section in self.sections.iter_mut().filter(|s| s.origin == 0) {
            section.origin = cursor;
            section.runs_at = cursor;
            cursor += section.size() + self.rng.below(0x40) as u16;
        }
        assert!(cursor <= end, "the program is too long");
    }
}

fn code(rng: &mut Rng, board: &Board, half: u16) -> Vec<Section> {
    let silent = rng.one_in(4);
    let [main, handlers] = Menu::pair(rng, board.mapper, silent);
    let env = Env {
        board: board.clone(),
        half,
        ctrl: rng.byte() & 0x3b,
        mask: rng.pick(&[
            0x1e, 0x1e, 0x1e, 0x18, 0x1a, 0x1c, 0x0a, 0x08, 0x10, 0x14, 0xff,
        ]),
        window: rng.pick(&[0, 0, 0x40, 0x80, 0xc0]),
        silent,
        main,
        handlers,
        routines: vec![],
        subroutines: vec![],
    };
    let mut code = Code {
        rng,
        env,
        labels: MAIN.0,
        sections: vec![],
    };
    code.ram_routines();
    let copied = code.sections.clone();
    code.subroutines();
    code.banked_routines();
    code.main_loop();
    code.handlers();
    code.section("reset", 0x10, RESET, |w| {
        w.boot(&copied);
        w.op("JMP", Arg::To(MAIN));
    });
    code.place();
    code.sections
}

fn script(rng: &mut Rng, frames: usize, loader: Loader) -> Vec<Step> {
    let style = rng.below(5);
    let resets = rng.one_in(4);
    let mut pads = [0; 2];
    let mut step = |i| {
        if rng.one_in(3) {
            pads = [rng.byte(), rng.byte()];
        }
        if loader == Loader::OnePad {
            pads[1] = 0;
        }
        let choice = match style {
            0 | 1 => style,
            _ => rng.below(3),
        };
        let output = match choice {
            0 => Output::Full,
            1 => Output::State,
            _ => {
                let row = rng.below(240);
                let first = rng.pick(&[0, 1, row, row, 239]);
                let height = rng.pick(&[1, 24, 240]).min(240 - first);
                Output::Rows {
                    first: first as u16,
                    end: (first + height) as u16,
                }
            }
        };
        Step {
            reset: resets && i > 0 && rng.one_in(12),
            pads,
            output,
        }
    };
    (0..frames).map(&mut step).collect()
}
