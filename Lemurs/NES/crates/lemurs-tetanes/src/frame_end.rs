//! Instruction-boundary observations for comparison with the NTSC Lean console.
use super::Nes;

/// Sample after a completed step. All eight bits of the emulator's status byte survive.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct FrameEnd {
    pub pc: u16,
    pub cycles: u32,
    pub scanline: u16,
    pub dot: u16,
    pub a: u8,
    pub x: u8,
    pub y: u8,
    pub p: u8,
    pub sp: u8,
}

impl Nes {
    /// Align master clock phase and initial odd-frame parity with the Lean model.
    /// Advance neither the CPU instruction stream nor the number of inputs consumed.
    pub fn new_aligned(rom: &[u8]) -> Result<Self, tetanes_core::control_deck::Error> {
        let mut nes = Self::new(rom)?;
        let bus = nes.0.bus_mut();
        bus.cpu.master_clock += 1;
        bus.ppu.frame.increment();
        Ok(nes)
    }

    /// Read the registers and clocks without a bus access or an extra cycle.
    pub fn frame_end(&self) -> FrameEnd {
        let bus = self.0.bus();
        let cpu = &bus.cpu;
        FrameEnd {
            pc: cpu.pc,
            cycles: cpu.cycle,
            scanline: bus.ppu.scanline,
            dot: bus.ppu.cycle,
            a: cpu.acc,
            x: cpu.x,
            y: cpu.y,
            p: cpu.status.bits(),
            sp: cpu.sp,
        }
    }
}
