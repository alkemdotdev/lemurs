//! Check the time of the next event against single cycles, and waits that end
//! on a flag.
use super::super::{Devices, Read};
use crate::{Machine, Output};

struct Random(u32);

impl Random {
    fn next(&mut self) -> u32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        self.0
    }
    fn below(&mut self, n: u32) -> u32 {
        self.next() % n
    }
}

fn console(mmc3: bool) -> Devices {
    let mut image = vec![0xea; 40_976];
    image[..16].copy_from_slice(b"NES\x1a\x02\x01\0\0\0\0\0\0\0\0\0\0");
    image[6] = if mmc3 { 0x40 } else { 0 };
    let mut bus = Devices::new(&image).unwrap();
    for _ in 0..30_000 {
        read(&mut bus, 0x8000);
    }
    bus
}

fn read(bus: &mut Devices, addr: u16) {
    bus.read_cycle::<false, false>(addr, addr, Read::Cpu);
}

fn write(bus: &mut Devices, addr: u16, value: u8) {
    bus.write_cycle::<false, false>(addr, value);
}

/// Step single reads until a pin, a halt request or the picture count changes.
fn first_event(bus: &Devices) -> u32 {
    let mut bus = bus.clone();
    let (nmi, irq, pictures) = (bus.nmi, bus.irq, bus.completed());
    for cycle in 0.. {
        if bus.apu.fetch().is_some() || bus.apu.abort_halt() {
            return cycle;
        }
        read(&mut bus, 0x8000);
        if (bus.nmi, bus.irq, bus.completed()) != (nmi, irq, pictures) {
            return cycle;
        }
    }
    unreachable!()
}

/// Registers that move an event, each with a random value.
fn disturb(bus: &mut Devices, r: &mut Random, mmc3: bool) {
    let value = r.next() as u8;
    match r.below(if mmc3 { 22 } else { 16 }) {
        0..3 => write(bus, 0x2000, value),
        3..6 => write(bus, 0x2001, value),
        6 => read(bus, 0x2002),
        7..9 => write(bus, 0x4010, value | [0, 15][r.below(2) as usize]),
        9 => write(bus, 0x4013, value & 1),
        10..13 => write(bus, 0x4015, value),
        13 => read(bus, 0x4015),
        14..16 => write(bus, 0x4017, value),
        16 => write(bus, 0xc000, value & 15),
        17 => write(bus, 0xc001, value),
        18 => write(bus, 0xe000, value),
        19..21 => write(bus, 0xe001, value),
        _ => write(bus, 0x2006, value),
    }
}

#[test]
fn predicted_events_are_exact_on_nrom_and_never_late_on_mmc3() {
    for mmc3 in [false, true] {
        let (mut checked, mut exact) = (0, 0);
        for seed in 1..=10u32 {
            let mut r = Random(seed.wrapping_mul(0x9e37_79b9) | 1);
            let mut bus = console(mmc3);
            for _ in 0..250 {
                for _ in 0..r.below(4) {
                    disturb(&mut bus, &mut r, mmc3);
                }
                // Most states should sit near an edge of the beam or the sequencer.
                for _ in 0..match r.below(8) {
                    0..4 => r.below(12),
                    4..7 => r.below(900),
                    _ => r.below(29_000),
                } {
                    bus.begin(false);
                    bus.read_held_cycle::<false, false>(0x8000, 0x8000);
                }
                let quiet = bus.quiet_video().min(bus.quiet_sound());
                let event = first_event(&bus);
                let at = (bus.ppu.scanline, bus.ppu.dot, bus.cycles);
                assert!(quiet <= event, "seed {seed} at {at:?}: {quiet} > {event}");
                checked += 1;
                exact += u32::from(quiet == event);
            }
        }
        println!("MMC3 {mmc3}: {exact} of {checked} predictions were exact");
        // An NROM board has no other source of events. MMC3 may stop early.
        assert!(if mmc3 {
            exact * 2 > checked
        } else {
            exact == checked
        });
    }
}

