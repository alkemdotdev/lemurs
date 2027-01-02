//! CPU and PPU views of one cartridge. Lean describes the board in
//! `Lemurs/NES/Boards/` and `nes-codegen` prints that description as Rust. This
//! module runs it and keeps the views that the event-driven engine reads directly.
//! A12 clocks on address presentation, even if no byte is transferred.
mod disk;
mod edges;
mod header;
mod notes;
mod parts;
mod table;
#[cfg(test)]
mod tests;
mod um6578;
#[cfg(test)]
mod vectors;
#[cfg(test)]
pub(crate) use vectors::image_for_test;

use crate::state::{State, Tape, digest};
use crate::{
    Options,
    console::ConsoleKind,
    region::{Ratio, Region},
    startup::Startup,
    video_chip::VideoChip,
};
pub(crate) use edges::PatternTables;
pub use notes::Message;
pub(crate) use parts::A12Counter;
pub use parts::a12_counter::Mmc3Chip;
use parts::{Part, Parts};
use std::ops::Range;
use table::{Access, Chips, Core, Map, Memory, Pins, Slot, Wiring};
pub(crate) use table::{VIDEO_CHIPS, VideoWiring};

/// The 64 tiles in 1 KiB of pattern memory.
pub(crate) type Tiles = [[u8; 16]; 64];

/// What a PPU address holds if no chip answers.
const NO_TILES: &Tiles = &[[0; 16]; 64];
const NO_NAMES: &[u8; 1024] = &[0; 1024];

/// A board that the engines know, for listings and tests.
#[derive(Clone, Copy, Debug)]
pub struct BoardInfo {
    pub name: &'static str,
    pub mapper: u16,
    pub submappers: &'static [u8],
    /// The CPU addresses that the board decodes.
    pub marks: &'static [u16],
    /// The RAM that an image without sizes gets, in bytes. Without a pattern ROM
    /// it has at least 8 KiB of pattern RAM.
    pub work_ram: usize,
    pub pattern_ram: usize,
    /// The board runs only with another ROM after the patterns.
    pub needs_extra_rom: bool,
}

/// Every board by its header numbers.
pub fn boards() -> impl Iterator<Item = BoardInfo> {
    table::all().map(|wiring| BoardInfo {
        name: wiring.name,
        mapper: wiring.mapper,
        submappers: wiring.submappers,
        marks: wiring.marks,
        work_ram: wiring.legacy_work,
        pattern_ram: wiring.legacy_chr_ram,
        needs_extra_rom: wiring.needs_extra_rom,
    })
}

/// The moves and writes that decide what the CPU reads from $8000 up.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct CpuVersion {
    moves: u64,
    writes: u64,
    ram_writes: u64,
}

impl CpuVersion {
    /// The bytes in every window are the same as before.
    pub(crate) fn same_bytes(self, other: Self) -> bool {
        (self.writes, self.ram_writes) == (other.writes, other.ram_writes)
    }
}

/// What an access of the CPU to the board changes for the video chip.
#[derive(Clone, Copy)]
pub(crate) struct Reach {
    /// It can read other bytes.
    pub(crate) video: bool,
    /// The interrupt of the A12 counter can come sooner.
    pub(crate) counter: bool,
}

impl Reach {
    fn new(bits: u8) -> Self {
        Self {
            video: bits != 0,
            counter: bits & table::COUNTER != 0,
        }
    }
}

/// The chips behind some windows, one bit each. Bit 0 stands for a window where
/// nothing answers.
fn chips_in(slots: &[Slot]) -> u8 {
    slots.iter().fold(0, |bits, slot| bits | 1 << slot.chip())
}

/// Whether these windows differ at most in the offsets into their chips.
fn same_chips(a: &[Slot], b: &[Slot]) -> bool {
    let differ = a.iter().zip(b).fold(0, |bits, (a, b)| bits | (a.0 ^ b.0));
    Slot(differ).chip() == 0
}

const OPEN: u8 = 1;

const fn bit(chip: Memory) -> u8 {
    1 << chip as u8
}

#[derive(Clone)]
pub(crate) struct Board {
    wiring: &'static Wiring,
    region: Region,
    startup: Startup,
    core: Core,
    parts: Parts,
    chips: Chips,
    map: Map,
    /// The PPU address before the current one.
    before: u32,
    /// The console's picture processor, which the image names.
    pub(crate) video: VideoChip,
    /// The console that the image asks for.
    pub(crate) console: ConsoleKind,
    /// The board carries an MMC3 counter.
    counts_a12: bool,
    hooks: Hooks,
    /// No chip on the console may fall behind another one.
    lockstep: bool,
    /// What `ram_window` found in the current map.
    ram_window: Option<(Range<usize>, bool)>,
    /// What `plain_rom` found.
    plain_rom: bool,
    /// Counts the times that the CPU's windows moved.
    cpu_moves: u64,
    /// A window from $8000 up shows RAM.
    shows_ram: bool,
    /// The CPU can read a chip that the PPU writes.
    shares_video: bool,
    /// The event-driven renderer can read patterns and names straight from the chips.
    plain_video: bool,
    /// Only for tools that watch a run.
    pub(crate) notes: Option<Box<crate::watch::Notes>>,
    /// Somebody listens to the sound chips on the board.
    audible: bool,
}

