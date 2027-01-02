//! The memories of a UM6578. `Boards/Um6578.lean` numbers the registers, and
//! `Um6578.lean` has the same functions.
use super::{Board, Memory};

const OUTER: usize = 8;
const PATTERN_BANK: usize = 9;
const ENHANCED: usize = 10;
const WANTS_RESET: usize = 11;
const HAS_DRAM: usize = 12;
/// Bytes of the RAM on the chip in front of the CPU's share.
const VIDEO_RAM: usize = 10240;

impl Board {
    /// Whether the program has unlocked the enhanced mode.
    pub(crate) fn is_enhanced(&self) -> bool {
        self.core.r[ENHANCED] != 0
    }

    pub(crate) fn wants_reset(&self) -> bool {
        self.core.r[WANTS_RESET] != 0
    }

    /// The chip behind an address of the 64 KiB video bus, and the place in it.
    fn video_place(&self, a: u16) -> Option<(Memory, usize)> {
        let patterns = self.chips.bytes[Memory::ChrRam as usize].len();
        match usize::from(a) {
            a if a < VIDEO_RAM => Some((Memory::Inner, a)),
            a if a >= 0x8000 && patterns != 0 => {
                let bank = self.core.r[PATTERN_BANK] as usize;
                Some((Memory::ChrRam, (bank << 15 | a & 0x7fff) % patterns))
            }
            _ => None,
        }
    }

    pub(crate) fn video_bus_read(&self, a: u16) -> u8 {
        self.video_place(a).map_or(a as u8, |(memory, place)| {
            self.chips.bytes[memory as usize][place]
        })
    }

    pub(crate) fn video_bus_write(&mut self, a: u16, value: u8) {
        if let Some((memory, place)) = self.video_place(a) {
            self.chips.bytes[memory as usize][place] = value;
        }
    }

    /// The CPU's RAM from $0800 to $1FFF.
    pub(crate) fn upper_ram(&mut self, a: u16) -> &mut u8 {
        let place = VIDEO_RAM + usize::from(a) - 0x800;
        &mut self.chips.bytes[Memory::Inner as usize][place]
    }

    /// One byte of the 1 MiB behind the program banks.
    pub(crate) fn program_space(&self, place: u32) -> u8 {
        let in_dram = self.core.r[HAS_DRAM] != 0 && place >= 0x80000;
        let (memory, place) = if in_dram {
            (Memory::Work, place - 0x80000)
        } else {
            (Memory::Prg, place | self.core.r[OUTER] << 20)
        };
        let chip = &self.chips.bytes[memory as usize];
        chip.get(place as usize % chip.len().max(1))
            .copied()
            .unwrap_or(0)
    }
}