/// Wait for sprite zero, count the hit in $10, then count the laps in $11 until
/// the flag falls. The background is opaque. The sprite shows its left column.
fn sprite_zero_cartridge(x: u8, wait: &[u8]) -> Vec<u8> {
    let mut code = vec![0x78, 0xa9, 0x40, 0x8d, 0x17, 0x40];
    for _ in 0..2 {
        code.extend([0x2c, 2, 0x20, 0x10, 0xfb]); // BIT $2002, BPL
    }
    for byte in [50, 1, 0, x] {
        code.extend([0xa9, byte, 0x8d, 4, 0x20]); // LDA #byte, STA $2004
    }
    code.extend([0xa9, 0x1e, 0x8d, 1, 0x20]); // LDA #$1E, STA $2001
    let start = 0x8000 + code.len() as u16;
    code.extend([0xe6, 0x11, 0x2c, 2, 0x20, 0x70, 0xf9]); // INC $11, BIT $2002, BVS
    code.extend(wait);
    code.extend([0xe6, 0x10, 0x4c, start as u8, (start >> 8) as u8]); // INC $10, JMP
    let mut image = vec![0; 40_976];
    image[..6].copy_from_slice(b"NES\x1a\x02\x01");
    image[16..16 + code.len()].copy_from_slice(&code);
    image[16 + 0x7ffc..16 + 0x7ffe].copy_from_slice(&[0, 0x80]);
    let (background, sprite) = image[32_784..].split_at_mut(16);
    background.fill(0xff);
    sprite[..8].fill(0x80);
    image
}

#[test]
fn a_wait_for_sprite_zero_ends_on_the_right_poll() {
    // A lap of 7 to 11 cycles takes up to 33 dots. Move the sprite by as many
    // pixels, so that it meets the background on every dot of a polling cycle.
    let waits: [&[u8]; 3] = [
        &[0x2c, 2, 0x20, 0x50, 0xfb],             // BIT $2002, BVC
        &[0xad, 2, 0x20, 0x29, 0x40, 0xf0, 0xf9], // LDA $2002, AND #$40, BEQ
        &[0xad, 2, 0x20, 0x0a, 0xea, 0x10, 0xf9], // LDA $2002, ASL, NOP, BPL
    ];
    for wait in waits {
        for x in 100..140 {
            let image = sprite_zero_cartridge(x, wait);
            let mut scalar = Machine::load(&image).unwrap();
            let mut event_driven = Machine::load_event_driven(&image).unwrap();
            for picture in 0..6 {
                let a = scalar.advance([0; 2], Output::State).unwrap();
                let b = event_driven.advance([0; 2], Output::State).unwrap();
                assert_eq!(
                    (a.cycles, a.pc, a.registers, a.ram),
                    (b.cycles, b.pc, b.registers, b.ram),
                    "sprite at {x}, wait {wait:02x?}, picture {picture}"
                );
            }
            assert_eq!(scalar.bus.ram()[0x10], 4, "one hit in each drawn picture");
        }
    }
}

#[test]
fn the_executor_follows_work_ram_protection() {
    let store = |addr: u16, value: u8| [0xa9, value, 0x8d, addr as u8, (addr >> 8) as u8];
    let keep = |zero_page: u8| [0xad, 0, 0x60, 0x85, zero_page]; // LDA $6000, STA
    let mut code = vec![];
    for step in [
        store(0xa001, 0x80), // enabled
        store(0x6000, 0x11),
        store(0xa001, 0xc0), // protected
        store(0x6000, 0x22),
        keep(0x10),
        store(0xa001, 0), // disabled, so the last operand byte stays on the bus
        store(0x6000, 0x33),
        keep(0x11),
        store(0xa001, 0x80),
        keep(0x12),
    ] {
        code.extend(step);
    }
    let end = 0x8000 + code.len() as u16;
    code.extend([0x4c, end as u8, (end >> 8) as u8]);
    let mut image = vec![0; 40_976];
    image[..7].copy_from_slice(b"NES\x1a\x02\x01\x40");
    image[16..16 + code.len()].copy_from_slice(&code);
    image[16 + 0x7ffc..16 + 0x7ffe].copy_from_slice(&[0, 0x80]);
    for load in [Machine::load, Machine::load_event_driven] {
        let mut machine = load(&image).unwrap();
        machine.advance([0; 2], Output::State).unwrap();
        assert_eq!(machine.bus.ram()[0x10..0x13], [0x11, 0x60, 0x11]);
        assert_eq!(machine.cartridge_ram()[0], 0x11);
    }
}

