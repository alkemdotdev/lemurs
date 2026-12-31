use super::Nes;

impl Nes {
    /// Execute one opcode. TetaNES includes interrupt entry in that same step.
    /// Report only a new entry, since the core retains its last vector until cleared.
    pub fn step_instruction(&mut self) -> Result<bool, tetanes_core::control_deck::Error> {
        // TetaNES 1.0.0 compares two u32 master clocks in ppu_clock_to.
        // Unlike frame stepping, clock_instr can run indefinitely without
        // clock_sync. Shift the common origin before PPU + divider can wrap,
        // leaving half the range for the next opcode, DMA and interrupt.
        // clock_sync itself would also finish a pending dot and flush audio.
        const HALF_RANGE: u32 = 1 << 31;
        let bus = self.0.bus_mut();
        if bus.ppu.master_clock >= HALF_RANGE {
            bus.cpu.master_clock -= HALF_RANGE;
            bus.ppu.master_clock -= HALF_RANGE;
        }
        self.0.clear_interrupt();
        self.0.clock_instr()?;
        Ok(self.0.interrupt_taken().is_some())
    }

    /// Observe the PPU data latch without a port read.
    pub fn ppu_latch(&self) -> u8 {
        self.0.bus().ppu.open_bus
    }
}
