//! Random boards within the profiles that the loader accepts.
use super::{Machine, Mmc3Chip, Options, PowerOn, Region, rng::Rng};
use std::{fmt, str::FromStr};

const KIB: usize = 1024;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mapper {
    Nrom,
    Cnrom,
    Mmc3,
    /// An MMC3 with 1 KiB of RAM inside. It plays only on request, so that
    /// every seed without `--mapper` keeps its cartridge.
    Mmc6,
}

impl Mapper {
    /// Bank registers and a scanline counter.
    pub fn is_mmc3(self) -> bool {
        matches!(self, Self::Mmc3 | Self::Mmc6)
    }
}

impl FromStr for Mapper {
    type Err = String;

    /// Accept a name or an iNES number.
    fn from_str(text: &str) -> Result<Self, String> {
        match text {
            "nrom" | "0" => Ok(Self::Nrom),
            "cnrom" | "3" => Ok(Self::Cnrom),
            "mmc3" | "4" => Ok(Self::Mmc3),
            "mmc6" => Ok(Self::Mmc6),
            _ => Err(format!("expected nrom, cnrom, mmc3 or mmc6, got {text}")),
        }
    }
}

/// Each loader of the crate offers one choice that no cartridge can make.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Loader {
    Plain,
    /// Leave controller port 2 empty.
    OnePad,
    /// Produce 48kHz PCM.
    Sound,
    /// Name an MMC3 revision. A header can express only two of the four.
    Chip(Mmc3Chip),
}

impl Loader {
    pub fn load(self, rom: &[u8], power: PowerOn, event_driven: bool) -> Result<Machine, String> {
        let options = Options {
            event_driven,
            audio: self == Self::Sound,
            pad2_connected: self != Self::OnePad,
            chip: match self {
                Self::Chip(chip) => Some(chip),
                _ => None,
            },
            startup: power.startup,
            phase: power.phase,
            ..Options::default()
        };
        Machine::load_with(rom, &options)
    }
}

/// Chip sizes are in bytes. A missing chip has size zero.
#[derive(Clone, Debug)]
pub struct Board {
    pub region: Region,
    pub mapper: Mapper,
    /// Selects bus conflicts on CNROM. Selects the mirroring and the IRQ
    /// revision on MMC3.
    submapper: u8,
    pub vertical: bool,
    four_screen: bool,
    battery: bool,
    pub trainer: bool,
    pub program: usize,
    pub pattern: usize,
    pub pattern_ram: bool,
    pub work_ram: usize,
}

impl Board {
    pub fn new(rng: &mut Rng, wanted: Option<Mapper>, region: Region) -> Self {
        // Draw first, so a seed that already has the wanted mapper keeps its case.
        let drawn = rng.pick(&[
            Mapper::Nrom,
            Mapper::Nrom,
            Mapper::Cnrom,
            Mapper::Mmc3,
            Mapper::Mmc3,
        ]);
        let mapper = wanted.unwrap_or(drawn);
        let mut board = Self {
            region,
            mapper,
            submapper: 0,
            vertical: rng.one_in(2),
            four_screen: false,
            battery: false,
            trainer: false,
            program: 32 * KIB,
            pattern: 8 * KIB,
            pattern_ram: false,
            work_ram: 8 * KIB,
        };
        match mapper {
            // The loader keeps to three layouts of this board.
            Mapper::Nrom => match rng.below(5) {
                0 | 1 => {}
                2 => board.work_ram = 0,
                _ => {
                    board.program = 16 * KIB;
                    board.pattern_ram = true;
                }
            },
            Mapper::Cnrom => {
                board.submapper = rng.pick(&[0, 0, 1, 2]);
                board.program = rng.pick(&[16, 32]) * KIB;
                board.pattern = rng.pick(&[8, 16, 32, 32, 64, 128]) * KIB;
                board.options(rng);
            }
            Mapper::Mmc3 => {
                board.submapper = rng.pick(&[0, 0, 2, 2, 4]);
                board.program = rng.pick(&[32, 32, 64, 128, 256, 512]) * KIB;
                board.pattern = rng.pick(&[8, 16, 32, 64, 128, 256]) * KIB;
                board.options(rng);
            }
            Mapper::Mmc6 => {
                board.submapper = 1;
                board.program = rng.pick(&[32, 64, 128, 256, 512]) * KIB;
                board.pattern = rng.pick(&[8, 64, 256]) * KIB;
                board.options(rng);
                (board.work_ram, board.four_screen) = (KIB, false);
            }
        }
        board
    }