/// An MMC3 cartridge with a program at $8000 and an interrupt handler at $E000.
/// Bank $9000 can serve as a page of sprites.
fn mmc3_cartridge(program: &[u8], handler: &[u8]) -> Vec<u8> {
    let mut code = vec![0x78, 0xa2, 0xff, 0x9a, 0xa9, 0x40, 0x8d, 0x17, 0x40];
    for _ in 0..2 {
        code.extend([0x2c, 2, 0x20, 0x10, 0xfb]); // BIT $2002, BPL
    }
    code.extend(program);
    let end = 0x8000 + code.len() as u16;
    code.extend([0x4c, end as u8, (end >> 8) as u8]);
    let mut image = vec![0; 40_976];
    image[..7].copy_from_slice(b"NES\x1a\x02\x01\x40");
    image[16..16 + code.len()].copy_from_slice(&code);
    image[16 + 0x6000..16 + 0x6000 + handler.len()].copy_from_slice(handler);
    image[16 + 0x7ffc..16 + 0x8000].copy_from_slice(&[0, 0x80, 0, 0xe0]);
    image
}

#[test]
fn an_access_that_raises_a12_interrupts_on_time() {
    // LDA $2007 steps the address from $0FFF to $1000 in its own cycle. A write
    // to $2006 does so two dots later. Either way INX runs once before service.
    for last in [[0xad, 7, 0x20], [0x8d, 6, 0x20]] {
        // Count to zero, enable the interrupt and keep A12 low for a while.
        let mut program = vec![0xa9, 0, 0x8d, 0, 0xc0, 0x8d, 1, 0xc0, 0x8d, 1, 0xe0];
        program.extend([0xa9, 0x0f, 0x8d, 6, 0x20, 0xa9, 0xff, 0x8d, 6, 0x20]);
        if last[0] == 0x8d {
            program.extend([0xa9, 0x10, 0x8d, 6, 0x20, 0xa9, 0]);
        }
        program.extend([0xa2, 0, 0x58]); // LDX #0, CLI
        program.extend(last);
        program.extend([0xe8; 8]);
        // STX $10, acknowledge, RTI
        let image = mmc3_cartridge(&program, &[0x86, 0x10, 0x8d, 0, 0xe0, 0x40]);
        let served = [Machine::load, Machine::load_event_driven].map(|load| {
            let mut machine = load(&image).unwrap();
            for _ in 0..3 {
                machine.advance([0; 2], Output::State).unwrap();
            }
            machine.bus.ram()[0x10]
        });
        assert_eq!(served, [1, 1], "after opcode ${:02x}", last[0]);
    }
}

