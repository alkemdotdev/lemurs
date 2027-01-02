//! CPU and PPU views of one cartridge. Mirrors Cartridge.lean's compatibility
//! profile for CNROM, TxROM and HKROM. A12 clocks on address presentation, even if
//! no byte is transferred. Ordinary reads and debugger peeks have no side effects.
mod edges;
mod header;
#[cfg(test)]
mod tests;

pub(crate) use edges::PatternTables;

/// Sixty-four tiles, the smallest piece of pattern memory that a board can move.
pub(crate) type Tiles = [[u8; 16]; 64];

/// A header selects the usual B/C model. For a known board, the caller
/// can select the revision explicitly without relying on a game database.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mmc3Chip {
    SharpBC,
    SharpA,
    NecBC,
    NecA,
    /// The counter inside MMC6, which a header selects. It interrupts at zero
    /// like Sharp B/C and clears like NEC B/C.
    /// <https://forums.nesdev.org/viewtopic.php?p=311338#p311338>
    Mmc6,
}

impl Mmc3Chip {
    /// Whether a clock that leaves the counter at zero interrupts again.
    /// The other chips need a transition to zero.
    fn interrupts_at_zero(self) -> bool {
        matches!(self, Self::SharpBC | Self::Mmc6)
    }
}

#[derive(Clone)]
#[cfg_attr(test, derive(Debug, PartialEq, Eq))]
enum Mapper {
    Nrom,
    Cnrom { conflicts: bool },
    Mmc3(Mmc3),
}

/// The bank registers and the scanline counter of an MMC3.
#[derive(Clone)]
#[cfg_attr(test, derive(Debug, PartialEq, Eq))]
pub(crate) struct Mmc3 {
    fixed_mirroring: bool,
    chip: Mmc3Chip,
    reload: bool,
    reload_blocked: bool,
    select: u8,
    banks: [u8; 8],
    latch: u8,
    counter: u8,
    enabled: bool,
    pending: bool,
    a12: bool,
    low_since: u64,
    m2_phase: u8,
}

impl Mmc3 {
    // The counter's physical clear and one-shot reload request are
    // distinct. A manual reload blocks the next request for one clock.
    // https://www.nesdev.org/wiki/MMC3#IRQ_Specifics
    // https://forums.nesdev.org/viewtopic.php?p=310935
    fn request_reload(&mut self) {
        self.counter |= match self.chip {
            Mmc3Chip::SharpBC | Mmc3Chip::SharpA => 0x80,
            Mmc3Chip::NecBC | Mmc3Chip::Mmc6 => 0xff,
            Mmc3Chip::NecA => 0xf0,
        };
        self.reload = !self.reload_blocked;
    }

    /// A rising edge counts after three falling M2 edges with A12 low.
    /// Count edges in (low_since, dot], not a fixed number of PPU dots.
    #[inline]
    fn observe(&mut self, addr: u16, dot: u64) {
        let high = addr & 0x1000 != 0;
        if self.a12 == high {
            return;
        }
        self.a12 = high;
        if !high {
            self.low_since = dot;
            return;
        }
        let edges = |t: u64| t.saturating_sub(u64::from(self.m2_phase)) / 3;
        if edges(dot) >= edges(self.low_since) + 3 {
            self.clock();
        }
    }

    /// One qualified rise of A12.
    fn clock(&mut self) {
        let old = self.counter;
        self.counter = if old == 0 || self.reload {
            self.latch
        } else {
            old - 1
        };
        self.reload_blocked = self.reload;
        self.reload = false;
        // Masking IRQ leaves the counter running.
        self.pending |=
            self.enabled && self.counter == 0 && (old != 0 || self.chip.interrupts_at_zero());
    }
}

#[derive(Clone)]
#[cfg_attr(test, derive(Debug, PartialEq, Eq))]
pub(crate) struct Board {
    mapper: Mapper,
    prg: Box<[u8]>,
    chr: Box<[u8]>,
    chr_ram: bool,
    /// Counts the writes that changed pattern RAM.
    chr_version: u64,
    pub(crate) wram: Box<[u8]>,
    mmc6: bool,
    ram_control: u8,
    ciram: Box<[u8]>,
    vertical: bool,
    // Cache *offsets*, never copies: aliased CHR RAM banks share writes.
    prg_base: [usize; 4],
    chr_base: [usize; 8],
}