/// What the description asks for, next to the other hot fields.
#[derive(Clone, Copy)]
struct Hooks {
    ticks: bool,
    clocked_parts: bool,
    reads: bool,
    supplies: bool,
    fetches: bool,
    presents: bool,
    drives_irq: bool,
    /// The CPU reads the windows and nothing else happens. That is the usual case,
    /// so the bus asks only this.
    plain_reads: bool,
}

impl Hooks {
    fn new(wiring: &Wiring, audible: bool) -> Self {
        let clocked_parts = wiring.parts.iter().any(|part| part.needs_clock(audible));
        let ticks = wiring.ticker.is_some() || clocked_parts || wiring.addressed.is_some();
        let watched = wiring.fetched.is_some() || wiring.presented.is_some();
        Self {
            ticks,
            clocked_parts,
            plain_reads: !ticks && !watched && wiring.read.is_none() && wiring.supply.is_none(),
            reads: wiring.read.is_some(),
            supplies: wiring.supply.is_some(),
            fetches: wiring.fetched.is_some(),
            presents: wiring.presented.is_some(),
            drives_irq: wiring.irq.is_some(),
        }
    }
}

impl PartialEq for Board {
    fn eq(&self, other: &Self) -> bool {
        // Name every field, so that nobody can add one without a decision.
        let Self {
            wiring,
            region,
            startup,
            core,
            parts,
            chips,
            map: _, // follows from the registers
            before,
            video,
            console,
            audible,
            // These only save work.
            counts_a12: _,
            hooks: _,
            lockstep: _,
            ram_window: _,
            plain_rom: _,
            cpu_moves: _,
            shows_ram: _,
            shares_video: _,
            plain_video: _,
            notes: _,
        } = other;
        std::ptr::eq(self.wiring, *wiring)
            && (self.region, self.startup) == (*region, *startup)
            && (self.video, self.console) == (*video, *console)
            && (self.core, self.before, self.audible) == (*core, *before, *audible)
            && self.parts == *parts
            && self.chips == *chips
    }
}

impl Eq for Board {}

#[cfg(test)]
impl std::fmt::Debug for Board {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.describe())
    }
}

impl Board {
    #[cfg(test)]
    pub(crate) fn parse(image: &[u8]) -> Result<Self, String> {
        Self::load(image, &Options::default())
    }

    /// Plug an image into the console that its header names, or into another one.
    pub(crate) fn load(image: &[u8], options: &Options) -> Result<Self, String> {
        let h = header::Header::parse(image, options.region)?;
        let zeros = |n: usize| vec![0; n].into_boxed_slice();
        let mut work = zeros(h.work);
        let mut inner = zeros(h.wiring.inner_bytes);
        if let Some(trainer) = h.trainer {
            // A trainer below $6000 can cross into the work RAM.
            let at = h.wiring.trainer_at;
            let (low, high) = trainer.split_at(0x6000usize.saturating_sub(at).min(trainer.len()));
            if !low.is_empty() {
                inner[at - 0x5000..][..low.len()].copy_from_slice(low);
            }
            // Each byte goes where a program would store it. Without RAM it is lost.
            let start = at.saturating_sub(0x6000);
            for (i, &byte) in high.iter().enumerate().filter(|_| h.work != 0) {
                work[(start + i) % h.work] = byte;
            }
        }
        let mut chips = Chips::default();
        chips.bytes[Memory::Prg as usize] = h.prg.into();
        chips.bytes[Memory::Work as usize] = work;
        chips.bytes[Memory::Chr as usize] = h.chr.into();
        chips.bytes[Memory::ChrRam as usize] = zeros(h.chr_ram);
        chips.bytes[Memory::Names as usize] = zeros(if h.pins.four_screen { 4096 } else { 2048 });
        chips.bytes[Memory::Inner as usize] = inner;
        chips.bytes[Memory::Disk as usize] = h.extra.into();
        let console = (h.region, options.startup);
        let mut board = Self::power_on(h.wiring, console, h.pins, chips, h.video);
        board.console = h.console;
        board.lockstep |= h.console.own_bus();
        Ok(board)
    }

