//! Read what an iNES or NES 2.0 header claims, without judging whether an
//! engine supports it. The index keeps boards that no engine loads yet.
//! Layout: https://www.nesdev.org/wiki/NES_2.0
use serde::{Deserialize, Serialize};
use std::fmt;

/// Three generations of the same 16 bytes.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Format {
    /// Bytes 7 to 15 hold leftovers, so only four mapper bits count.
    Archaic,
    Ines,
    Nes2,
}

/// The console clock that the image asks for.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Timing {
    Ntsc,
    Pal,
    Multiple,
    Dendy,
}

/// A mapper number and its variant. Sorts by number.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct Board {
    pub mapper: u16,
    pub submapper: u8,
}

impl fmt::Display for Board {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}.{}", self.mapper, self.submapper)
    }
}

/// Chip sizes in bytes.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Sizes {
    pub prg_rom: u64,
    pub chr_rom: u64,
    pub prg_ram: u32,
    pub prg_nvram: u32,
    pub chr_ram: u32,
    pub chr_nvram: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Header {
    pub format: Format,
    #[serde(flatten)]
    pub board: Board,
    pub sizes: Sizes,
    pub timing: Timing,
    /// 0 is a home console, 1 a Vs. System, 2 a PlayChoice-10. Byte 13 names
    /// the rest.
    pub console: u8,
    /// The NES 2.0 default expansion device. 0 is unspecified.
    pub expansion: u8,
    pub extra_roms: u8,
    pub battery: bool,
    pub trainer: bool,
    pub four_screen: bool,
    pub vertical: bool,
}

fn rom_bytes(unit: u64, low: u8, high: u8) -> u64 {
    if high == 15 {
        // An exponent and a multiplier. Saturate, since the claim can exceed any file.
        let power = 1u64.checked_shl(u32::from(low >> 2)).unwrap_or(0);
        return power.saturating_mul(u64::from(2 * (low & 3) + 1));
    }
    unit * u64::from(u16::from_le_bytes([low, high]))
}

fn ram_bytes(shift: u8) -> u32 {
    if shift == 0 { 0 } else { 64 << shift }
}

impl Header {
    pub fn parse(image: &[u8]) -> Result<Self, &'static str> {
        let h: &[u8; 16] = image.first_chunk().ok_or("shorter than a header")?;
        if !h.starts_with(b"NES\x1a") {
            return Err("missing iNES signature");
        }
        let format = match h[7] & 12 {
            8 => Format::Nes2,
            0 if h[12..] == [0; 4] => Format::Ines,
            _ => Format::Archaic,
        };
        let flags = Flags(h);
        Ok(match format {
            Format::Nes2 => flags.nes2(),
            Format::Ines => flags.ines(),
            Format::Archaic => flags.archaic(),
        })
    }
}

/// The raw header. Each method reads one generation of it.
struct Flags<'a>(&'a [u8; 16]);

impl Flags<'_> {
    fn archaic(&self) -> Header {
        let h = self.0;
        let chr_rom = rom_bytes(8192, h[5], 0);
        Header {
            format: Format::Archaic,
            board: Board {
                mapper: u16::from(h[6] >> 4),
                submapper: 0,
            },
            sizes: Sizes {
                prg_rom: rom_bytes(16384, h[4], 0),
                chr_rom,
                chr_ram: if chr_rom == 0 { 8192 } else { 0 },
                ..Sizes::default()
            },
            timing: Timing::Ntsc,
            console: 0,
            expansion: 0,
            extra_roms: 0,
            battery: h[6] & 2 != 0,
            trainer: h[6] & 4 != 0,
            four_screen: h[6] & 8 != 0,
            vertical: h[6] & 1 != 0,
        }
    }

    fn ines(&self) -> Header {
        let h = self.0;
        let mut header = self.archaic();
        header.format = Format::Ines;
        header.board.mapper |= u16::from(h[7] & 0xf0);
        header.console = h[7] & 3;
        header.sizes.prg_ram = u32::from(h[8]) * 8192;
        if h[9] & 1 != 0 {
            header.timing = Timing::Pal;
        }
        header
    }

    fn nes2(&self) -> Header {
        let h = self.0;
        let mut header = self.archaic();
        header.format = Format::Nes2;
        header.board = Board {
            mapper: u16::from(h[6] >> 4) | u16::from(h[7] & 0xf0) | u16::from(h[8] & 15) << 8,
            submapper: h[8] >> 4,
        };
        header.sizes = Sizes {
            prg_rom: rom_bytes(16384, h[4], h[9] & 15),
            chr_rom: rom_bytes(8192, h[5], h[9] >> 4),
            prg_ram: ram_bytes(h[10] & 15),
            prg_nvram: ram_bytes(h[10] >> 4),
            chr_ram: ram_bytes(h[11] & 15),
            chr_nvram: ram_bytes(h[11] >> 4),
        };
        header.timing = match h[12] & 3 {
            0 => Timing::Ntsc,
            1 => Timing::Pal,
            2 => Timing::Multiple,
            _ => Timing::Dendy,
        };
        header.console = match h[7] & 3 {
            3 => h[13] & 15,
            console => console,
        };
        header.extra_roms = h[14] & 3;
        header.expansion = h[15] & 63;
        header
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn header(bytes: [u8; 12]) -> Header {
        let mut image = b"NES\x1a".to_vec();
        image.extend(bytes);
        Header::parse(&image).unwrap()
    }

    #[test]
    fn nes2_fields_come_from_their_own_bytes() {
        let h = header([2, 1, 0x4b, 0x18, 0x21, 0x10, 0x97, 0x08, 2, 0, 1, 42]);
        assert_eq!(h.format, Format::Nes2);
        assert_eq!(h.board.to_string(), "276.2");
        assert_eq!(h.sizes.prg_rom, 32768);
        assert_eq!(h.sizes.chr_rom, 8192 * 0x101);
        assert_eq!((h.sizes.prg_ram, h.sizes.prg_nvram), (8192, 32768));
        assert_eq!((h.sizes.chr_ram, h.sizes.chr_nvram), (16384, 0));
        assert_eq!(h.timing, Timing::Multiple);
        assert_eq!((h.extra_roms, h.expansion), (1, 42));
        assert!(h.battery && h.four_screen && h.vertical && !h.trainer);
    }

    #[test]
    fn exponent_sizes_do_not_overflow() {
        let mut h = [0x3d, 0, 0, 8, 0, 0x0f, 0, 0, 0, 0, 0, 0];
        assert_eq!(header(h).sizes.prg_rom, 32768 * 3);
        h[0] = 0xff;
        assert_eq!(header(h).sizes.prg_rom, u64::MAX);
    }

    #[test]
    fn old_headers_with_leftover_text_keep_only_the_low_mapper_bits() {
        let clean = header([1, 0, 0x10, 0x40, 1, 1, 0, 0, 0, 0, 0, 0]);
        assert_eq!((clean.format, clean.board.mapper), (Format::Ines, 65));
        assert_eq!((clean.sizes.prg_ram, clean.sizes.chr_ram), (8192, 8192));
        assert_eq!(clean.timing, Timing::Pal);
        let dirty = header([
            1, 0, 0x10, b'D', b'i', b's', b'k', b'D', b'u', b'd', b'e', b'!',
        ]);
        assert_eq!((dirty.format, dirty.board.mapper), (Format::Archaic, 1));
        assert!(Header::parse(b"NES").is_err());
        assert!(Header::parse(&[0; 16]).is_err());
    }
}
