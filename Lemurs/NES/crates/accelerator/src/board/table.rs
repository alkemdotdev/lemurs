//! Every board as Lean describes it. `nes-codegen` prints one set of small
//! functions for each entry of `Boards.all`. This module gives them their
//! vocabulary and mirrors `Boards/State.lean`.
use super::parts::{Part, Parts};
use crate::startup::Startup;
use crate::state::{State, Tape};

/// The registers of a board, in the order of its description.
pub(super) type Registers = [u32; REGISTERS];

/// Wires that the image header fixes.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct Pins {
    pub(crate) vertical: bool,
    pub(crate) four_screen: bool,
    pub(crate) battery: bool,
    pub(crate) chr_rom: bool,
    pub(crate) trainer: bool,
    /// Switches or solder pads.
    pub(crate) switches: u32,
    /// A Vs. System. Its own RAM backs four name tables whatever the board asks
    /// for, and its panel shares the controller ports.
    pub(crate) arcade: bool,
    /// The first player holds the stick behind $4017.
    pub(crate) crossed: bool,
}

/// The chips that a map can name. Zero means that nothing answers.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u32)]
pub(super) enum Memory {
    Prg = 1,
    Work = 2,
    /// The pattern ROM, or the pattern RAM of a board without one.
    Chr = 3,
    ChrRam = 4,
    Names = 5,
    Inner = 6,
    Disk = 7,
}

/// Registers, wires and chip sizes. They fit in a copy that runs ahead.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) struct Core {
    pub(super) r: Registers,
    pub(super) pins: Pins,
    /// The image fills RAM, so the program and the patterns accept writes.
    soft: bool,
    sizes: [u32; 8],
}

impl Core {
    pub(super) fn new(pins: Pins, soft: bool, chips: &Chips) -> Self {
        let sizes = std::array::from_fn(|code| chips.bytes[code].len() as u32);
        Self {
            r: [0; REGISTERS],
            pins,
            soft,
            sizes,
        }
    }

    /// Patterns come from the ROM if the board has one.
    fn resolve(&self, memory: Memory) -> Memory {
        if memory == Memory::Chr && !self.pins.chr_rom {
            Memory::ChrRam
        } else {
            memory
        }
    }

    /// The name tables of an arcade console replace those of the board.
    pub(super) fn own_names(&self, map: &mut Map) {
        if self.pins.arcade {
            for page in 0..4 {
                map.ppu(self, 0x2000 + 0x400 * page, 10, Memory::Names, page, true);
            }
        }
    }

    pub(super) fn size(&self, memory: Memory) -> usize {
        self.sizes[memory as usize] as usize
    }

    /// The same registers on a board whose ROM and pattern RAM never end.
    pub(super) fn in_endless_chips(&self) -> Self {
        let mut core = *self;
        for chip in [Memory::Prg, Memory::Chr, Memory::ChrRam] {
            if core.sizes[chip as usize] != 0 {
                core.sizes[chip as usize] = ENDLESS as u32;
            }
        }
        core
    }

    /// How many banks of `2 ^ shift` bytes a chip has, at least one.
    fn banks(&self, memory: Memory, shift: u32) -> u32 {
        let size = self.sizes[self.resolve(memory) as usize];
        size.div_ceil(1 << shift).max(1)
    }

    /// Set a register. Return the maps whose windows depend on a bit that
    /// changed, from a table with those bits for each register.
    #[inline(always)]
    fn set<const N: usize>(&mut self, i: usize, value: u32, moves: &[[u32; 2]; N]) -> u8 {
        let changed = self.r[i] ^ value;
        self.r[i] = value;
        moves.get(i).map_or(0, |&[cpu, ppu]| {
            (u8::from(changed & cpu != 0) * CPU) | (u8::from(changed & ppu != 0) * PPU)
        })
    }
}

/// The memory chips by their number in a map.
#[derive(Clone, Default)]
pub(super) struct Chips {
    pub(super) bytes: [Box<[u8]>; 8],
    /// Counts the writes that changed pattern memory.
    pub(super) chr_version: u64,
    /// Counts the writes that changed program memory, and any other chip.
    pub(super) prg_version: u64,
    pub(super) ram_version: u64,
    /// Counts the changes that a cheat made to program memory.
    pub(super) patches: u64,
    /// The game wrote to the program ROM or the pattern ROM, such as a flash chip.
    pub(super) changed: [bool; 2],
    /// What those ROMs held before, for a state from that time.
    original: [Option<Box<[u8]>>; 2],
}

/// The chips that count as ROM.
const ROMS: [usize; 2] = [Memory::Prg as usize, Memory::Chr as usize];

/// The event-driven CPU writes work RAM without counting. The counts only tell it
/// when to copy windows again.
impl PartialEq for Chips {
    fn eq(&self, other: &Self) -> bool {
        self.bytes == other.bytes
    }
}

