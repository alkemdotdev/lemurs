//! Validate the whole board before allocating its chips. The cartridge
//! catalog checks file identities separately and does not choose a mapper.
pub(super) struct Header<'a> {
    pub mapper: u8,
    pub submapper: u8,
    pub vertical: bool,
    pub four_screen: bool,
    pub trainer: Option<&'a [u8]>,
    pub prg: &'a [u8],
    pub chr: &'a [u8],
    pub chr_ram: usize,
    pub wram: usize,
}

fn rom_bytes(unit: usize, low: u8, high: u8) -> Result<usize, String> {
    if high == 15 {
        let power = 1usize.checked_shl(u32::from(low >> 2));
        return power
            .and_then(|n| n.checked_mul(usize::from(2 * (low & 3) + 1)))
            .ok_or_else(|| "NES 2.0 ROM size overflow".into());
    }
    Ok(unit * usize::from(u16::from_le_bytes([low, high])))
}

fn ram_bytes(value: u8) -> Result<usize, String> {
    let lo = value & 15;
    let hi = value >> 4;
    if lo != 0 && hi != 0 {
        return Err("separate volatile and nonvolatile RAM chips are unsupported".into());
    }
    Ok(if value == 0 { 0 } else { 64 << (lo | hi) })
}

impl<'a> Header<'a> {
    pub fn parse(image: &'a [u8]) -> Result<Self, String> {
        let (h, data) = image.split_at_checked(16).ok_or("truncated iNES header")?;
        if !h.starts_with(b"NES\x1a") {
            return Err("missing iNES signature".into());
        }
        let nes2 = h[7] & 12 == 8;
        if h[7] & 3 != 0 {
            return Err("expected a standard NES or Famicom".into());
        }
        let mapper = (h[6] >> 4) | (h[7] & 0xf0);
        let submapper = if nes2 { h[8] >> 4 } else { 0 };
        if nes2 {
            if !matches!(h[12], 0 | 2) || h[13] != 0 || h[14] != 0 || h[15] >= 64 {
                return Err("unsupported NES 2.0 timing, console or auxiliary ROM".into());
            }
            if h[8] & 15 != 0 {
                return Err("unsupported extended mapper".into());
            }
            if (h[6] & 2 != 0) != (h[10] >= 16 || h[11] >= 16) {
                return Err("inconsistent NES 2.0 battery flag".into());
            }
        } else if h[7] & 12 != 0 || h[9] & 1 != 0 || h[12..] != [0; 4] {
            return Err("expected an unambiguous NTSC iNES header".into());
        }
        let sizes = if nes2 { h[9] } else { 0 };
        let prg_size = rom_bytes(16384, h[4], sizes & 15)?;
        let chr_size = rom_bytes(8192, h[5], sizes >> 4)?;
        let (wram, chr_ram) = if nes2 {
            (ram_bytes(h[10])?, ram_bytes(h[11])?)
        } else {
            // Compatibility profile: absent legacy size means 8 KiB.
            (
                usize::from(h[8].max(1)) * 8192,
                if chr_size == 0 { 8192 } else { 0 },
            )
        };
        let trainer_size = if h[6] & 4 != 0 { 512 } else { 0 };
        if wram > 8192 || wram < trainer_size {
            return Err("unsupported work RAM size for this cartridge".into());
        }
        let (prg_min, prg_max, chr_max) = match (mapper, submapper) {
            (0, 0) => {
                // Retain the original two NROM profiles and their strict headers.
                if h[6] > 1
                    || (nes2 && (h[8..12] != [0; 4] || h[15] > 1))
                    || (!nes2 && h[9..] != [0; 7])
                    || !matches!((h[4], h[5], nes2), (2, 1, _) | (1, 0, false))
                {
                    return Err(
                        "expected NROM-256 with CHR ROM or iNES NROM-128 with CHR RAM".into(),
                    );
                }
                (16384, 32768, 8192)
            }
            (3, 0..=2) => (16384, 32768, 2097152),
            (4, 1) if wram != 1024 || h[6] & 8 != 0 => {
                return Err("MMC6 requires 1 KiB of work RAM and two-screen mirroring".into());
            }
            (4, 0..=2 | 4) => (32768, 524288, 262144),
            _ => return Err(format!("unsupported mapper {mapper}.{submapper}")),
        };
        if !prg_size.is_power_of_two() || !(prg_min..=prg_max).contains(&prg_size) {
            return Err("unsupported PRG ROM size".into());
        }
        let chr_chip = chr_size.max(chr_ram);
        if (chr_size == 0) == (chr_ram == 0)
            || !chr_chip.is_power_of_two()
            || !(8192..=chr_max).contains(&chr_chip)
        {
            return Err("expected one addressable CHR ROM or CHR RAM".into());
        }
        let needed = trainer_size + prg_size + chr_size;
        let trailing = data
            .len()
            .checked_sub(needed)
            .ok_or("truncated trainer, PRG ROM or CHR ROM")?;
        if trailing != 0 && (mapper == 0 || nes2 || !matches!(trailing, 127 | 128)) {
            return Err("unexpected data after CHR".into());
        }
        let (trainer, payload) = data.split_at(trainer_size);
        let (prg, chr) = payload.split_at(prg_size);
        Ok(Self {
            mapper,
            submapper,
            vertical: h[6] & 1 != 0,
            four_screen: h[6] & 8 != 0,
            trainer: (!trainer.is_empty()).then_some(trainer),
            prg,
            chr: &chr[..chr_size],
            chr_ram,
            wram,
        })
    }
}
