//! Read an iNES or NES 2.0 header. Mirrors `Cartridge.header` and
//! `Cartridge.parseWith` in Lean. https://www.nesdev.org/wiki/NES_2.0
use super::table::{self, Pins, Wiring};
use crate::{console::ConsoleKind, region::Region, video_chip::VideoChip};

#[cfg(test)]
mod tests;

/// An image cut into its chips, with the board that its header names.
pub(super) struct Header<'a> {
    pub wiring: &'static Wiring,
    pub region: Region,
    pub pins: Pins,
    pub trainer: Option<&'a [u8]>,
    pub prg: &'a [u8],
    pub chr: &'a [u8],
    /// Another ROM after the patterns.
    pub extra: &'a [u8],
    pub chr_ram: usize,
    pub work: usize,
    pub video: VideoChip,
    pub console: ConsoleKind,
    /// The expansion device that byte 15 names, or zero.
    #[allow(dead_code, reason = "only the Vs. System looks at it so far")]
    pub device: u8,
}

/// No dump comes close. Slots hold offsets of 32 bits.
const LARGEST: usize = 1 << 28;

/// The size that a header names. A damaged one can name up to 7 * 2^63 bytes.
fn rom_bytes(unit: u128, low: u8, high: u8) -> u128 {
    if high == 15 {
        u128::from(2 * (low & 3) + 1) << (low >> 2)
    } else {
        unit * u128::from(u16::from_le_bytes([low, high]))
    }
}

/// Volatile and battery-backed chips together.
fn ram_bytes(value: u8) -> usize {
    let size = |shift| if shift == 0 { 0 } else { 64usize << shift };
    size(value & 15) + size(value >> 4)
}

/// Consoles of the extended list, from 3 up, that need chips of their own.
const EXTENDED: [&str; 10] = [
    "a famiclone with decimal mode",
    "an EPSM sound module",
    "a VT01",
    "a VT02",
    "a VT03",
    "a VT09",
    "a VT32",
    "a VT369",
    "a UM6578",
    "a Famicom Network System",
];

/// Whether an image is for a Vs. System, and the picture processor of its
/// console. An old header cannot name the chip of a Vs. System, so it gets a 2C03.
/// Mapper 99 is the mainboard of a Vs. System whatever an old header says.
fn console(nes2: bool, mapper: u16, kind: u8, detail: u8) -> Result<(bool, VideoChip), String> {
    Ok(match kind {
        0 if mapper == 99 && !nes2 => (true, VideoChip::Rgb2C03),
        0 => (false, VideoChip::Composite),
        1 if !nes2 => (true, VideoChip::Rgb2C03),
        1 => {
            let chip = VideoChip::of_vs(detail & 15)
                .ok_or_else(|| format!("unknown Vs. System video chip {}", detail & 15))?;
            match detail >> 4 {
                0 => (true, chip),
                5 | 6 => return Err("a Vs. DualSystem needs two consoles".into()),
                n => return Err(format!("unsupported Vs. System protection {n}")),
            }
        }
        2 => (false, VideoChip::Rgb2C03),
        _ if !nes2 => {
            return Err("an old header names a Vs. System and a PlayChoice-10 at once".into());
        }
        _ => (false, VideoChip::Composite),
    })
}

/// The famiclone that an image asks for.
fn famiclone(nes2: bool, mapper: u16, kind: u8, detail: u8) -> Result<ConsoleKind, String> {
    let n = detail & 15;
    let named = (kind == 3).then(|| ConsoleKind::of_header(n)).flatten();
    if let Some(clone) = ConsoleKind::of_mapper(mapper) {
        return if kind == 0 || named == Some(clone) {
            Ok(clone)
        } else {
            Err(format!(
                "mapper {mapper} belongs to another console than byte 7 and byte 13 name"
            ))
        };
    }
    if !nes2 || kind != 3 {
        return Ok(ConsoleKind::Standard);
    }
    if named == Some(ConsoleKind::Um6578) {
        return Err(format!("no UM6578 console uses mapper {mapper}"));
    }
    named.filter(|clone| clone.supported()).ok_or_else(|| {
        let name = usize::from(n).checked_sub(3).and_then(|i| EXTENDED.get(i));
        let name = name.unwrap_or(&"reserved");
        format!("unsupported console type {n}, {name}")
    })
}

