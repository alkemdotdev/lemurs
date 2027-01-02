//! Read and write the 16 bytes in front of an NES image.
//! Layout: https://www.nesdev.org/wiki/NES_2.0
use thiserror::Error;

pub const HEADER: usize = 16;
pub const TRAINER: usize = 512;

#[derive(Debug, Error, PartialEq, Eq)]
pub enum Error {
    #[error("the file has no iNES header")]
    NoHeader,
    #[error("the file holds no program ROM")]
    NoProgram,
}

/// Three generations of the same 16 bytes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Format {
    /// Bytes 7 to 15 hold leftovers, so only four bits of the mapper count.
    Archaic,
    Ines,
    Nes2,
}

/// How the board wires the two name tables of the console.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Wiring {
    /// $2000 and $2400 show the same page. Also called horizontal mirroring.
    Stacked,
    /// $2000 and $2800 show the same page. Also called vertical mirroring.
    SideBySide,
    /// The cartridge adds RAM for two more pages.
    Four,
}

impl std::fmt::Display for Wiring {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Self::Stacked => "stacked (horizontal mirroring)",
            Self::SideBySide => "side by side (vertical mirroring)",
            Self::Four => "four pages",
        })
    }
}

/// The clock of the console, as NES 2.0 numbers it.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Region {
    Ntsc,
    Pal,
    Any,
    Dendy,
}

/// A mapper number and its variant.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Board {
    pub mapper: u16,
    pub submapper: u8,
}

impl std::fmt::Display for Board {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}.{}", self.mapper, self.submapper)
    }
}

/// Everything that a header states.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Header {
    pub format: Format,
    pub board: Board,
    pub wiring: Wiring,
    /// The wiring bit below the four-page bit, which a few boards read by itself.
    pub vertical: bool,
    pub battery: bool,
    pub trainer: bool,
    pub program: usize,
    pub patterns: usize,
    /// RAM sizes as shift counts: volatile and battery-backed work RAM, then
    /// volatile and battery-backed pattern RAM. Only NES 2.0 states them.
    pub ram: Option<[u8; 4]>,
    pub region: Region,
    /// The bytes that this tool carries over but never works out: console type,
    /// its details, extra ROMs and the expansion device.
    pub rest: [u8; 4],
}

fn rom_bytes(unit: usize, low: u8, high: u8) -> usize {
    if high == 15 {
        let power = 1usize.checked_shl(u32::from(low >> 2)).unwrap_or(0);
        return power.saturating_mul(usize::from(2 * (low & 3) + 1));
    }
    unit * usize::from(u16::from_le_bytes([low, high]))
}

/// The low byte and the high bits that state a ROM size, rounded up if the
/// format cannot express it.
fn rom_size(unit: usize, bytes: usize) -> (u8, u8) {
    let units = bytes.div_ceil(unit);
    if bytes.is_multiple_of(unit) && units < 0xf00 {
        return (units as u8, (units >> 8) as u8);
    }
    let fits = (0..64u32)
        .flat_map(|power| (0..4u32).map(move |odd| (power, odd)))
        .filter_map(|(power, odd)| {
            let size = 1usize
                .checked_shl(power)?
                .checked_mul(2 * odd as usize + 1)?;
            (size >= bytes).then_some((size, (power << 2 | odd) as u8))
        })
        .min();
    (fits.map_or(0xff, |(_, code)| code), 15)
}

impl Header {
    pub fn parse(image: &[u8]) -> Result<Self, Error> {
        let h: &[u8; HEADER] = image.first_chunk().ok_or(Error::NoHeader)?;
        if !h.starts_with(b"NES\x1a") {
            return Err(Error::NoHeader);
        }
        let format = match h[7] & 12 {
            8 => Format::Nes2,
            0 if h[12..] == [0; 4] => Format::Ines,
            _ => Format::Archaic,
        };
        let nes2 = format == Format::Nes2;
        let high = if format == Format::Archaic {
            0
        } else {
            h[7] & 0xf0
        };
        let sizes = if nes2 { h[9] } else { 0 };
        let vertical = h[6] & 1 != 0;
        Ok(Self {
            format,
            board: Board {
                mapper: u16::from(h[6] >> 4 | high)
                    | if nes2 { u16::from(h[8] & 15) << 8 } else { 0 },
                submapper: if nes2 { h[8] >> 4 } else { 0 },
            },
            wiring: match (h[6] & 8 != 0, vertical) {
                (true, _) => Wiring::Four,
                (false, true) => Wiring::SideBySide,
                (false, false) => Wiring::Stacked,
            },
            vertical,
            battery: h[6] & 2 != 0,
            trainer: h[6] & 4 != 0,
            // Old tools wrote 0 for 256 units, since the count has one byte.
            program: match rom_bytes(16384, h[4], sizes & 15) {
                0 if !nes2 => 256 * 16384,
                size => size,
            },
            patterns: rom_bytes(8192, h[5], sizes >> 4),
            ram: nes2.then_some([h[10] & 15, h[10] >> 4, h[11] & 15, h[11] >> 4]),
            region: match format {
                Format::Nes2 => match h[12] & 3 {
                    0 => Region::Ntsc,
                    1 => Region::Pal,
                    2 => Region::Any,
                    _ => Region::Dendy,
                },
                Format::Ines if h[9] & 1 != 0 => Region::Pal,
                _ => Region::Ntsc,
            },
            rest: match format {
                Format::Nes2 => [h[7] & 3, h[13], h[14], h[15]],
                Format::Ines => [h[7] & 3, 0, 0, 0],
                Format::Archaic => [0; 4],
            },
        })
    }

    /// Change the wiring and the bits that state it.
    pub fn with_wiring(mut self, wiring: Wiring) -> Self {
        self.wiring = wiring;
        if wiring != Wiring::Four {
            self.vertical = wiring == Wiring::SideBySide;
        }
        self
    }

    /// The same facts as an NES 2.0 header. `ram` names the chips if the header
    /// does not.
    pub fn nes2(&self, ram: [u8; 4]) -> [u8; HEADER] {
        let ram = self.ram.unwrap_or(ram);
        let (program, program_high) = rom_size(16384, self.program);
        let (patterns, patterns_high) = rom_size(8192, self.patterns);
        let mapper = self.board.mapper;
        let flags = u8::from(self.vertical)
            | u8::from(self.battery) << 1
            | u8::from(self.trainer) << 2
            | u8::from(self.wiring == Wiring::Four) << 3;
        let [console, details, extra, expansion] = self.rest;
        [
            b'N',
            b'E',
            b'S',
            0x1a,
            program,
            patterns,
            (mapper as u8) << 4 | flags,
            mapper as u8 & 0xf0 | 8 | console,
            (mapper >> 8) as u8 & 15 | self.board.submapper << 4,
            patterns_high << 4 | program_high,
            ram[1] << 4 | ram[0],
            ram[3] << 4 | ram[2],
            self.region as u8,
            details,
            extra,
            expansion,
        ]
    }

    /// Where the program ROM starts.
    pub fn start(&self) -> usize {
        HEADER + if self.trainer { TRAINER } else { 0 }
    }
}
