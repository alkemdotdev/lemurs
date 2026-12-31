//! Synthetic NROM-256 cartridges for CPU and bus probes.
//! Callers use CPU addresses. Only this module handles iNES layout.

use tetanes_core::control_deck::{Config, ControlDeck};

const HEADER_LEN: usize = 16;
const PRG_LEN: usize = 32 * 1024;
const CHR_LEN: usize = 8 * 1024;
const RESET_VECTOR: u16 = 0xfffc;

pub struct Nrom256 {
    image: Vec<u8>,
}

impl Nrom256 {
    /// First CPU address backed by program ROM.
    pub const START: u16 = 0x8000;

    /// A zero-filled cartridge with a reset vector pointing into program ROM.
    pub fn new(entry: u16) -> Result<Self, String> {
        if entry < Self::START {
            return Err(format!("reset target ${entry:04X} is outside NROM"));
        }
        let mut image = vec![0; HEADER_LEN + PRG_LEN + CHR_LEN];
        // Mapper 0, two 16 KiB PRG banks and one 8 KiB CHR bank.
        image[..6].copy_from_slice(b"NES\x1a\x02\x01");
        let reset = HEADER_LEN + usize::from(RESET_VECTOR - Self::START);
        image[reset..reset + 2].copy_from_slice(&entry.to_le_bytes());
        Ok(Self { image })
    }

    /// Place a short program at the reset entry.
    pub fn program(code: &[u8]) -> Result<Self, String> {
        let mut cart = Self::new(Self::START)?;
        cart.write_prg(Self::START, code)?;
        Ok(cart)
    }

    /// Install fixture bytes without allowing a partial write or a changed reset vector.
    pub fn write_prg(&mut self, address: u16, bytes: &[u8]) -> Result<(), String> {
        let start = usize::from(address);
        let end = start.saturating_add(bytes.len());
        if address < Self::START || end > usize::from(u16::MAX) + 1 {
            return Err(format!("write at ${address:04X} extends outside NROM"));
        }
        let vector = usize::from(RESET_VECTOR);
        if start < vector + 2 && end > vector && !bytes.is_empty() {
            return Err("program overlaps the reset vector".into());
        }
        let offset = HEADER_LEN + start - usize::from(Self::START);
        self.image[offset..offset + bytes.len()].copy_from_slice(bytes);
        Ok(())
    }

    /// Drive the PPU latch during warm-up. Loop over LDA $2002 / LDA #0 / JMP
    /// $8005 across the pre-render line. Pass zero for a matched control.
    pub fn latch_probe(drive: u8) -> Result<Self, String> {
        Self::program(&[
            0xa9, drive, 0x8d, 0, 0x20, 0xad, 2, 0x20, 0xa9, 0, 0x4c, 5, 0x80,
        ])
    }

    /// The complete iNES image, including the reset vector and CHR bank.
    pub fn into_image(self) -> Vec<u8> {
        self.image
    }

    /// Boot a fresh TetaNES instance with no save directory.
    pub fn load(self, name: &str) -> Result<ControlDeck, String> {
        let mut deck = ControlDeck::with_config(Config::default().with_sram_dir(None));
        deck.load_rom(name, &mut self.image.as_slice())
            .map_err(|e| e.to_string())?;
        Ok(deck)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reset_and_program_use_cpu_addresses() {
        let mut cart = Nrom256::new(0x80fd).unwrap();
        cart.write_prg(0x80fd, &[0xa9, 0x42]).unwrap();
        cart.write_prg(0xffff, &[0xab]).unwrap();
        let mut deck = cart.load("reset-entry").unwrap();
        assert_eq!(deck.bus_mut().cpu.pc, 0x80fd);
        assert_eq!(deck.bus_mut().peek(0xffff), 0xab);
        deck.clock_instr().unwrap();
        assert_eq!(deck.bus_mut().cpu.acc, 0x42);
    }

    #[test]
    fn invalid_writes_leave_the_cartridge_unchanged() {
        assert!(Nrom256::new(0x7fff).is_err());
        let mut cart = Nrom256::program(&[0xea]).unwrap();
        let initial = cart.image.clone();
        for address in [0x7fff, 0xfffb, 0xfffc, 0xfffd, 0xffff] {
            assert!(cart.write_prg(address, &[0x55, 0xaa]).is_err());
        }
        assert_eq!(cart.image, initial);
    }
}