impl Chips {
    /// Changes with every write that changed a byte.
    pub(super) fn versions(&self) -> [u64; 3] {
        [self.prg_version, self.chr_version, self.ram_version]
    }

    fn number(&self, memory: Memory) -> usize {
        if memory == Memory::Chr && self.bytes[Memory::Chr as usize].is_empty() {
            Memory::ChrRam as usize
        } else {
            memory as usize
        }
    }

    /// One byte, modulo the size of the chip.
    fn peek(&self, memory: Memory, offset: u32) -> u32 {
        let chip = &self.bytes[self.number(memory)];
        chip.get(offset as usize % chip.len().max(1))
            .map_or(0, |&byte| byte.into())
    }

    fn poke(&mut self, memory: Memory, offset: u32, value: u32) {
        self.write(self.number(memory), offset as usize, value as u8);
    }

    /// Write one byte, modulo the size of the chip, and note what it changed.
    #[inline]
    pub(super) fn write(&mut self, chip: usize, offset: usize, value: u8) {
        let bytes = &mut self.bytes[chip];
        if bytes.is_empty() {
            return;
        }
        let at = offset % bytes.len();
        let old = std::mem::replace(&mut bytes[at], value);
        let changed = u64::from(old != value);
        if chip == Memory::Chr as usize || chip == Memory::ChrRam as usize {
            self.chr_version += changed;
            if changed != 0 && chip == Memory::Chr as usize && !self.changed[1] {
                self.first_change(1, at, old);
            }
        } else if chip == Memory::Prg as usize {
            self.prg_version += changed;
            if changed != 0 && !self.changed[0] {
                self.first_change(0, at, old);
            }
        } else if chip != Memory::Disk as usize {
            // No window shows a disk.
            self.ram_version += changed;
        }
    }

    #[cold]
    fn first_change(&mut self, rom: usize, at: usize, old: u8) {
        let mut original = self.bytes[ROMS[rom]].clone();
        original[at] = old;
        self.original[rom] = Some(original);
        self.changed[rom] = true;
    }

    /// Hold the ROMs that a state does not carry, because the game had not changed them.
    pub(super) fn expect_changed(&mut self, changed: [bool; 2]) {
        for (i, chip) in ROMS.into_iter().enumerate() {
            if changed[i] && !self.changed[i] {
                self.original[i] = Some(self.bytes[chip].clone());
            } else if self.changed[i]
                && !changed[i]
                && let Some(original) = self.original[i].take()
            {
                self.bytes[chip] = original;
            }
        }
        self.changed = changed;
    }

    fn fill(&mut self, memory: Memory, offset: u32, count: u32, value: u32) {
        for i in 0..count {
            self.poke(memory, offset.wrapping_add(i), value);
        }
    }
}

/// A chip, an offset into it and a write enable, packed as in Lean.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(super) struct Slot(pub(super) u32);

impl Slot {
    #[inline(always)]
    pub(super) fn offset(self) -> usize {
        (self.0 & 0xffff_fc00) as usize
    }

    #[inline(always)]
    pub(super) fn chip(self) -> usize {
        (self.0 >> 1 & 7) as usize
    }

    #[inline(always)]
    pub(super) fn writable(self) -> bool {
        self.0 & 1 != 0
    }
}

/// What answers behind each 2 KiB of CPU addresses from $4000, and behind each
/// 1 KiB of PPU addresses. The last four stay zero unless a board answers there
/// on its own.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(super) struct Map {
    pub(super) cpu: [Slot; 24],
    pub(super) ppu: [Slot; 16],
}

/// Longer than any chip. Banks that count from its end lie in the upper half.
pub(super) const ENDLESS: usize = 1 << 29;

/// The maps that a change moved, one bit each.
pub(super) const CPU: u8 = 1;
pub(super) const PPU: u8 = 2;
/// What a write can do besides: bring the interrupt of the A12 counter forward.
pub(super) const COUNTER: u8 = 4;

impl Map {
    fn fill(
        slots: &mut [Slot],
        unit: u32,
        c: &Core,
        memory: Memory,
        bank: (u32, u32),
        write: bool,
    ) {
        let (bank, shift) = bank;
        let memory = c.resolve(memory);
        let size = c.sizes[memory as usize];
        if size == 0 {
            slots.fill(Slot::default());
            return;
        }
        let rom = !c.soft && matches!(memory, Memory::Prg | Memory::Chr);
        let low = (memory as u32) << 1 | u32::from(write && !rom);
        if size.is_power_of_two() {
            let start = bank << shift;
            for (i, slot) in (0u32..).zip(slots) {
                let at = start.wrapping_add(i << unit) & (size - 1);
                *slot = Slot(at & 0xffff_fc00 | low);
            }
        } else {
            let start = u64::from(bank) << shift;
            for (i, slot) in (0u64..).zip(slots) {
                let at = (start + (i << unit)) % u64::from(size);
                *slot = Slot(at as u32 & 0xffff_fc00 | low);
            }
        }
    }

