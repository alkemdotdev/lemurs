//! Check the time of the next event against single cycles, sprite transfers that
//! meet one, and waits that end on a flag.
use super::{
    super::{Devices, Read, shadow::same_devices},
    Deferred, Registers,
};
use crate::{Machine, Mmc3Chip, Options, Output, Region};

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

fn console(chip: Option<Mmc3Chip>, region: Region) -> Devices {
    let mut image = vec![0xea; 40_976];
    image[..16].copy_from_slice(b"NES\x1a\x02\x01\0\0\0\0\0\0\0\0\0\0");
    image[6] = if chip.is_some() { 0x40 } else { 0 };
    let options = Options {
        region: Some(region),
        ..Options::default()
    };
    let mut bus = Devices::load(&image, &options).unwrap();
    if let Some(chip) = chip {
        bus.ppu.board.set_chip(chip).unwrap();
    }
    for _ in 0..region.picture_cycles() {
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
    let chips = [None, Some(Mmc3Chip::SharpBC), Some(Mmc3Chip::McAcc)];
    let consoles = Region::ALL.into_iter();
    for (region, chip) in consoles.flat_map(|region| chips.map(|chip| (region, chip))) {
        let mmc3 = chip.is_some();
        let (mut checked, mut exact) = (0, 0);
        for seed in 1..=10u32 {
            let mut r = Random(seed.wrapping_mul(0x9e37_79b9) | 1);
            let mut bus = console(chip, region);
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
                assert!(
                    quiet <= event,
                    "{region:?} seed {seed} at {at:?}: {quiet} > {event}"
                );
                checked += 1;
                exact += u32::from(quiet == event);
            }
        }
        println!("{region:?} {chip:?}: {exact} of {checked} predictions were exact");
        // An NROM board has no other source of events. MMC3 may stop early.
        assert!(if mmc3 {
            exact * 2 > checked
        } else {
            exact == checked
        });
    }
}

/// Single cycles until something changes.
fn cycles_until_change<T: PartialEq>(bus: &Devices, of: fn(&Devices) -> T) -> u32 {
    let (mut bus, before) = (bus.clone(), of(bus));
    let changes = |_: &u32| {
        read(&mut bus, 0x8000);
        of(&bus) != before
    };
    (1..).find(changes).unwrap()
}

/// Read ROM for one cycle, or for longer if DMA takes the bus.
fn wait<const LAZY: bool>(bus: &mut Devices) {
    bus.begin(false);
    bus.read_held_cycle::<false, LAZY>(0x8000, 0x8000);
}

/// Start a sprite transfer on each of the last cycles before an event. Moving the
/// page in one step has to leave every device as single cycles do.
fn transfer_before<T: PartialEq>(
    name: &str,
    set_up: impl Fn(&mut Devices),
    event: fn(&Devices) -> T,
) {
    for region in Region::ALL {
        let mut start = console(None, region);
        write(&mut start, 0x4017, 0x40);
        read(&mut start, 0x4015); // lower the interrupt line
        set_up(&mut start);
        // A transfer takes up to 514 cycles.
        for _ in 516..cycles_until_change(&start, event) {
            wait::<false>(&mut start);
        }
        let mut ahead = start.clone();
        ahead.event_driven = true;
        ahead.look_ahead::<false>();
        let moved = ahead.copy_sprites::<false>(0x200, 0x8000);
        assert!(
            moved >= 200,
            "{region:?}, {name}: only {moved} bytes at once"
        );
        for left in (0..=516).rev() {
            let mut scalar = start.clone();
            scalar.oam = Some(2);
            let mut lazy = scalar.clone();
            lazy.event_driven = true;
            wait::<false>(&mut scalar);
            wait::<true>(&mut lazy);
            let label = format!("{region:?}, {name} in {left} cycles");
            same_devices::<false>(&label, &scalar, &lazy);
            wait::<false>(&mut start);
        }
    }
}