impl Board {
    pub(crate) fn parse(image: &[u8]) -> Result<Self, String> {
        let h = header::Header::parse(image)?;
        let mapper = match h.mapper {
            0 => Mapper::Nrom,
            3 => Mapper::Cnrom {
                conflicts: h.submapper != 1,
            },
            4 => Mapper::Mmc3(Mmc3 {
                fixed_mirroring: h.submapper == 2 || h.four_screen,
                chip: match h.submapper {
                    1 => Mmc3Chip::Mmc6,
                    4 => Mmc3Chip::NecBC,
                    _ => Mmc3Chip::SharpBC,
                },
                reload: false,
                reload_blocked: false,
                select: 0,
                banks: [0, 2, 4, 5, 6, 7, 0, 1],
                latch: 0,
                counter: 0,
                enabled: false,
                pending: false,
                a12: false,
                low_since: 0,
                m2_phase: 0,
            }),
            _ => return Err("unsupported NES mapper".into()),
        };
        let mut wram = vec![0; h.wram].into_boxed_slice();
        if let Some(trainer) = h.trainer {
            // iNES trainers start at CPU $7000, mirrored by the WRAM size.
            let start = 0x1000 % wram.len();
            wram[start..start + trainer.len()].copy_from_slice(trainer);
        }
        let mmc6 = h.mapper == 4 && h.submapper == 1;
        let mut board = Self {
            mapper,
            wram,
            mmc6,
            ram_control: if mmc6 { 0 } else { 0x80 },
            vertical: h.vertical,
            ciram: vec![0; if h.four_screen { 4096 } else { 2048 }].into_boxed_slice(),
            prg: h.prg.into(),
            chr: if h.chr_ram == 0 {
                h.chr.into()
            } else {
                vec![0; h.chr_ram].into_boxed_slice()
            },
            chr_ram: h.chr_ram != 0,
            chr_version: 0,
            prg_base: std::array::from_fn(|i| (i << 13) % h.prg.len()),
            chr_base: std::array::from_fn(|i| i << 10),
        };
        board.map_mmc3();
        Ok(board)
    }

    #[cfg(test)]
    pub(crate) fn nrom_for_test(chr: &[u8], vertical: bool, chr_ram: bool) -> Self {
        let mut image = vec![0; 16 + 32768];
        image[..6].copy_from_slice(b"NES\x1a\x02\x01");
        image[6] = u8::from(vertical);
        image.extend_from_slice(chr);
        let mut board = Self::parse(&image).unwrap();
        board.chr_ram = chr_ram;
        board
    }

    /// Registers without the memory chips, for reports of a disagreement.
    #[cfg(test)]
    pub(crate) fn describe(&self) -> String {
        format!("{:x?} {:x?}", self.mapper, self.chr_base)
    }

    /// Translate register values once on a bank switch. Sizes were checked
    /// to be powers of two, so absent chip address lines simply wrap.
    fn map_mmc3(&mut self) {
        let Mapper::Mmc3(m) = &self.mapper else {
            return;
        };
        let last = (self.prg.len() >> 13) - 1;
        let mut banks = [
            usize::from(m.banks[6]),
            usize::from(m.banks[7]),
            last - 1,
            last,
        ];
        if m.select & 0x40 != 0 {
            banks.swap(0, 2);
        }
        self.prg_base = banks.map(|bank| (bank & last) << 13);
        let swap = if m.select & 0x80 == 0 { 0 } else { 4 };
        for slot in 0..8 {
            let bank = if slot < 4 {
                // R0 and R1 each select an aligned pair of 1 KiB banks.
                (usize::from(m.banks[slot >> 1]) & !1) | (slot & 1)
            } else {
                usize::from(m.banks[slot - 2])
            };
            self.chr_base[slot ^ swap] = (bank << 10) & (self.chr.len() - 1);
        }
    }

    pub(crate) fn set_chip(&mut self, chip: Mmc3Chip) -> Result<(), String> {
        let Mapper::Mmc3(m) = &mut self.mapper else {
            return Err("an MMC3 revision requires mapper 4".into());
        };
        if self.mmc6 || chip == Mmc3Chip::Mmc6 {
            return Err("only mapper 4, submapper 1 has the MMC6 counter".into());
        }
        m.chip = chip;
        Ok(())
    }