    fn cpu_slots(&mut self, start: u32, shift: u32) -> &mut [Slot] {
        let first = (start as usize - 0x4000) >> 11;
        &mut self.cpu[first..first + (1 << (shift - 11))]
    }

    fn ppu_slots(&mut self, start: u32, shift: u32) -> &mut [Slot] {
        let first = start as usize >> 10;
        &mut self.ppu[first..first + (1 << (shift - 10))]
    }

    fn cpu(&mut self, c: &Core, start: u32, shift: u32, memory: Memory, bank: u32, write: bool) {
        Self::fill(
            self.cpu_slots(start, shift),
            11,
            c,
            memory,
            (bank, shift),
            write,
        );
    }

    fn ppu(&mut self, c: &Core, start: u32, shift: u32, memory: Memory, bank: u32, write: bool) {
        Self::fill(
            self.ppu_slots(start, shift),
            10,
            c,
            memory,
            (bank, shift),
            write,
        );
    }

    /// Four name tables in the console's own RAM, by page.
    fn names(&mut self, c: &Core, pages: [u32; 4]) {
        for (start, page) in (0x2000..).step_by(0x400).zip(pages) {
            self.ppu(c, start, 10, Memory::Names, page, true);
        }
    }

    #[allow(dead_code, reason = "for a window that can open over another one")]
    fn cpu_open(&mut self, start: u32, shift: u32) {
        self.cpu_slots(start, shift).fill(Slot::default());
    }

    #[allow(dead_code, reason = "for a window that can open over another one")]
    fn ppu_open(&mut self, start: u32, shift: u32) {
        self.ppu_slots(start, shift).fill(Slot::default());
    }
}

/// The access that an expression can refer to.
#[derive(Clone, Copy, Default)]
pub(super) struct Access {
    pub(super) addr: u32,
    pub(super) data: u32,
    pub(super) cycle: u32,
    pub(super) before: u32,
    /// The byte that the windows put on the bus.
    pub(super) mapped: u32,
    /// The last byte on the CPU bus.
    pub(super) open: u32,
}

pub(super) type Act = fn(&mut Core, &mut Chips, &mut Parts, &Access) -> u8;
type Answer = fn(&Core, &Chips, &Parts, &Access) -> Option<u8>;
type Look = fn(&Core, &Chips, &Parts, &Access) -> u8;

/// A board that counts CPU cycles.
#[derive(Clone, Copy)]
pub(super) struct Ticker {
    /// Advance by some cycles. Only a disk drive touches a chip.
    pub(super) run: fn(&mut Core, &mut Chips, u32) -> u8,
    /// How many cycles leave the interrupt pin as it is, up to a limit.
    pub(super) ahead: fn(&Core, &Chips, u32) -> u32,
}

fn run(c: &mut Core, cycles: u32, mut tick: impl FnMut(&mut Core) -> u8) -> u8 {
    (0..cycles).fold(0, |moved, _| moved | tick(c))
}

fn ahead(
    c: &Core,
    cycles: u32,
    tick: impl Fn(&mut Core) -> u8,
    irq: impl Fn(&Core) -> bool,
) -> u32 {
    let mut c = *c;
    let now = irq(&c);
    (0..cycles)
        .find(|_| {
            tick(&mut c);
            irq(&c) != now
        })
        .unwrap_or(cycles)
}

