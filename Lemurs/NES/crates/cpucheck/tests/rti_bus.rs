//! Synthetic MMIO probe for TetaNES's RTI dummy reads; no game image is used.
use lemurs_nes_cpucheck::nrom::Nrom256;
use tetanes_core::{
    cpu::{IrqFlags, Status},
    input::Player,
};

const APU_STATUS: u16 = 0x4015;
const CONTROLLER_ONE: u16 = 0x4016;
const RTI: u8 = 0x40;

#[test]
fn rti_controller_read_discrepancy() {
    let mut deck = Nrom256::program(&[])
        .unwrap()
        .load("rti-bus-probe")
        .expect("load synthetic NROM");
    let bus = deck.bus_mut();
    bus.cpu.pc = APU_STATUS;
    bus.cpu.sp = 0xfd;
    bus.cpu.status = Status::I;
    bus.cpu.irq_flags = IrqFlags::empty();
    bus.apu.frame_counter.irq_pending = true;
    let joy = bus.input.joypad_mut(Player::One);
    joy.index = 0;
    joy.strobe = false;
    assert_eq!(bus.peek(APU_STATUS), RTI, "RTI opcode from APU status");

    let mut one_read = bus.clone();
    one_read.read(CONTROLLER_ONE);
    assert_eq!(one_read.input.joypad(Player::One).index, 1);
    let mut held_strobe = bus.clone();
    held_strobe.input.joypad_mut(Player::One).strobe = true;
    held_strobe.read(CONTROLLER_ONE);
    assert_eq!(held_strobe.input.joypad(Player::One).index, 0);

    let start = bus.cpu.cycle;
    bus.clock_instr();
    assert_eq!(bus.cpu.cycle - start, 6);
    assert_eq!(
        bus.input.joypad(Player::One).index,
        2,
        "TetaNES 1.0.0 RTI reads $4016 twice; the modeled sequence reads it once"
    );
}