    pub(crate) fn align_clock(&mut self, dot: u16) {
        if let Mapper::Mmc3(m) = &mut self.mapper {
            m.m2_phase = (dot % 3) as u8;
        }
    }

    /// Physical cartridge work RAM for diagnostic observation.
    pub(crate) fn ram(&self) -> &[u8] {
        &self.wram
    }

    /// Whether the CPU can read cartridge RAM, and whether it can also write it.
    /// MMC6 RAM has its own rules, so each access to it takes the bus instead.
    pub(crate) fn ram_access(&self) -> (bool, bool) {
        (
            !self.mmc6 && self.ram_control & 0x80 != 0,
            !self.mmc6 && self.ram_control & 0xc0 == 0x80,
        )
    }

    /// Cartridge RAM from this address to the end of the chip, unless the chip is
    /// missing, disabled or somewhere else.
    pub(crate) fn ram_at(&self, addr: u16) -> Option<&[u8]> {
        let mapped = addr >> 13 == 3 && self.ram_access().0;
        let mirror = self.wram.len().wrapping_sub(1);
        self.wram
            .get(usize::from(addr) & mirror..)
            .filter(|_| mapped)
    }

    /// Whether this mapper write changes what the video chip reads or clocks.
    /// Program banks and work RAM do not concern it.
    pub(crate) fn write_reaches_video(&self, addr: u16, value: u8) -> bool {
        match &self.mapper {
            Mapper::Nrom => false,
            Mapper::Cnrom { .. } => true,
            Mapper::Mmc3(m) => match addr & 0xe001 {
                // Bit 7 swaps the two halves of pattern memory.
                0x8000 => (m.select ^ value) & 0x80 != 0,
                0x8001 => m.select & 7 < 6 && m.banks[usize::from(m.select & 7)] != value,
                0xa001 => false,
                _ => true,
            },
        }
    }

    /// The offsets of the four 8 KiB banks at $8000.
    pub(crate) fn rom_banks(&self) -> [usize; 4] {
        self.prg_base
    }

    pub(crate) fn rom_bank(&self, offset: usize) -> &[u8] {
        &self.prg[offset..offset + 0x2000]
    }

    // A9 selects one of two 512-byte halves. Bits 1 and 0 of the
    // selected pair enable reading and writing, respectively.
    fn mmc6_permissions(&self, addr: u16) -> u8 {
        self.ram_control >> if addr & 0x200 == 0 { 4 } else { 6 }
    }

    #[inline]
    pub(crate) fn cpu_read(&self, addr: u16, open: u8) -> u8 {
        match addr {
            0x8000.. => {
                self.prg[self.prg_base[usize::from(addr >> 13) & 3] | usize::from(addr & 0x1fff)]
            }
            0x6000..=0x7fff if self.mmc6 => {
                if addr < 0x7000 || self.ram_control & 0xa0 == 0 {
                    open
                } else if self.mmc6_permissions(addr) & 2 == 0 {
                    0
                } else {
                    self.wram[usize::from(addr & 0x3ff)]
                }
            }
            0x6000..=0x7fff if self.ram_control & 0x80 != 0 && !self.wram.is_empty() => {
                self.wram[usize::from(addr) & (self.wram.len() - 1)]
            }
            _ => open,
        }
    }