/// One description from `Boards.all`.
pub(super) struct Wiring {
    pub(super) name: &'static str,
    pub(super) mapper: u16,
    pub(super) submappers: &'static [u8],
    pub(super) parts: &'static [Part],
    /// The CPU addresses that the description decodes.
    pub(super) marks: &'static [u16],
    pub(super) conflicts: bool,
    pub(super) writes_from: u16,
    pub(super) inner_bytes: usize,
    pub(super) legacy_work: usize,
    pub(super) legacy_chr_ram: usize,
    /// The board reads the extra ROM of an NES 2.0 image.
    pub(super) extra_rom: bool,
    /// That ROM only holds recorded speech, so an image may leave it out.
    pub(super) speech_rom: bool,
    /// The board does not work without that ROM.
    pub(super) needs_extra_rom: bool,
    pub(super) legacy_patterns: usize,
    pub(super) always_patterns: usize,
    /// The PPU reads patterns from a chip on the cartridge.
    pub(super) needs_patterns: bool,
    /// The board answers from $3000 to $3EFF on its own.
    pub(super) upper: bool,
    pub(super) soft: bool,
    /// The CPU address of a trainer. `inner` holds what lies below $6000.
    pub(super) trainer_at: usize,
    /// A register may answer at $6000 to $7FFF, or from $8000 up.
    pub(super) reads_work: bool,
    pub(super) reads_rom: bool,
    /// The mapper chip may watch writes to $6000 to $7FFF.
    pub(super) writes_work: bool,
    /// No chip on the console may fall behind another one.
    pub(super) lockstep: bool,
    /// The mapper chip or the PPU also looks at the work RAM or changes it.
    pub(super) shares_work: bool,
    /// A write to the work RAM can change what the PPU reads.
    pub(super) work_reaches: bool,
    /// A CPU read can change what the PPU reads or clocks.
    pub(super) reads_reach: bool,
    pub(super) power: Option<Act>,
    pub(super) reset: Option<Act>,
    /// The player changes the disk.
    pub(super) insert: Option<Act>,
    /// A key moves on the cartridge's own keyboard.
    pub(super) typed: Option<Act>,
    pub(super) write: Option<Act>,
    /// What a write changes for the PPU, as `PPU` and `COUNTER`.
    pub(super) reaches: Option<Look>,
    pub(super) cpu: fn(&Core, &mut Map),
    pub(super) ppu: fn(&Core, &mut Map),
    pub(super) read: Option<Answer>,
    pub(super) after: Option<Act>,
    pub(super) supply: Option<Answer>,
    pub(super) ticker: Option<Ticker>,
    pub(super) irq: Option<fn(&Core) -> bool>,
    /// Every CPU cycle, with the address on the CPU's bus. Such a board runs in lockstep.
    pub(super) addressed: Option<Act>,
    pub(super) fetched: Option<Act>,
    pub(super) presented: Option<Act>,
    pub(super) stored: Option<Act>,
    /// The console, if the board came in cartridges for only one of them.
    pub(super) startup: Option<Startup>,
}

/// A picture processor, from `VideoChip.lean`.
pub(crate) struct VideoWiring {
    /// The palette is known. A composite chip leaves the colors to the television.
    pub(crate) rgb: bool,
    pub(crate) skips_dot: bool,
    pub(crate) swaps_control: bool,
    pub(crate) signature: u8,
    /// An octal digit each for red, green and blue.
    pub(crate) colors: [u16; 64],
}

/// Every description, real boards first.
pub(super) fn all() -> impl Iterator<Item = &'static Wiring> {
    BOARDS.iter().chain(&SYNTHETIC)
}

pub(super) fn find(mapper: u16, submapper: u8) -> Option<&'static Wiring> {
    all().find(|board| board.mapper == mapper && board.submappers.contains(&submapper))
}

#[allow(
    unreachable_code,
    unused_assignments,
    unused_mut,
    unused_parens,
    unused_variables,
    clippy::all,
    clippy::pedantic,
    reason = "Lean prints every function with the same shape"
)]
mod generated {
    use super::*;
    include!(concat!(env!("OUT_DIR"), "/boards_generated.rs"));
}
pub(super) use generated::BOARDS;
use generated::REGISTERS;
pub(crate) use generated::VIDEO_CHIPS;

/// Boards that nobody built, for the tests and the fuzzer. They combine what real
/// boards keep apart. See `Accelerator/Synthetic.lean`.
#[cfg(any(test, synthetic))]
#[allow(
    unreachable_code,
    unused_assignments,
    unused_mut,
    unused_parens,
    unused_variables,
    clippy::all,
    clippy::pedantic,
    reason = "Lean prints every function with the same shape"
)]
mod synthetic {
    use super::*;
    include!(concat!(env!("OUT_DIR"), "/synthetic_generated.rs"));
}
#[cfg(any(test, synthetic))]
pub(super) use synthetic::SYNTHETIC;
#[cfg(not(any(test, synthetic)))]
static SYNTHETIC: [Wiring; 0] = [];

impl State for Core {
    fn pass(&mut self, tape: &mut impl Tape) {
        // The image decides the others.
        let Self {
            r,
            pins: _,
            soft: _,
            sizes: _,
        } = self;
        r.pass(tape);
    }
}

impl State for Chips {
    fn pass(&mut self, tape: &mut impl Tape) {
        for (number, chip) in self.bytes.iter_mut().enumerate() {
            // A ROM only counts if the game changed it. See `expect_changed`.
            let place = ROMS.iter().position(|&rom| rom == number);
            if place.is_none_or(|i| self.changed[i]) {
                chip.pass(tape);
            }
        }
    }
}

impl Chips {
    /// Every copy of a chip is out of date.
    pub(super) fn touch(&mut self) {
        self.chr_version += 1;
        self.prg_version += 1;
        self.ram_version += 1;
    }
}
