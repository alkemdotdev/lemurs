//! Inspect the replay engine at CPU instruction boundaries in a browser worker.
mod movie;
use lemurs_nes_tetanes::Nes;
pub use movie::{MovieInputs, MoviePlayer};
use tetanes_core::{
    cart::NesHeader,
    control_deck::{Clocked, ControlDeck},
    input::{JoypadBtnState, Player},
};
#[cfg(target_arch = "wasm32")]
use wasm_bindgen::prelude::*;

/// A checkpoint includes the partially rendered frame and any in-flight controller reads.
#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
#[derive(Clone)]
pub struct Core {
    deck: ControlDeck,
    cycles: u64,
}

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
#[derive(Debug, PartialEq)]
pub struct Registers {
    pub pc: u16,
    pub a: u8,
    pub x: u8,
    pub y: u8,
    pub p: u8,
    pub sp: u8,
    pub cycles: f64,
    pub frame: u32,
    pub scanline: u16,
    pub dot: u16,
    pub ctrl: u8,
    pub mask: u8,
    pub status: u8,
}

#[cfg_attr(target_arch = "wasm32", wasm_bindgen)]
impl Core {
    #[cfg_attr(target_arch = "wasm32", wasm_bindgen(constructor))]
    pub fn new(rom: &[u8]) -> Result<Self, String> {
        // The core sizes its allocations from the header before reading the banks.
        let header = NesHeader::load(&mut &rom[..]).map_err(|e| e.to_string())?;
        let size = 16
            + usize::from(header.prg_rom_banks) * 16384
            + usize::from(header.chr_rom_banks) * 8192;
        if rom.len().max(size) > 8 * 1024 * 1024 {
            return Err("Cartridge exceeds 8 MiB.".into());
        }
        if header.prg_rom_banks == 0 || rom.len() < size {
            return Err(format!(
                "Missing cartridge data. Expected {size} bytes including at least one PRG bank, got {}.",
                rom.len()
            ));
        }
        let deck = Nes::new(rom).map_err(|e| e.to_string())?.into_deck();
        let cycles = u64::from(deck.bus().cpu.cycle);
        Ok(Self { deck, cycles })
    }

    pub fn checkpoint(&self) -> Self {
        self.clone()
    }

    /// Run until the next frame or the first matching instruction boundary.
    /// -1 disables a breakpoint. A PC hit takes priority over a simultaneous RAM change.
    pub fn frame(&mut self, p1: u8, p2: u8, pc: i32, watch: i32) -> Result<u8, String> {
        if !(-1..=65535).contains(&pc) || !(-1..=2047).contains(&watch) {
            return Err("Expected a 16-bit PC or a work RAM address from $0000 to $07FF.".into());
        }
        let watched = usize::try_from(watch)
            .ok()
            .map(|i| (i, self.deck.wram()[i]));
        self.buttons(p1, p2);
        let result = if pc == -1 && watched.is_none() {
            self.deck.clock_frame()
        } else {
            self.deck.clock_frame_until(|bus| {
                i32::from(bus.cpu.pc) == pc || watched.is_some_and(|(i, old)| bus.wram[i] != old)
            })
        };
        self.count_cycles();
        match result.map_err(|e| e.to_string())? {
            Clocked::Complete => Ok(0),
            Clocked::Stopped if i32::from(self.deck.bus().cpu.pc) == pc => Ok(1),
            Clocked::Stopped => Ok(2),
            other => Err(format!("Incomplete frame: {other:?}")),
        }
    }

    pub fn instruction(&mut self, p1: u8, p2: u8) -> Result<(), String> {
        self.buttons(p1, p2);
        // TetaNES tests this predicate after each instruction, including the
        // one that ends a frame. This keeps the same frame accounting as play.
        let result = self.deck.clock_frame_until(|_| true);
        self.count_cycles();
        result.map(|_| ()).map_err(|e| e.to_string())
    }

    pub fn ram(&self) -> Vec<u8> {
        self.deck.wram().to_vec()
    }

    pub fn rgba(&self) -> Vec<u8> {
        // An instruction stop and its resume share a display frame. Bypass
        // the deck’s per-frame cache so both snapshots see the latest pixels.
        let mut pixels = vec![255; tetanes_core::video::Frame::SIZE];
        self.deck
            .frame_buffer_into(pixels.as_mut_slice().try_into().unwrap());
        pixels
    }

    pub fn peek(&self, address: u16) -> u8 {
        self.deck.bus().peek(address)
    }

    /// Linear preview beginning at the next instruction, without following jumps.
    pub fn disassembly(&self) -> Vec<String> {
        let bus = self.deck.bus();
        let mut pc = bus.cpu.pc;
        (0..6)
            .map(|_| bus.disassemble(&mut pc).to_string())
            .collect()
    }

    pub fn registers(&self) -> Registers {
        let bus = self.deck.bus();
        let cpu = &bus.cpu;
        let ppu = &bus.ppu;
        // PPUCTRL is write-only. Its low bits share the temporary scroll
        // address and can change after a PPUADDR write.
        let ctrl = ((ppu.scroll.t >> 10) as u8 & 3)
            | (u8::from(ppu.ctrl_vram_increment) << 2)
            | (u8::from(ppu.ctrl_spr_select != 0) << 3)
            | (u8::from(ppu.ctrl_bg_select != 0) << 4)
            | (u8::from(ppu.ctrl_spr_height == 16) << 5)
            | (ppu.ctrl_master_slave << 6)
            | (u8::from(ppu.ctrl_nmi_enabled) << 7);
        Registers {
            pc: cpu.pc,
            a: cpu.acc,
            x: cpu.x,
            y: cpu.y,
            p: cpu.status.bits(),
            sp: cpu.sp,
            cycles: self.cycles as f64,
            frame: self.deck.frame_number(),
            scanline: ppu.scanline,
            dot: ppu.cycle,
            ctrl,
            mask: ppu.mask_bits.bits(),
            status: ppu.peek_status(),
        }
    }
}

impl Core {
    fn buttons(&mut self, p1: u8, p2: u8) {
        for (player, mask) in [(Player::One, p1), (Player::Two, p2)] {
            self.deck.joypad_mut(player).buttons = JoypadBtnState::from_bits_retain(mask.into());
        }
    }

    fn count_cycles(&mut self) {
        // Each call advances at most one frame, so at most one 32-bit rollover.
        self.cycles += u64::from(self.deck.bus().cpu.cycle.wrapping_sub(self.cycles as u32));
    }
}