    fn power_on(
        wiring: &'static Wiring,
        (region, startup): (Region, Option<Startup>),
        pins: Pins,
        mut chips: Chips,
        video: VideoChip,
    ) -> Self {
        // A board without ROM keeps all of it in a state from the start.
        chips.changed = [wiring.soft; 2];
        let mut board = Self {
            wiring,
            region,
            startup: startup
                .or(wiring.startup)
                .unwrap_or(Startup::of_region(region)),
            core: Core::new(pins, wiring.soft, &chips),
            parts: Parts::default(),
            chips,
            map: Map::default(),
            before: 0,
            video,
            console: ConsoleKind::Standard,
            counts_a12: wiring.parts.contains(&Part::A12Counter),
            cpu_moves: 0,
            shows_ram: false,
            shares_video: false,
            plain_video: false,
            hooks: Hooks::new(wiring, false),
            lockstep: wiring.lockstep,
            ram_window: None,
            plain_rom: false,
            notes: None,
            audible: false,
        };
        board.parts.a12.ratio = Ratio::new(region);
        let extra = &board.chips.bytes[Memory::Disk as usize];
        board.parts.install(wiring.parts, extra);
        board.act(wiring.power, Access::default());
        board.remap(table::CPU | table::PPU);
        board.survey_cpu();
        board.plain_video = board.has_plain_video();
        board
    }

    /// A disk system with the caller's BIOS, 8 KiB, and the sides of a `.fds`
    /// file. The first side is in the drive.
    pub(crate) fn parse_disk(bios: &[u8], image: &[u8], options: &Options) -> Result<Self, String> {
        if bios.len() != 8192 {
            let size = bios.len();
            return Err(format!(
                "expected 8192 bytes of Disk System BIOS, found {size} bytes"
            ));
        }
        let mut chips = Chips::default();
        for (memory, bytes) in [
            (Memory::Prg, bios.into()),
            (Memory::Disk, disk::tracks(image)?),
            (Memory::ChrRam, vec![0; 8192].into()),
            (Memory::Work, vec![0; 32768].into()),
            (Memory::Names, vec![0; 2048].into()),
        ] {
            chips.bytes[memory as usize] = bytes;
        }
        let wiring = table::find(20, 0).ok_or("the disk system is missing")?;
        let console = (options.region.unwrap_or(Region::Ntsc), options.startup);
        let mut board = Self::power_on(
            wiring,
            console,
            Pins::default(),
            chips,
            VideoChip::Composite,
        );
        board.insert_side(1)?;
        Ok(board)
    }

    pub(crate) fn disk_sides(&self) -> usize {
        let disk = &self.chips.bytes[Memory::Disk as usize];
        self.drive().map_or(0, |_| disk.len() / disk::TRACK)
    }

    /// What a change of the disk does. Other boards can have a ROM where a drive
    /// has its disk.
    fn drive(&self) -> Result<table::Act, String> {
        let name = self.wiring.name;
        self.wiring
            .insert
            .ok_or_else(|| format!("{name} has no disk drive"))
    }

    /// Put a side in the drive, counted from 1. Zero ejects the disk.
    pub(crate) fn insert_side(&mut self, side: usize) -> Result<(), String> {
        let insert = self.drive()?;
        let sides = self.disk_sides();
        if side > sides {
            return Err(format!("expected a side from 0 to {sides}, found {side}"));
        }
        let data = side as u32;
        self.act(
            Some(insert),
            Access {
                data,
                ..Access::default()
            },
        );
        Ok(())
    }

    /// Send one byte from a keyboard that is plugged into the cartridge.
    pub(crate) fn type_key(&mut self, code: u8) -> Result<(), String> {
        let name = self.wiring.name;
        let typed = self.wiring.typed;
        let typed = typed.ok_or_else(|| format!("{name} has no keyboard"))?;
        let x = self.access(0, code, 0);
        self.act(Some(typed), x);
        Ok(())
    }

    /// The disk with everything that the program wrote, as a `.fds` file.
    pub(crate) fn disk_image(&self) -> Result<Vec<u8>, String> {
        self.drive()?;
        disk::image(&self.chips.bytes[Memory::Disk as usize])
    }

    /// Sides of noise for the comparison with Lean.
    #[cfg(test)]
    pub(crate) fn with_disk(mut self, tracks: Vec<u8>) -> Self {
        if self.wiring.insert.is_some() {
            self.chips.bytes[Memory::Disk as usize] = tracks.into();
            let registers = self.core.r;
            self.core = Core::new(self.core.pins, self.wiring.soft, &self.chips);
            self.core.r = registers;
            self.insert_side(1).unwrap();
        }
        self
    }

    pub(crate) fn pins(&self) -> &Pins {
        &self.core.pins
    }

    /// Set the DIP switches, or the solder pads of a board. Bit 0 is switch 1.
    pub(crate) fn set_switches(&mut self, switches: u32) {
        self.core.pins.switches = switches;
        self.remap(table::CPU | table::PPU);
    }

    #[cfg(test)]
    pub(crate) fn nrom_for_test(chr: &[u8], vertical: bool, chr_ram: bool) -> Self {
        let mut image = vec![0; 16 + 32768];
        image[..5].copy_from_slice(b"NES\x1a\x02");
        image[5] = u8::from(!chr_ram);
        image[6] = u8::from(vertical);
        if !chr_ram {
            image.extend_from_slice(chr);
        }
        let mut board = Self::parse(&image).unwrap();
        if chr_ram {
            board.chips.bytes[Memory::ChrRam as usize].copy_from_slice(chr);
        }
        board
    }