impl<'a> Header<'a> {
    /// Old headers mean NTSC. A given region replaces the one in any header.
    pub fn parse(image: &'a [u8], region: Option<Region>) -> Result<Self, String> {
        let (h, data) = image.split_at_checked(16).ok_or_else(|| {
            let size = image.len();
            format!("expected a header of 16 bytes, found a file of {size} bytes")
        })?;
        if h.starts_with(b"UNIF") {
            return Err("UNIF is unsupported, so convert the file to NES 2.0".into());
        }
        if !h.starts_with(b"NES\x1a") {
            let found = format!("{:02x} {:02x} {:02x} {:02x}", h[0], h[1], h[2], h[3]);
            return Err(format!(
                "expected an iNES file that starts with 4e 45 53 1a, found {found}"
            ));
        }
        // Letters in bytes 7 to 15 can look like NES 2.0. They set bits of bytes
        // 12 and 14 that NES 2.0 leaves clear.
        let nes2 = h[7] & 12 == 8 && (h[12] | h[14]) & 0xfc == 0;
        // A tool that signed bytes 12 to 15 also overwrote byte 7.
        let archaic = !nes2 && (h[7] & 12 != 0 || h[12..] != [0; 4]);
        let h7 = if archaic { 0 } else { h[7] };
        if !nes2 && region.is_none() && !archaic && h[9] & 1 != 0 {
            return Err("an old header asks for PAL, so name a region".into());
        }
        let named = if nes2 {
            Region::from_timing(h[12])
        } else {
            Region::Ntsc
        };
        let extended = if nes2 { u16::from(h[8] & 15) << 8 } else { 0 };
        let mapper = u16::from(h[6] >> 4 | h7 & 0xf0) | extended;
        // Old images of Magic Card games mean submapper 1, and so do those of mapper
        // 191 with 256 KiB of patterns.
        let submapper = if nes2 {
            h[8] >> 4
        } else {
            u8::from(mapper == 6 || mapper == 191 && h[5] == 32)
        };
        let (arcade, video) = console(nes2, mapper, h7 & 3, h[13])?;
        let console = famiclone(nes2, mapper, h7 & 3, h[13])?;
        let device = if nes2 { h[15] & 127 } else { 0 };
        let wiring = table::find(mapper, submapper)
            .ok_or_else(|| format!("unsupported mapper {mapper}.{submapper}"))?;
        let extra = nes2 && h[14] & 3 != 0 && h7 & 3 != 2;
        if extra && !wiring.extra_rom {
            let board = wiring.name;
            return Err(format!(
                "{board} has no use for the extra ROM that byte 14 of the header announces"
            ));
        }

        let sizes = if nes2 { h[9] } else { 0 };
        let prg_size = rom_bytes(16384, h[4], sizes & 15);
        let chr_size = rom_bytes(8192, h[5], sizes >> 4);
        let trainer_size = if h[6] & 4 != 0 { 512 } else { 0 };
        if image.len() > LARGEST {
            let size = image.len();
            return Err(format!("expected at most {LARGEST} bytes, found {size}"));
        }
        let end = 16 + trainer_size as u128 + prg_size + chr_size;
        if end > image.len() as u128 {
            return Err(format!(
                "the header asks for {prg_size} bytes of PRG ROM and {chr_size} bytes of CHR ROM, \
                 so expected {end} bytes in the file, found {}",
                image.len()
            ));
        }
        // Both fit in the file from here on.
        let (prg_size, chr_size) = (prg_size as usize, chr_size as usize);
        if extra && end == image.len() as u128 && !wiring.speech_rom {
            return Err(
                "byte 14 of the header announces another ROM, but the file ends after CHR ROM"
                    .into(),
            );
        }
        if !extra && wiring.needs_extra_rom {
            let board = wiring.name;
            return Err(format!(
                "{board} needs an extra ROM, and byte 14 of the header announces none"
            ));
        }
        if prg_size == 0 {
            return Err("the header names no PRG ROM".into());
        }
        if prg_size % 2048 != 0 {
            return Err(format!(
                "expected a multiple of 2048 bytes of PRG ROM, found {prg_size}"
            ));
        }
        if chr_size % 1024 != 0 {
            return Err(format!(
                "expected a multiple of 1024 bytes of CHR ROM, found {chr_size}"
            ));
        }
        let (work, chr_ram) = if nes2 {
            (ram_bytes(h[10]), ram_bytes(h[11]))
        } else {
            // An old header that names no size means the usual chips of this board.
            (
                if (archaic || h[8] == 0) && arcade {
                    2048
                } else if archaic || h[8] == 0 {
                    wiring.legacy_work
                } else {
                    usize::from(h[8]) * 8192
                },
                if chr_size == 0 {
                    wiring.legacy_patterns.max(wiring.legacy_chr_ram)
                } else {
                    wiring.legacy_chr_ram
                },
            )
        };
        let chr_ram = chr_ram.max(wiring.always_patterns);
        if chr_size + chr_ram == 0 && wiring.needs_patterns {
            let board = wiring.name;
            return Err(format!(
                "{board} needs CHR ROM or CHR RAM, and the header names neither"
            ));
        }
        let (trainer, payload) = data.split_at(trainer_size);
        let (prg, chr) = payload.split_at(prg_size);
        let region = region.unwrap_or(named);
        Ok(Self {
            wiring,
            region,
            pins: Pins {
                vertical: h[6] & 1 != 0,
                battery: h[6] & 2 != 0,
                four_screen: h[6] & 8 != 0 || arcade,
                chr_rom: chr_size != 0,
                trainer: trainer_size != 0,
                switches: 0,
                arcade,
                crossed: arcade && device == 5,
            },
            trainer: (trainer_size != 0).then_some(trainer),
            prg,
            chr: &chr[..chr_size],
            // The title of an old image and the instructions of a PlayChoice-10 game
            // also follow the patterns. The engines skip them.
            extra: if extra { &chr[chr_size..] } else { &[] },
            chr_ram,
            work,
            video,
            console,
            device,
        })
    }
}