#[test]
fn sprite_dma_moves_the_mapper_interrupt_of_tall_sprites() {
    // Only tall sprites with odd tiles reach the high pattern table and clock the
    // counter. Swap two pages of sprites in every vertical blank.
    let mut program = vec![0xa9, 20, 0x8d, 0, 0xc0, 0x8d, 1, 0xc0, 0x8d, 1, 0xe0, 0x58];
    program.extend([0xa9, 0x20, 0x8d, 0, 0x20, 0xa9, 0x18, 0x8d, 1, 0x20]);
    // INC $13, BIT $2002, BPL, then swap the page, DMA and wait again.
    program.extend([0xe6, 0x13, 0x2c, 2, 0x20, 0x10, 0xf9]);
    program.extend([
        0xa5, 0x11, 0x49, 1, 0x85, 0x11, 0x09, 0x90, 0x8d, 0x14, 0x40,
    ]);
    program.extend([0xb8, 0x50, 0xeb]); // CLV, BVC
    // INC $10, LDX $10, LDA $13, STA $0300,X, acknowledge, enable, RTI
    let handler = [
        0xe6, 0x10, 0xa6, 0x10, 0xa5, 0x13, 0x9d, 0, 3, 0x8d, 0, 0xe0, 0x8d, 1, 0xe0, 0x40,
    ];
    let mut image = mmc3_cartridge(&program, &handler);
    for (page, tile) in [(0x1000, 0), (0x1100, 1)] {
        for (i, sprite) in image[16 + page..][..256]
            .as_chunks_mut::<4>()
            .0
            .iter_mut()
            .enumerate()
        {
            *sprite = [(i * 3) as u8, tile, 0, i as u8];
        }
    }
    let mut scalar = Machine::load(&image).unwrap();
    let mut event_driven = Machine::load_event_driven(&image).unwrap();
    for picture in 0..12 {
        let a = scalar.advance([0; 2], Output::State).unwrap();
        let b = event_driven.advance([0; 2], Output::State).unwrap();
        let (a, b) = ((a.cycles, a.pc, a.ram), (b.cycles, b.pc, b.ram));
        assert!(a == b, "picture {picture}");
    }
    assert!(scalar.bus.ram()[0x10] > 10, "the interrupt ran");
}

/// Play pictures on both engines and compare what a caller sees.
fn compare_pictures(image: &[u8], pictures: usize, label: &str) {
    let mut scalar = Machine::load(image).unwrap();
    let mut event_driven = Machine::load_event_driven(image).unwrap();
    for picture in 0..pictures {
        let [a, b] = [&mut scalar, &mut event_driven].map(|machine| {
            let frame = machine.advance([0; 2], Output::State)?;
            Ok::<_, String>((frame.cycles, frame.pc, frame.registers, *frame.ram))
        });
        assert!(a == b, "{label}, picture {picture}");
    }
}

#[test]
fn a_lap_whose_polls_disagree_does_not_repeat() {
    // The first poll reads the vertical blank flag and clears it. The second one
    // leaves every register as the lap before it did, but this lap was longer.
    for second in [&[0x2c, 2, 0x20][..], &[0xad, 2, 0x20, 0x29, 0x80]] {
        let mut wait = vec![0xad, 2, 0x20, 0x29, 0x80, 0xf0, 0xf9]; // LDA, AND #$80, BEQ
        wait.extend(second);
        let mut code = vec![0x78, 0xa9, 0x40, 0x8d, 0x17, 0x40, 0xa9, 0];
        let top = 0x8000 + code.len() as u16;
        code.extend(wait);
        code.extend([0xa9, 0, 0x4c, top as u8, (top >> 8) as u8]); // LDA #0, JMP
        let mut image = vec![0; 40_976];
        image[..6].copy_from_slice(b"NES\x1a\x02\x01");
        image[16..16 + code.len()].copy_from_slice(&code);
        image[16 + 0x7ffc..16 + 0x7ffe].copy_from_slice(&[0, 0x80]);
        compare_pictures(&image, 12, &format!("second poll {second:02x?}"));
    }
}

