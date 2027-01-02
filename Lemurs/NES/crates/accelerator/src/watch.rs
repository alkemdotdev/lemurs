//! Notes about a run, for tools that ask whether an image names the right
//! board. Taking notes changes nothing that the program can see.
use crate::{
    Machine, Options,
    board::{Board, Message},
};
use std::collections::BTreeMap;

/// The writes of a program to one address of the cartridge.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Target {
    pub times: u32,
    /// Writes of the byte that the ROM holds at the same address. Programs for
    /// boards with bus conflicts do this on purpose.
    pub same_as_rom: u32,
    /// One bit for each value.
    values: [u64; 4],
}

impl Target {
    /// An address that a tool found in the code, without a run.
    pub fn found(times: u32) -> Self {
        Self {
            times,
            ..Self::default()
        }
    }

    pub fn values(&self) -> impl Iterator<Item = u8> + '_ {
        (0..=255u8).filter(|&v| self.values[usize::from(v >> 6)] >> (v & 63) & 1 != 0)
    }
}

/// What a watched machine has noted since [`Machine::watch`].
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Notes {
    /// CPU writes from $4020 up that no RAM took.
    pub writes: BTreeMap<u16, Target>,
    /// Reads where nothing answered: $4020 to $5FFF, $6000 to $7FFF and above.
    pub open_reads: [u32; 3],
    /// Instructions that the CPU fetched where no memory answers.
    pub wild_steps: u32,
    /// BRK instructions.
    pub breaks: u32,
    /// Times that a window moved to a bank past the end of the program ROM, and
    /// of pattern memory.
    pub past_program: u32,
    pub past_patterns: u32,
    /// The first byte after the furthest pattern bank.
    pub patterns_end: u32,
    /// Program writes to pattern memory, and those that met a ROM.
    pub pattern_writes: u32,
    pub pattern_writes_lost: u32,
    /// Writes to $2007 while the chip drew a line. A PAL program that needs its
    /// longer pause between pictures does this on an NTSC console.
    pub late_video_writes: u32,
}

impl Notes {
    pub(crate) fn write(&mut self, address: u16, value: u8, rom: u8) {
        let target = self.writes.entry(address).or_default();
        target.times = target.times.saturating_add(1);
        target.same_as_rom = target.same_as_rom.saturating_add(u32::from(value == rom));
        target.values[usize::from(value >> 6)] |= 1 << (value & 63);
    }
}

impl Machine {
    /// Start to take notes.
    pub fn watch(&mut self) {
        self.bus.ppu.board.watch();
    }

    pub fn notes(&self) -> Option<&Notes> {
        self.bus.ppu.board.notes.as_deref()
    }

    /// Fill the name tables, which hold no known value at power-on. Two runs
    /// with different bytes show which part of a picture the program never drew.
    pub fn fill_name_tables(&mut self, value: u8) {
        self.bus.ppu.board.fill_name_tables(value);
    }

    /// Invert one page of name table RAM. Picture by picture, this shows which
    /// pages are on the screen.
    pub fn disturb_name_table(&mut self, page: usize) {
        self.bus.ppu.board.disturb_name_table(page);
    }

    /// Note an instruction that the precise executor is about to run.
    pub(crate) fn note_step(pc: u16, board: &mut Board) {
        let kind = match pc {
            0..0x2000 => None,
            0x2000..0x4020 => Some(None),
            _ => Some(board.mapped_byte(pc)),
        };
        if let (Some(kind), Some(notes)) = (kind, &mut board.notes) {
            match kind {
                None => notes.wild_steps = notes.wild_steps.saturating_add(1),
                Some(0) => notes.breaks = notes.breaks.saturating_add(1),
                Some(_) => {}
            }
        }
    }
}

/// A board on its own, without a console, that answers single writes.
#[derive(Clone)]
pub struct Bench(Board);

/// What one write changed on a board. Two addresses with equal effects select
/// the same register.
#[derive(Clone, Debug, Default, PartialEq, Eq, Hash)]
pub struct Effect {
    /// The registers that changed, and their new values.
    pub registers: Vec<(u8, u32)>,
    /// The last thing that the board told another chip.
    pub message: Option<Message>,
    /// The board wrote a memory chip itself.
    pub stored: bool,
}

impl Effect {
    /// The write did nothing, as far as this state and value can show.
    pub fn is_nothing(&self) -> bool {
        *self == Self::default()
    }
}

impl Bench {
    /// Put an image on the bench. Its ROM can hold anything.
    pub fn new(image: &[u8]) -> Result<Self, String> {
        Board::load(image, &Options::default()).map(Self)
    }

    /// What a write would change.
    pub fn effect(&mut self, address: u16, value: u8) -> Effect {
        self.0.effect(address, value)
    }

    /// Write a byte. Cycles count the time since power-on.
    pub fn write(&mut self, address: u16, value: u8, cycle: u64) {
        self.0.cpu_write_at(address, value, cycle);
    }
}