#[test]
fn an_event_can_fall_on_any_cycle_of_a_sprite_transfer() {
    let read_until_line = |bus: &mut Devices, line| {
        while bus.ppu.scanline != line {
            read(bus, 0x8000);
        }
    };
    transfer_before("NMI", |bus| write(bus, 0x2000, 0x80), |bus| bus.nmi);
    // The interrupt comes about one picture later. A PAL chip refreshes its sprites in
    // vertical blank, so no transfer moves at once there.
    let sequencer = |bus: &mut Devices| {
        read_until_line(bus, 100);
        write(bus, 0x4017, 0);
    };
    transfer_before("frame interrupt", sequencer, |bus| bus.irq);
    let render = |bus: &mut Devices| {
        write(bus, 0x2001, 0x1e);
        read_until_line(bus, 241);
    };
    transfer_before("use of sprites", render, |bus| bus.ppu.uses_sprites());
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
    for (region, wait) in Region::ALL.into_iter().flat_map(|r| waits.map(|w| (r, w))) {
        for x in 100..140 {
            let image = sprite_zero_cartridge(x, wait);
            let [mut scalar, mut event_driven] = [false, true].map(|event_driven| {
                let options = Options {
                    event_driven,
                    region: Some(region),
                    ..Options::default()
                };
                Machine::load_with(&image, &options).unwrap()
            });
            for picture in 0..6 {
                let a = scalar.advance([0; 2], Output::State).unwrap();
                let b = event_driven.advance([0; 2], Output::State).unwrap();
                assert_eq!(
                    (a.cycles, a.pc, a.registers, a.ram),
                    (b.cycles, b.pc, b.registers, b.ram),
                    "{region:?}, sprite at {x}, wait {wait:02x?}, picture {picture}"
                );
            }
            assert_eq!(scalar.bus.ram()[0x10], 4, "one hit in each drawn picture");
        }
    }
}