    /// Any board that the engines know, with one of the usual sets of chips.
    #[cfg(test)]
    pub(crate) fn any(number: usize, setup: usize, region: Region) -> Option<Self> {
        let wiring = &table::BOARDS[number % table::BOARDS.len()];
        let submapper = wiring.submappers[number / table::BOARDS.len() % wiring.submappers.len()];
        let image = vectors::image(wiring.mapper.into(), submapper.into(), setup % 4);
        let options = Options {
            region: Some(region),
            ..Options::default()
        };
        Self::load(&image, &options).ok()
    }

    /// The CPU addresses that the board decodes.
    #[cfg(test)]
    pub(crate) fn marks(&self) -> &'static [u16] {
        self.wiring.marks
    }

    /// Registers without the memory chips, for reports of a disagreement.
    #[cfg(test)]
    pub(crate) fn describe(&self) -> String {
        let used = self
            .core
            .r
            .iter()
            .rposition(|&r| r != 0)
            .map_or(0, |i| i + 1);
        format!(
            "{} {:x?} {:x?} {:x?}",
            self.wiring.name,
            &self.core.r[..used],
            self.parts.a12,
            self.map
        )
    }

    /// Run actions, then move the windows if they have to.
    #[inline]
    fn act(&mut self, actions: Option<table::Act>, x: Access) {
        if let Some(act) = actions {
            let moved = act(&mut self.core, &mut self.chips, &mut self.parts, &x);
            if moved != 0 {
                self.remap(moved);
            }
        }
    }

    fn remap(&mut self, maps: u8) {
        if maps != 0 {
            self.move_windows(maps);
        }
    }

    #[inline(never)]
    fn move_windows(&mut self, maps: u8) {
        if maps & table::CPU != 0 {
            let before = std::mem::take(&mut self.map.cpu);
            (self.wiring.cpu)(&self.core, &mut self.map);
            self.cpu_moves += 1;
            let now = &self.map.cpu;
            if !same_chips(&before, now) || before[4..8] != now[4..8] {
                self.survey_cpu();
            }
        }
        if maps & table::PPU != 0 {
            let before = std::mem::take(&mut self.map.ppu);
            (self.wiring.ppu)(&self.core, &mut self.map);
            self.core.own_names(&mut self.map);
            if !same_chips(&before, &self.map.ppu) {
                self.plain_video = self.has_plain_video();
            }
        }
        if self.notes.is_some() {
            self.note_banks(maps);
        }
    }

    /// Find out what the CPU's windows allow. Another bank of the same chip changes
    /// nothing here, except in the window of the work RAM.
    fn survey_cpu(&mut self) {
        let cpu = &self.map.cpu;
        let [below, work, rom] = [&cpu[..4], &cpu[4..8], &cpu[8..]].map(chips_in);
        let only = |chips: &[Memory]| !chips.iter().fold(OPEN, |bits, &m| bits | bit(m));
        self.shows_ram = rom & only(&[Memory::Prg]) != 0;
        self.shares_video = (below | work | rom) & only(&[Memory::Prg, Memory::Work]) != 0;
        self.plain_rom = !self.wiring.reads_rom
            && !self.shares_video
            && self.wiring.writes_from >= 0x2000
            && rom & OPEN == 0;
        // Another window on the chip, such as 4 KiB at $5000, needs the board.
        let alone = work == bit(Memory::Work) && (below | rom) & bit(Memory::Work) == 0;
        self.ram_window = alone.then(|| self.find_ram_window()).flatten();
    }

    pub(crate) fn set_chip(&mut self, chip: Mmc3Chip) -> Result<(), String> {
        if !self.counts_a12 {
            return Err("an MMC3 revision requires a board with its counter".into());
        }
        if chip == Mmc3Chip::Mmc6 || self.parts.a12.chip() == Mmc3Chip::Mmc6 {
            return Err("only mapper 4, submapper 1 has the MMC6 counter".into());
        }
        self.parts.a12.set_chip(chip);
        Ok(())
    }

    pub(crate) fn region(&self) -> Region {
        self.region
    }

    pub(crate) fn startup(&self) -> Startup {
        self.startup
    }

    pub(crate) fn align_clock(&mut self, dot: u16) {
        self.parts.a12.m2_phase = (dot % 3) as u8;
    }

    /// Press reset.
    pub(crate) fn soft_reset(&mut self) {
        self.act(self.wiring.reset, Access::default());
    }

    /// Physical cartridge work RAM for diagnostic observation.
    pub(crate) fn ram(&self) -> &[u8] {
        &self.chips.bytes[Memory::Work as usize]
    }

    /// The same chip for a caller outside the console. Windows that show it are
    /// copied again.
    pub(crate) fn ram_mut(&mut self) -> &mut [u8] {
        self.chips.ram_version += 1;
        &mut self.chips.bytes[Memory::Work as usize]
    }

    pub(crate) fn has_battery(&self) -> bool {
        self.core.pins.battery
    }

    /// Lend out the work RAM. Return it with `put_ram` before any other access
    /// to it.
    pub(crate) fn take_ram(&mut self) -> Box<[u8]> {
        std::mem::take(&mut self.chips.bytes[Memory::Work as usize])
    }

    pub(crate) fn put_ram(&mut self, ram: Box<[u8]>) {
        self.chips.bytes[Memory::Work as usize] = ram;
    }

    /// The part of the work RAM that answers from $6000 to $7FFF, and whether
    /// the CPU can write it. `None` unless one plain bank fills the window.
    #[inline]
    pub(crate) fn ram_window(&self) -> Option<(Range<usize>, bool)> {
        self.ram_window.clone()
    }

    /// The same, if work RAM fills the window and answers nowhere else.
    fn find_ram_window(&self) -> Option<(Range<usize>, bool)> {
        let slots = &self.map.cpu[4..8];
        let first = slots[0];
        let wiring = self.wiring;
        if wiring.reads_work || wiring.writes_work || wiring.shares_work {
            return None;
        }
        // The executor lends the chip out, so ask the board for its size.
        let size = self.core.size(Memory::Work).min(0x2000);
        let plain = size.is_power_of_two()
            && size >= 0x800
            && slots
                .iter()
                .enumerate()
                .all(|(i, slot)| slot.0 == first.0 + (((i << 11) & (size - 1)) as u32));
        plain.then(|| (first.offset()..first.offset() + size, first.writable()))
    }

    /// Cartridge RAM from this address to the end of the window, unless the chip
    /// is missing, disabled or somewhere else.
    pub(crate) fn ram_at(&self, addr: u16) -> Option<&[u8]> {
        let (window, _) = self.ram_window().filter(|_| addr >> 13 == 3)?;
        let ram = self.ram().get(window)?;
        ram.get(usize::from(addr) & (ram.len() - 1)..)
    }

    /// Whether the CPU can run from a copy of the ROM windows. Registers and the
    /// open bus have to answer one by one.
    #[inline]
    pub(crate) fn plain_rom(&self) -> bool {
        self.plain_rom
    }

    fn access(&self, addr: u16, data: u8, cycle: u64) -> Access {
        Access {
            addr: addr.into(),
            data: data.into(),
            cycle: cycle as u32,
            before: self.before,
            ..Access::default()
        }
    }

    /// The byte that the mapper chip sees. A ROM at the same address wins.
    #[inline]
    fn on_bus(&self, addr: u16, value: u8) -> u8 {
        if self.wiring.conflicts && addr >= 0x8000 {
            value & self.window_read(addr, 0xff)
        } else {
            value
        }
    }

    /// What this mapper write changes for the video chip. Program banks and work RAM
    /// do not concern it.
    pub(crate) fn write_reaches(&self, addr: u16, value: u8, cycle: u64) -> Reach {
        const NOTHING: u8 = 0;
        if self.watches_fetches() {
            return Reach::new(table::PPU | table::COUNTER);
        }
        let writes_video_chip = addr >= 0x4020
            && matches!(self.map.cpu[usize::from(addr - 0x4000) >> 11], slot
                if slot.writable()
                    && (slot.chip() != Memory::Work as usize || self.wiring.work_reaches));
        let chip = if writes_video_chip {
            table::PPU
        } else {
            NOTHING
        };
        let register = self.wiring.reaches.map_or(NOTHING, |reaches| {
            let x = self.access(addr, self.on_bus(addr, value), cycle);
            reaches(&self.core, &self.chips, &self.parts, &x)
        });
        Reach::new(chip | register)
    }

    /// The same for a CPU read. Few boards move a pattern bank on one.
    pub(crate) fn read_reaches(&self, addr: u16, open: u8, cycle: u64) -> Reach {
        let moves = self.watches_fetches()
            || self.wiring.reads_reach
                && self
                    .reply(addr, self.window_read(addr, open), open, cycle)
                    .is_some();
        Reach {
            video: moves,
            counter: moves,
        }
    }

    /// The 2 KiB windows from $8000 up.
    pub(crate) fn rom_windows(&self) -> [u32; 16] {
        std::array::from_fn(|i| self.map.cpu[8 + i].0)
    }

    /// The bytes behind one of those windows. Small chips repeat.
    pub(crate) fn copy_window(&self, window: u32, out: &mut [u8]) {
        let slot = Slot(window);
        let chip = &self.chips.bytes[slot.chip()];
        match chip.get(slot.offset()..slot.offset() + out.len()) {
            Some(bytes) => out.copy_from_slice(bytes),
            None if chip.is_empty() => out.fill(0),
            None => {
                for (i, byte) in out.iter_mut().enumerate() {
                    *byte = chip[(slot.offset() + i) % chip.len()];
                }
            }
        }
    }

    /// Changes whenever the CPU may see other bytes from $8000 up.
    #[inline]
    pub(crate) fn cpu_version(&self) -> CpuVersion {
        CpuVersion {
            moves: self.cpu_moves,
            writes: self.chips.prg_version + self.chips.patches,
            ram_writes: if self.shows_ram {
                self.chips.ram_version
            } else {
                0
            },
        }
    }

    #[inline(always)]
    fn chip_read(&self, slot: Slot, low: u16) -> u8 {
        let chip = &self.chips.bytes[slot.chip()];
        let at = slot.offset() + usize::from(low);
        match chip.get(at) {
            Some(&byte) => byte,
            None => chip.get(at % chip.len().max(1)).copied().unwrap_or(0),
        }
    }

    #[inline]
    fn chip_write(&mut self, slot: Slot, low: u16, value: u8) {
        if !slot.writable() {
            return;
        }
        let at = slot.offset() + usize::from(low);
        self.chips.write(slot.chip(), at, value);
    }

    /// The chip behind a CPU address, or the open bus.
    #[inline]
    fn window_read(&self, addr: u16, open: u8) -> u8 {
        if addr < 0x4020 {
            return open;
        }
        let slot = self.map.cpu[usize::from(addr - 0x4000) >> 11];
        if slot.0 == 0 {
            open
        } else {
            self.chip_read(slot, addr & 0x7ff)
        }
    }

    /// What the CPU would read, without the effects of a read.
    #[inline]
    pub(crate) fn cpu_read(&self, addr: u16, open: u8) -> u8 {
        let byte = self.window_read(addr, open);
        if self.hooks.reads {
            self.reply(addr, byte, open, 0).unwrap_or(byte)
        } else {
            byte
        }
    }

    /// The answer of a register in the mapper chip, if one responds.
    #[inline(never)]
    fn reply(&self, addr: u16, mapped: u8, open: u8, cycle: u64) -> Option<u8> {
        let mut x = self.reading(addr, mapped, open);
        x.cycle = cycle as u32;
        self.wiring.read?(&self.core, &self.chips, &self.parts, &x)
    }

    fn reading(&self, addr: u16, mapped: u8, open: u8) -> Access {
        Access {
            mapped: mapped.into(),
            open: open.into(),
            ..self.access(addr, 0, 0)
        }
    }

    /// The byte for a CPU read that no chip but memory can notice.
    #[inline(always)]
    pub(crate) fn plain_read(&self, addr: u16, open: u8) -> Option<u8> {
        self.hooks.plain_reads.then(|| self.window_read(addr, open))
    }

    /// A CPU read from $4020 up, and what it does to the mapper chip.
    #[inline]
    pub(crate) fn cpu_fetch(&mut self, addr: u16, open: u8, cycle: u64) -> u8 {
        let byte = self.window_read(addr, open);
        if self.notes.is_some() {
            self.note_read(addr, byte, open, cycle);
        }
        if self.hooks.reads {
            self.fetch_register(addr, byte, open, cycle)
        } else {
            byte
        }
    }

    #[inline(never)]
    fn fetch_register(&mut self, addr: u16, mapped: u8, open: u8, cycle: u64) -> u8 {
        let mut x = self.reading(addr, mapped, open);
        x.cycle = cycle as u32;
        let value = self
            .wiring
            .read
            .and_then(|read| read(&self.core, &self.chips, &self.parts, &x))
            .unwrap_or(mapped);
        self.act(self.wiring.after, x);
        value
    }

    /// The lowest address whose writes the mapper chip watches.
    #[inline]
    pub(crate) fn writes_from(&self) -> u16 {
        self.wiring.writes_from
    }

    #[cfg(test)]
    pub(crate) fn cpu_write(&mut self, addr: u16, value: u8) {
        self.cpu_write_at(addr, value, 0);
    }

    pub(crate) fn cpu_write_at(&mut self, addr: u16, value: u8, cycle: u64) {
        if self.notes.is_some() && addr >= 0x4020 {
            self.note_write(addr, value);
        }
        let value = self.on_bus(addr, value);
        if addr >= 0x4020 {
            let slot = self.map.cpu[usize::from(addr - 0x4000) >> 11];
            self.chip_write(slot, addr & 0x7ff, value);
        }
        if addr >= self.wiring.writes_from {
            let x = self.access(addr, value, cycle);
            self.act(self.wiring.write, x);
        }
    }

    /// Inspect the current mapping without asserting the read strobe.
    #[inline]
    pub(crate) fn ppu_read(&self, addr: u16) -> u8 {
        let a = addr & 0x3fff;
        let byte = self.video_read(a);
        if self.hooks.supplies && a < 0x3f00 {
            self.supplied(a, byte).unwrap_or(byte)
        } else {
            byte
        }
    }

    /// What the windows put on the PPU bus.
    #[inline(always)]
    fn video_read(&self, a: u16) -> u8 {
        if a >= 0x3f00 {
            return 0;
        }
        let slot = self.ppu_slot(a);
        if slot.0 == 0 {
            // The low address byte stays on the multiplexed bus.
            a as u8
        } else {
            self.chip_read(slot, a & 0x3ff)
        }
    }

    #[inline(never)]
    fn supplied(&self, a: u16, mapped: u8) -> Option<u8> {
        let x = self.reading(a, mapped, 0);
        self.wiring.supply?(&self.core, &self.chips, &self.parts, &x)
    }

    #[inline(always)]
    fn ppu_slot(&self, a: u16) -> Slot {
        let own = a < 0x3000 || self.wiring.upper;
        let a = if own { a } else { a - 0x1000 };
        self.map.ppu[usize::from(a >> 10)]
    }

    /// Complete a PPU read. The triggering byte comes from the old bank.
    #[inline]
    pub(crate) fn ppu_fetch(&mut self, addr: u16) -> u8 {
        if self.hooks.supplies || self.hooks.fetches {
            self.watched_fetch(addr & 0x3fff)
        } else {
            self.video_read(addr & 0x3fff)
        }
    }

    #[inline(never)]
    fn watched_fetch(&mut self, a: u16) -> u8 {
        let byte = self.ppu_read(a);
        let x = self.access(a, byte, 0);
        self.act(self.wiring.fetched, x);
        byte
    }

    #[inline]
    pub(crate) fn ppu_write(&mut self, addr: u16, value: u8) {
        let a = addr & 0x3fff;
        if a < 0x3f00 {
            if a < 0x2000 && self.notes.is_some() {
                self.note_pattern_write(a);
            }
            self.chip_write(self.ppu_slot(a), a & 0x3ff, value);
            if self.wiring.stored.is_some() {
                let x = self.access(a, value, 0);
                self.act(self.wiring.stored, x);
            }
        }
    }

    /// Whether the board follows single PPU accesses, beyond the A12 counter.
    /// The event-driven engine then has to show it every one of them.
    #[inline]
    pub(crate) fn watches_fetches(&self) -> bool {
        self.hooks.fetches || self.hooks.presents || self.hooks.supplies
    }

    fn window_bytes(&self, slot: Slot) -> Option<&[u8; 1024]> {
        self.chips.bytes[slot.chip()]
            .get(slot.offset()..slot.offset() + 1024)?
            .as_array()
    }

    /// One pattern table as the board maps it now, in four windows of 1 KiB.
    #[inline]
    pub(crate) fn pattern_table(&self, high: bool) -> [&Tiles; 4] {
        let first = if high { 4 } else { 0 };
        std::array::from_fn(|i| {
            self.window_bytes(self.map.ppu[first + i])
                .and_then(|bytes| bytes.as_chunks().0.as_array())
                .unwrap_or(NO_TILES)
        })
    }

    /// The patterns that the board shows now. Equal answers mean equal patterns.
    pub(crate) fn patterns(&self) -> ([u32; 8], u64) {
        (
            std::array::from_fn(|i| self.map.ppu[i].0),
            self.chips.chr_version,
        )
    }

    /// Whether the event-driven renderer can read the patterns and names straight from
    /// the chips. Patterns in name table RAM change without a new version.
    #[inline]
    pub(crate) fn plain_video(&self) -> bool {
        self.plain_video
    }

    fn has_plain_video(&self) -> bool {
        let pattern = |slot: &Slot| {
            slot.chip() == Memory::Chr as usize || slot.chip() == Memory::ChrRam as usize
        };
        // Less than 1 KiB of pattern RAM repeats inside a window. A ROM has more.
        !self.watches_fetches()
            && self.core.size(Memory::ChrRam).is_multiple_of(1024)
            && self.map.ppu[..8].iter().all(pattern)
            && self.map.ppu[8..12]
                .iter()
                .all(|&slot| self.window_bytes(slot).is_some())
    }

    /// Both planes of one tile.
    #[inline]
    pub(crate) fn tile(&self, high: bool, name: u8) -> &[u8; 16] {
        let window = usize::from(name >> 6) | if high { 4 } else { 0 };
        let slot = self.map.ppu[window];
        let start = slot.offset() | usize::from(name & 63) << 4;
        self.chips.bytes[slot.chip()][start..start + 16]
            .as_array()
            .expect("sixteen bytes")
    }

    /// The memory behind each of the four logical nametables.
    #[inline]
    pub(crate) fn nametables(&self) -> [&[u8; 1024]; 4] {
        std::array::from_fn(|i| self.window_bytes(self.map.ppu[8 + i]).unwrap_or(NO_NAMES))
    }

    #[inline]
    pub(crate) fn observe(&mut self, addr: u16, dot: u64) {
        if self.counts_a12 {
            self.parts.a12.observe(addr, dot);
        }
        if self.hooks.presents {
            self.present_to_mapper(addr & 0x3fff, dot);
        }
    }

    #[inline(never)]
    fn present_to_mapper(&mut self, addr: u16, dot: u64) {
        if u32::from(addr) != self.before {
            let x = self.access(addr, 0, dot);
            self.act(self.wiring.presented, x);
            self.before = addr.into();
        }
    }

    /// Whether the mapper chip counts CPU cycles.
    #[inline]
    pub(crate) fn ticks(&self) -> bool {
        self.hooks.ticks
    }

    /// Follow every sound chip on the board from now on.
    pub(crate) fn enable_audio(&mut self) {
        let parts = self.wiring.parts;
        self.audible = parts.iter().any(|part| part.makes_sound());
        self.hooks = Hooks::new(self.wiring, self.audible);
        self.hooks.plain_reads &= self.notes.is_none();
    }

    /// Whether the caller has to mix the board's sound with `play`.
    #[inline]
    pub(crate) fn audible(&self) -> bool {
        self.audible
    }

    /// Show the address on the CPU's bus to a chip that watches it on every cycle. This
    /// stays out of line, so that no other board pays for it.
    #[inline(never)]
    pub(crate) fn follow(&mut self, addr: u16) {
        if self.wiring.addressed.is_some() {
            let x = self.access(addr, 0, 0);
            self.act(self.wiring.addressed, x);
        }
    }

    /// Advance the mapper chip by some CPU cycles. An audible board keeps its
    /// parts waiting for `play`.
    #[inline]
    pub(crate) fn advance(&mut self, cycles: u32) {
        if let Some(ticker) = &self.wiring.ticker {
            let moved = (ticker.run)(&mut self.core, &mut self.chips, cycles);
            self.remap(moved);
        }
        if self.hooks.clocked_parts && !self.audible {
            self.advance_parts(cycles);
        }
    }

    fn advance_parts(&mut self, cycles: u32) {
        for &part in self.wiring.parts {
            self.parts.advance(part, cycles, self.audible);
        }
    }

    /// Advance the parts of an audible board. Return what its sound chips add to
    /// the console's mixer after these cycles.
    pub(crate) fn play(&mut self, cycles: u32) -> i32 {
        self.advance_parts(cycles);
        let parts = self.wiring.parts.iter();
        parts.map(|&part| self.parts.level(part)).sum()
    }

    /// Cycles that leave the interrupt pin as it is, up to a limit, if nobody
    /// touches the board.
    pub(crate) fn cycles_to_irq(&self, limit: u32) -> u32 {
        match &self.wiring.ticker {
            Some(ticker) if self.wiring.irq.is_some() => {
                (ticker.ahead)(&self.core, &self.chips, limit)
            }
            _ => limit,
        }
    }

    #[inline]
    pub(crate) fn irq(&self) -> bool {
        self.parts.a12.pending
            || self.hooks.drives_irq && self.wiring.irq.is_some_and(|irq| irq(&self.core))
    }

    #[inline]
    pub(crate) fn lockstep(&self) -> bool {
        self.lockstep
    }

    #[inline]
    pub(crate) fn irq_enabled(&self) -> bool {
        self.parts.a12.enabled
    }

    #[inline]
    pub(crate) fn clocks_irq(&self) -> bool {
        self.counts_a12
    }
}