#[test]
fn a_picture_after_a_jam_serves_an_interrupt_once() {
    for delay in 30..42 {
        let mut code = vec![0x78, 0xa2, 0xff, 0x9a, 0xa9, 0x40, 0x8d, 0x17, 0x40];
        for _ in 0..2 {
            code.extend([0x2c, 2, 0x20, 0x10, 0xfb]); // BIT $2002, BPL
        }
        code.extend([0xa9, 0x80, 0x8d, 0, 0x20]); // enable NMI, then wait for a picture
        code.extend([0xa0, 23, 0xa2, 0, 0xca, 0xd0, 0xfd, 0x88, 0xd0, 0xf8]);
        code.extend([0xa2, delay, 0xca, 0xd0, 0xfd, 0xea, 0xea, 0xea, 0x02]); // and jam
        let end = 0x8000 + code.len() as u16;
        code.extend([0x4c, end as u8, (end >> 8) as u8]);
        let mut image = vec![0; 40_976];
        image[..6].copy_from_slice(b"NES\x1a\x02\x01");
        image[16..16 + code.len()].copy_from_slice(&code);
        image[16 + 0x1000..16 + 0x1003].copy_from_slice(&[0xe6, 0x10, 0x40]); // INC $10, RTI
        image[16 + 0x7ffa..16 + 0x8000].copy_from_slice(&[0, 0x90, 0, 0x80, 0, 0x90]);
        compare_pictures(&image, 8, &format!("delay {delay}"));
    }
}

#[test]
fn a_data_read_in_vertical_blank_brings_the_mapper_interrupt_forward() {
    // Rendering is on, so the chip has predicted the interrupt of the next picture.
    // LDA $2007 then steps the address from $0FFF to $1000 and clocks the counter
    // once more, which moves that interrupt up by a line.
    let mut program = vec![0xa9, 8, 0x8d, 0, 0x20, 0xa9, 0x1e, 0x8d, 1, 0x20];
    program.extend([0xa9, 100, 0x8d, 0, 0xc0, 0x8d, 1, 0xc0]); // latch, reload
    program.extend([0x2c, 2, 0x20, 0x10, 0xfb]); // BIT $2002, BPL
    program.extend([0x8d, 0, 0xe0, 0x8d, 1, 0xe0]); // acknowledge, enable
    program.extend([0xa9, 0x0f, 0x8d, 6, 0x20, 0xa9, 0xff, 0x8d, 6, 0x20]);
    program.extend([0xea; 12]);
    program.extend([0xad, 7, 0x20, 0xa2, 0, 0xa0, 0, 0x58]); // LDA $2007, LDX, LDY, CLI
    program.extend([0xe8, 0xd0, 0xfd, 0xc8, 0xd0, 0xfa]); // INX, BNE, INY, BNE
    // STX $10, STY $11, INC $12, acknowledge, RTI
    let handler = [0x86, 0x10, 0x84, 0x11, 0xe6, 0x12, 0x8d, 0, 0xe0, 0x40];
    let image = mmc3_cartridge(&program, &handler);
    let [expected, served] = [Machine::load, Machine::load_event_driven].map(|load| {
        let mut machine = load(&image).unwrap();
        for _ in 0..5 {
            machine.advance([0; 2], Output::State).unwrap();
        }
        machine.bus.ram()[0x10..0x13].to_vec()
    });
    assert!(expected[1] > 0 && expected[2] == 1, "one later interrupt");
    assert_eq!(served, expected);
}

#[test]
fn a_loop_that_only_pushes_runs_every_lap() {
    // Each lap ends with the same registers. The count lies below the stack pointer,
    // where PHA leaves it and PLA does not clear it.
    let mut code = vec![0x78, 0xa9, 0x40, 0x8d, 0x17, 0x40, 0xa2, 0xff, 0x9a];
    code.extend([0xad, 0xff, 1, 0x18, 0x69, 1, 0x48, 0x68]); // LDA $01FF, CLC, ADC #1, PHA, PLA
    code.extend([0xa9, 0, 0x18, 0xb8, 0xf0, 0xf2]); // LDA #0, CLC, CLV, BEQ
    let mut image = vec![0; 40_976];
    image[..6].copy_from_slice(b"NES\x1a\x02\x01");
    image[16..16 + code.len()].copy_from_slice(&code);
    image[16 + 0x7ffc..16 + 0x7ffe].copy_from_slice(&[0, 0x80]);
    let [expected, counted] = [Machine::load, Machine::load_event_driven].map(|load| {
        let mut machine = load(&image).unwrap();
        machine.advance([0; 2], Output::State).unwrap();
        machine.bus.ram()[0x1ff]
    });
    assert_eq!(counted, expected);
}