    pub(crate) fn cpu_write(&mut self, addr: u16, value: u8) {
        if addr < 0x8000 {
            if self.mmc6 {
                if addr >= 0x7000 && self.mmc6_permissions(addr) & 3 == 3 {
                    self.wram[usize::from(addr & 0x3ff)] = value;
                }
            } else if addr >= 0x6000 && self.ram_control & 0xc0 == 0x80 && !self.wram.is_empty() {
                let offset = usize::from(addr) & (self.wram.len() - 1);
                self.wram[offset] = value;
            }
            return;
        }
        match &mut self.mapper {
            Mapper::Nrom => {}
            Mapper::Cnrom { conflicts } => {
                let bank = if *conflicts {
                    value & self.cpu_read(addr, 0)
                } else {
                    value
                };
                let base = (usize::from(bank) << 13) & (self.chr.len() - 1);
                self.chr_base = std::array::from_fn(|i| base | (i << 10));
            }
            Mapper::Mmc3(m) => match addr & 0xe001 {
                0x8000 => {
                    m.select = value;
                    if self.mmc6 && value & 0x20 == 0 {
                        self.ram_control = 0;
                    }
                    self.map_mmc3();
                }
                0x8001 => {
                    m.banks[usize::from(m.select & 7)] = value;
                    self.map_mmc3();
                }
                0xa000 if !m.fixed_mirroring => self.vertical = value & 1 == 0,
                0xa001 if !self.mmc6 || m.select & 0x20 != 0 => self.ram_control = value,
                0xc000 => m.latch = value,
                0xc001 => m.request_reload(),
                0xe000 => {
                    m.enabled = false;
                    m.pending = false;
                }
                0xe001 => m.enabled = true,
                _ => {}
            },
        }
    }

    #[inline]
    fn pattern(&self, addr: u16) -> usize {
        self.chr_base[usize::from(addr >> 10)] | usize::from(addr & 0x3ff)
    }

    #[inline]
    fn nametable(&self, addr: u16) -> usize {
        usize::from(if self.ciram.len() == 4096 {
            addr & 0xfff
        } else if self.vertical {
            addr & 0x7ff
        } else {
            ((addr >> 1) & 0x400) | (addr & 0x3ff)
        })
    }

    #[inline]
    pub(crate) fn ppu_read(&self, addr: u16) -> u8 {
        match addr & 0x3fff {
            a @ 0..=0x1fff => self.chr[self.pattern(a)],
            a @ 0x2000..=0x3eff => self.ciram[self.nametable(a)],
            _ => 0,
        }
    }

    #[inline]
    pub(crate) fn ppu_write(&mut self, addr: u16, value: u8) {
        match addr & 0x3fff {
            a @ 0..=0x1fff if self.chr_ram => {
                let i = self.pattern(a);
                self.chr_version += u64::from(self.chr[i] != value);
                self.chr[i] = value;
            }
            a @ 0x2000..=0x3eff => {
                let i = self.nametable(a);
                self.ciram[i] = value;
            }
            _ => {}
        }
    }

    /// One pattern table as the board maps it now, in four windows of 1 KiB.
    #[inline]
    pub(crate) fn pattern_table(&self, high: bool) -> [&Tiles; 4] {
        let first = if high { 4 } else { 0 };
        std::array::from_fn(|i| {
            let base = self.chr_base[first + i];
            let (tiles, _) = self.chr[base..base + 1024].as_chunks();
            tiles.as_array().expect("1 KiB of patterns")
        })
    }

    /// The patterns that the board shows now. Equal answers mean equal patterns.
    pub(crate) fn patterns(&self) -> ([usize; 8], u64) {
        (self.chr_base, self.chr_version)
    }

    /// Both planes of one tile.
    #[inline]
    pub(crate) fn tile(&self, high: bool, name: u8) -> &[u8; 16] {
        let window = usize::from(name >> 6) | if high { 4 } else { 0 };
        let start = self.chr_base[window] | usize::from(name & 63) << 4;
        self.chr[start..start + 16]
            .as_array()
            .expect("sixteen bytes")
    }

    /// The memory behind each of the four logical nametables.
    #[inline]
    pub(crate) fn nametables(&self) -> [&[u8; 1024]; 4] {
        std::array::from_fn(|i| {
            let base = self.nametable((i as u16) << 10);
            self.ciram[base..base + 1024]
                .as_array()
                .expect("1 KiB of names and attributes")
        })
    }

    #[inline]
    pub(crate) fn observe(&mut self, addr: u16, dot: u64) {
        if let Mapper::Mmc3(m) = &mut self.mapper {
            m.observe(addr, dot);
        }
    }

    #[inline]
    pub(crate) fn irq(&self) -> bool {
        matches!(&self.mapper, Mapper::Mmc3(m) if m.pending)
    }

    #[inline]
    pub(crate) fn irq_enabled(&self) -> bool {
        matches!(&self.mapper, Mapper::Mmc3(m) if m.enabled)
    }

    #[inline]
    pub(crate) fn clocks_irq(&self) -> bool {
        matches!(self.mapper, Mapper::Mmc3(_))
    }
}