impl State for Board {
    fn pass(&mut self, tape: &mut impl Tape) {
        // The image, the caller or the registers decide the others.
        let Self {
            wiring: _,
            region: _,
            startup: _,
            core,
            parts,
            chips,
            map: _,
            before,
            video: _,
            counts_a12: _,
            hooks: _,
            ram_window: _,
            plain_rom: _,
            cpu_moves: _,
            shows_ram: _,
            shares_video: _,
            plain_video: _,
            notes: _,
            audible: _,
            console: _,
            lockstep: _,
        } = self;
        core.pass(tape);
        parts.pass(tape);
        chips.pass(tape);
        before.pass(tape);
    }
}

impl Board {
    /// Work out the map and everything that follows from it again.
    pub(crate) fn restored(&mut self) {
        self.chips.touch();
        self.remap(table::CPU | table::PPU);
        self.survey_cpu();
        self.plain_video = self.has_plain_video();
    }

    /// Take the same bits from a state that is about to load.
    pub(crate) fn expect_changed_roms(&mut self, bits: u32) {
        self.chips.expect_changed([bits & 1 != 0, bits & 2 != 0]);
    }

    /// Which ROM chips a game has written, one bit each.
    pub(crate) fn changed_roms(&self) -> u32 {
        self.chips
            .changed
            .iter()
            .rev()
            .fold(0, |bits, &c| bits << 1 | u32::from(c))
    }

    /// A digest of everything that the image and the options fix.
    pub(crate) fn identity(&self) -> u64 {
        let name = digest(self.region as u64, self.wiring.name.as_bytes());
        let roms = [Memory::Prg, Memory::Chr].map(|chip| &self.chips.bytes[chip as usize]);
        roms.iter().fold(name, |sum, rom| digest(sum, rom))
    }

    /// The program memory, to patch it as a cheat cartridge does. A state does not
    /// include these changes.
    pub(crate) fn program_mut(&mut self) -> &mut [u8] {
        self.chips.patches += 1;
        &mut self.chips.bytes[Memory::Prg as usize]
    }
}