#[test]
fn every_skipped_poll_would_have_given_the_last_answer() {
    // Both sprite flags fall together. Move the beam against the CPU by every number
    // of dots that the two clocks can be apart.
    for case in 0..48 {
        let (region, dots) = (Region::ALL[case / 16], case % 16);
        let mut scalar = console(None, region);
        scalar.ppu.status = 0x60;
        for _ in 0..dots {
            scalar.ppu.tick::<false>();
        }
        for _ in 30..cycles_until_change(&scalar, |bus| bus.ppu.status & 0x60) {
            read(&mut scalar, 0x8000);
        }
        // The first poll still sees vertical blank and clears that flag.
        read(&mut scalar, 0x2002);
        read(&mut scalar, 0x2002);
        let answer = scalar.open;
        let mut lazy = scalar.clone();
        lazy.event_driven = true;
        lazy.look_ahead::<false>();
        lazy.left = lazy.quiet_cycles() as i32;
        // A lap of one cycle would poll on every one of them.
        let before = lazy.left;
        let left = Deferred::<false>(&mut lazy).skip_polls(before, answer, 1);
        assert!(before - left > 20, "only {} polls skipped", before - left);
        lazy.report(left, answer);
        lazy.left = 0;
        let label = format!("{region:?}, {dots} dots");
        for poll in left..before {
            read(&mut scalar, 0x2002);
            assert_eq!(scalar.open, answer, "{label}, {poll} cycles left");
        }
        same_devices::<false>(&label, &scalar, &lazy);
        // The engine skips whole patterns of the two clocks, and as many as fit.
        let same = |_: &u32| {
            read(&mut scalar, 0x2002);
            scalar.open == answer
        };
        let more = (1..).take_while(same).count() as u32;
        assert!(more < lazy.ratio.pattern(), "{label}: {more} polls too few");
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

/// Waits of random steps, one behind the other. Some end on a flag and some never
/// do. The frame interrupt leaves the current one and starts another.
fn random_waits(r: &mut Random) -> Vec<u8> {
    const STEPS: [&[u8]; 16] = [
        &[0x2c, 2, 0x20],             // BIT $2002
        &[0x2c, 0x0a, 0x20],          // BIT $200A, its mirror
        &[0xad, 2, 0x20],             // LDA $2002
        &[0xad, 2, 0x20, 0x29, 0x80], // LDA $2002, AND #$80
        &[0xad, 2, 0x20, 0x29, 0x40], // LDA $2002, AND #$40
        &[0xae, 2, 0x20],             // LDX $2002
        &[0x29, 0x80],                // AND #$80
        &[0x29, 0x1f],                // AND #$1F
        &[0x0a],                      // ASL
        &[0xaa],                      // TAX
        &[0x8a],                      // TXA
        &[0xa9, 0],                   // LDA #0
        &[0xa9, 0, 0x18, 0xb8],       // LDA #0, CLC, CLV
        &[0xa5, 0x20],                // LDA $20
        &[0xea],                      // NOP
        &[0xe6, 0x20],                // INC $20
    ];
    // The eight branches lie 32 opcodes apart.
    let branch = |r: &mut Random| 0x10 + 0x20 * r.below(8) as u8;
    let mut code = vec![0x78];
    code.extend([0x2c, 2, 0x20, 0x10, 0xfb].repeat(2)); // BIT $2002, BPL
    for byte in [20 + r.below(200) as u8, 1, 0, r.next() as u8] {
        code.extend([0xa9, byte, 0x8d, 4, 0x20]); // sprite zero
    }
    // LDA #$1E, STA $2001, LDA #0, STA $4017, CLI
    code.extend([0xa9, 0x1e, 0x8d, 1, 0x20, 0xa9, 0, 0x8d, 0x17, 0x40, 0x58]);
    let mut waits = vec![];
    for _ in 0..64 {
        let top = code.len();
        waits.push(0x8000 + top as u16);
        for _ in 0..1 + r.below(6) {
            let step = STEPS[r.below(16) as usize];
            if r.below(4) == 0 {
                // Some laps step over it.
                code.extend([branch(r), step.len() as u8]);
            }
            code.extend(step);
        }
        let back = top.wrapping_sub(code.len() + 2) as u8;
        code.extend([branch(r), back]);
    }
    code.extend([0x4c, waits[0] as u8, (waits[0] >> 8) as u8]);
    // LDA $4015, INC $00, LDX $00, push an address and flags from three tables, RTI
    let mut handler = vec![0xad, 0x15, 0x40, 0xe6, 0, 0xa6, 0];
    for page in [0xf2, 0xf1, 0xf3] {
        handler.extend([0xbd, 0, page, 0x48]);
    }
    handler.push(0x40);
    let mut image = vec![0; 40_976];
    image[..6].copy_from_slice(b"NES\x1a\x02\x01");
    let (program, patterns) = image[16..].split_at_mut(0x8000);
    program[..code.len()].copy_from_slice(&code);
    program[0x7000..][..handler.len()].copy_from_slice(&handler);
    for i in 0..256 {
        let [low, high] = waits[r.below(64) as usize].to_le_bytes();
        let flags = r.next() as u8 & !4;
        for (table, byte) in [(0x7100, low), (0x7200, high), (0x7300, flags)] {
            program[table + i] = byte;
        }
    }
    program[0x7ffa..].copy_from_slice(&[0, 0xf0, 0, 0x80, 0, 0xf0]);
    // An opaque background, and one column of the sprite
    patterns[..16].fill(0xff);
    patterns[16..24].fill(0x80);
    image
}

#[test]
fn random_waits_keep_their_phase() {
    // If the executor ignores that two polls of a lap disagree, about one of five
    // cartridges differs.
    for seed in 1..=24u32 {
        let image = random_waits(&mut Random(seed.wrapping_mul(0x9e37_79b9) | 1));
        compare_pictures(&image, 32, &format!("seed {seed}"));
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

/// Each picture starts with an NMI that reads the A button. With A the program goes
/// one random way through the registers, without it another. Both ways then leave
/// the same registers and memory and wait for the next picture.
fn two_ways(r: &mut Random) -> Vec<u8> {
    const STEPS: [&[u8]; 11] = [
        &[0x2c, 2, 0x20],              // BIT $2002
        &[0xad, 2, 0x20],              // LDA $2002
        &[0xa9, 0x80, 0x8d, 0, 0x20],  // LDA #$80, STA $2000
        &[0xa9, 0x1e, 0x8d, 1, 0x20],  // LDA #$1E, STA $2001
        &[0xa9, 0, 0x8d, 3, 0x20],     // LDA #0, STA $2003
        &[0xad, 0x15, 0x40],           // LDA $4015
        &[0xa9, 0, 0x8d, 0x10, 0x40],  // LDA #0, STA $4010
        &[0xa9, 0, 0x8d, 0x15, 0x40],  // LDA #0, STA $4015
        &[0xe6, 0x20, 0xc6, 0x20],     // INC $20, DEC $20
        &[0xa2, 90, 0xca, 0xd0, 0xfd], // LDX #90, DEX, BNE
        &[0xea],                       // NOP
    ];
    let mut code = vec![0x78, 0xa2, 0xff, 0x9a, 0xa9, 0x40, 0x8d, 0x17, 0x40];
    code.extend([0x2c, 2, 0x20, 0x10, 0xfb].repeat(2)); // BIT $2002, BPL
    code.extend([0xa9, 0x1e, 0x8d, 1, 0x20, 0xa9, 0x80, 0x8d, 0, 0x20]);
    let end = 0x8000 + code.len() as u16;
    code.extend([0x4c, end as u8, (end >> 8) as u8]);
    let mut way = || -> Vec<u8> {
        (0..2 + r.below(12))
            .flat_map(|_| STEPS[r.below(11) as usize])
            .copied()
            .collect()
    };
    let (pressed, released) = (way(), way());
    // LDA #1, STA $4016, LDA #0, STA $4016, LDA $4016, AND #1, BEQ
    let mut handler = vec![0xa9, 1, 0x8d, 0x16, 0x40, 0xa9, 0, 0x8d, 0x16, 0x40];
    handler.extend([0xad, 0x16, 0x40, 0x29, 1, 0xf0, pressed.len() as u8 + 3]);
    handler.extend(&pressed);
    let join = 0x9000 + (handler.len() + 3 + released.len()) as u16;
    handler.extend([0x4c, join as u8, (join >> 8) as u8]);
    handler.extend(&released);
    handler.extend([0xa9, 0x80, 0x8d, 0, 0x20, 0xa2, 0, 0xa9, 0, 0x40]); // and RTI
    let mut image = vec![0; 40_976];
    image[..6].copy_from_slice(b"NES\x1a\x02\x01");
    image[16..16 + code.len()].copy_from_slice(&code);
    image[16 + 0x1000..][..handler.len()].copy_from_slice(&handler);
    image[16 + 0x7ffa..16 + 0x8000].copy_from_slice(&[0, 0x90, 0, 0x80, 0, 0x90]);
    image
}

#[test]
fn two_ways_meet_at_the_same_picture_on_both_engines() {
    let mut met = 0;
    for seed in 1..=60u32 {
        let image = two_ways(&mut Random(seed.wrapping_mul(0x9e37_79b9) | 1));
        let load = [Machine::load, Machine::load_event_driven];
        let [scalar, event_driven] = load.map(|load| {
            let step = |machine: &mut Machine, pad| {
                machine.advance([pad, 0], Output::State).unwrap();
            };
            let mut a = load(&image).unwrap();
            (0..4).for_each(|_| step(&mut a, 0));
            let mut b = a.clone();
            step(&mut a, 1);
            [(); 4].map(|()| {
                step(&mut b, 0);
                let equal = a == b;
                step(&mut a, 0);
                equal
            })
        });
        assert_eq!(scalar, event_driven, "seed {seed}");
        met += usize::from(scalar[3]);
    }
    assert!(met > 10, "only {met} of 60 pairs met");
}