    /// Whether a program can use cartridge RAM at $6000 without asking first.
    pub fn has_open_ram(&self) -> bool {
        self.work_ram > 0 && self.mapper != Mapper::Mmc6
    }

    fn options(&mut self, rng: &mut Rng) {
        self.pattern_ram = rng.one_in(3);
        self.work_ram = rng.pick(&[0, 1, 2, 8, 8, 8]) * KIB;
        self.battery = self.work_ram > 0 && rng.one_in(4);
        self.trainer = self.work_ram > 0 && rng.one_in(8);
        self.four_screen = rng.one_in(8);
    }

    /// Offer only choices that fit the board.
    pub fn loader(&self, rng: &mut Rng, sound: bool) -> Loader {
        let chips = [
            Mmc3Chip::SharpA,
            Mmc3Chip::NecA,
            Mmc3Chip::NecBC,
            Mmc3Chip::McAcc,
        ];
        let chip = rng.pick(&chips);
        match rng.below(8) {
            _ if sound => Loader::Sound,
            0..=3 => Loader::Sound,
            4 => Loader::OnePad,
            5 | 6 if self.mapper == Mapper::Mmc3 => Loader::Chip(chip),
            _ => Loader::Plain,
        }
    }

    /// Where the byte at a CPU address sits in the program chip at power-on.
    /// Every board maps the end of the chip to the end of the address space.
    pub fn program_offset(&self, address: u16) -> usize {
        usize::from(address).wrapping_sub(0x10000) & (self.program - 1)
    }

    /// An iNES header if it can describe the board, otherwise NES 2.0.
    pub fn header(&self) -> Vec<u8> {
        let number = match self.mapper {
            Mapper::Nrom => 0,
            Mapper::Cnrom => 3,
            Mapper::Mmc3 | Mapper::Mmc6 => 4,
        };
        let mut header = b"NES\x1a".to_vec();
        let pattern_rom = if self.pattern_ram { 0 } else { self.pattern };
        header.extend([
            (self.program / (16 * KIB)) as u8,
            (pattern_rom / (8 * KIB)) as u8,
            u8::from(self.vertical)
                | u8::from(self.battery) << 1
                | u8::from(self.trainer) << 2
                | u8::from(self.four_screen) << 3
                | number << 4,
        ]);
        let usual_ram = self.work_ram == 8 * KIB && (!self.pattern_ram || self.pattern == 8 * KIB);
        // Only NES 2.0 can name the console.
        let timing = match self.region {
            Region::Ntsc => 0,
            Region::Pal => 1,
            Region::Dendy => 3,
        };
        if !usual_ram || self.submapper != 0 || timing != 0 {
            // RAM sizes are powers of two, starting at 128 bytes for 1.
            let shift = |bytes: usize| (bytes / 64).checked_ilog2().unwrap_or(0) as u8;
            let work_ram = shift(self.work_ram) << if self.battery { 4 } else { 0 };
            let pattern_ram = shift(self.pattern - pattern_rom);
            header.extend([8, self.submapper << 4, 0, work_ram, pattern_ram, timing]);
        }
        header.resize(16, 0);
        header
    }
}

impl fmt::Display for Board {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        let memory = if self.pattern_ram { "RAM" } else { "ROM" };
        let mirroring = match (self.four_screen, self.vertical) {
            (true, _) => "four-screen",
            (_, true) => "vertical",
            _ => "horizontal",
        };
        write!(
            f,
            "{:?} {:?}.{}, {} KiB program ROM, {} KiB pattern {memory}, {} KiB work RAM, \
             {mirroring} mirroring{}",
            self.region,
            self.mapper,
            self.submapper,
            self.program / KIB,
            self.pattern / KIB,
            self.work_ram / KIB,
            if self.trainer { ", trainer" } else { "" }
        )
    }
}
