use super::{Cycles, Deferred, Devices};
use crate::cpu::{Bus, Cpu};
use crate::{Options, Phase, Startup};

fn board() -> Vec<u8> {
    let mut image = vec![0; 40976];
    image[..6].copy_from_slice(b"NES\x1a\x02\x01");
    image
}

/// One access as the first cycle of an instruction.
fn access(bus: &mut Devices, addr: u16, write: Option<u8>) -> u8 {
    fn on(bus: &mut impl Bus, addr: u16, write: Option<u8>) -> u8 {
        match write {
            Some(value) => {
                bus.write(addr, value);
                value
            }
            None => bus.read(addr),
        }
    }
    let event_driven = bus.event_driven;
    if event_driven {
        bus.look_ahead::<true>();
    }
    bus.begin(false);
    if event_driven {
        on(&mut Deferred::<true>(bus), addr, write)
    } else {
        on(&mut Cycles::<true>(bus), addr, write)
    }
}

#[test]
fn deferred_video_matches_register_reads_and_interrupts_on_all_cpu_phases() {
    let mut image = board();
    for (i, byte) in image[32784..].iter_mut().enumerate() {
        *byte = (i * 71 + 3) as u8;
    }
    let mut reads = [0; 3];
    for phase in 0..3 {
        let mut scalar = Devices::new(&image).unwrap();
        let mut event_driven = Devices::new(&image).unwrap();
        event_driven.event_driven = true;
        for bus in [&mut scalar, &mut event_driven] {
            bus.ppu.prepare_video();
            // Warm the PPU before enabling rendering and vblank interrupts.
            for _ in 0..(262 * 341 + phase) {
                bus.ppu.tick::<true>();
            }
            bus.ppu.cpu_write(0x2000, 0x80);
            bus.ppu.cpu_write(0x2001, 0x1e);
        }
        let mut seed = 0x9876_321e_u32;
        let mut next = || {
            seed ^= seed << 13;
            seed ^= seed >> 17;
            seed ^= seed << 5;
            seed
        };
        let mut completed = scalar.completed();
        let mut deferred = false;
        let mut phase_reads = 0;
        for cycle in 0..(29_781 * 17) {
            let pos = u32::from(scalar.ppu.scanline) * 341 + u32::from(scalar.ppu.dot);
            let start = 241 * 341;
            // A CPU read occurs two dots after this position. Read the $2002
            // mirror at 240:340, 241:0 or 241:1 depending on phase and frame.
            let (addr, write) = if (start - 3..start).contains(&pos) {
                reads[(pos - (start - 3)) as usize] += 1;
                phase_reads += 1;
                (0x3ffa, None)
            } else if cycle > 100_000 && (cycle % 239 == 0 || (pos % 341 > 332 && cycle % 17 == 0))
            {
                // Exercise delayed mask and address writes, sprite memory and
                // $2007 refills close to a scanline boundary.
                let reg = [1, 2, 3, 4, 5, 6, 7][next() as usize % 7];
                let write = match reg {
                    2 => false,
                    4 | 7 => next() & 1 == 0,
                    _ => true,
                };
                (0x2000 + reg, write.then_some(next() as u8))
            } else {
                (0x8001, None)
            };
            let expected = access(&mut scalar, addr, write);
            let got = access(&mut event_driven, addr, write);
            assert_eq!(
                expected, got,
                "phase {phase}, CPU cycle {cycle}, address ${addr:04x}"
            );
            assert_eq!(
                scalar.nmi, event_driven.nmi,
                "NMI line at CPU cycle {cycle}"
            );
            assert_eq!(
                scalar.interrupt(),
                event_driven.interrupt(),
                "interrupt at CPU cycle {cycle}"
            );
            assert_eq!(
                scalar.completed(),
                event_driven.completed(),
                "frame boundary at CPU cycle {cycle}"
            );
            deferred |= scalar.ppu.cycles != event_driven.ppu.cycles;
            if scalar.completed() != completed || cycle % 4919 == 0 {
                completed = scalar.completed();
                event_driven.flush::<true>();
                assert!(
                    scalar.ppu == event_driven.ppu,
                    "PPU state at phase {phase}, CPU cycle {cycle}"
                );
                assert_eq!(
                    scalar.apu, event_driven.apu,
                    "APU at phase {phase}, CPU cycle {cycle}"
                );
            }
        }
        assert!(deferred, "phase {phase} never deferred rendering");
        assert_eq!(phase_reads, 17, "phase {phase}");
    }
    // Odd frames can skip a dot. Check coverage across all three initial
    // phases, since a single phase can miss one of these positions.
    assert!(reads.iter().all(|&n| n > 0), "vblank read counts {reads:?}");
}

#[test]
fn a_repeated_control_value_leaves_the_beam_behind() {
    let mut scalar = Devices::new(&board()).unwrap();
    let mut lazy = scalar.clone();
    lazy.event_driven = true;
    for bus in [&mut scalar, &mut lazy] {
        // Warm the PPU. Then it keeps what the CPU writes to $2000.
        (0..262 * 341).for_each(|_| bus.ppu.tick::<true>());
        bus.ppu.cpu_write(0x2001, 0x1e);
    }
    for (addr, value, repeats) in [
        (0x2000, 0x91, false),
        (0x2000, 0x91, true),
        (0x3ff8, 0x91, true),
        // The address register shares its nametable bits with $2000.
        (0x2006, 0x28, false),
        (0x2000, 0x91, false),
        (0x2000, 0x91, true),
        (0x2000, 0x11, false),
    ] {
        for bus in [&mut scalar, &mut lazy] {
            for _ in 0..5 {
                access(bus, 0x8001, None);
            }
            access(bus, addr, Some(value));
        }
        assert_eq!(lazy.owed_dots >= 18, repeats, "${addr:04x} = ${value:02x}");
        let mut settled = lazy.clone();
        settled.flush::<true>();
        assert!(scalar.ppu == settled.ppu, "${addr:04x} = ${value:02x}");
    }
}

#[test]
fn waits_end_on_the_same_lap_as_single_steps() {
    // LDA $00, CMP $06, BEQ. A lap takes nine cycles. Try every length of
    // the window, so that it ends at each point of a lap.
    let mut image = board();
    image[16..22].copy_from_slice(&[0xa5, 0, 0xc5, 6, 0xf0, 0xfa]);
    for quiet in 0..200 {
        let mut bus = Devices::new(&image).unwrap();
        (bus.ram_mut()[0], bus.ram_mut()[6]) = (7, 7);
        let start = Cpu {
            pc: 0x8000,
            a: 7,
            x: 0,
            y: 0,
            sp: 0xfd,
            p: 0x27,
        };
        let mut cpu = start;
        (bus.video_until, bus.sound_until) = (quiet, quiet);
        assert!(!bus.run_calm::<false>(&mut cpu).unwrap());
        // Single steps to the same cycle reach the same registers.
        let (mut expected, mut cycles) = (start, 0);
        while cycles < bus.cycles {
            let mut single = Devices::new(&image).unwrap();
            (single.ram_mut()[0], single.ram_mut()[6]) = (7, 7);
            expected.step(&mut Cycles::<false>(&mut single)).unwrap();
            cycles += single.cycles;
        }
        assert_eq!((cpu, bus.cycles), (expected, cycles), "{quiet} cycles");
        assert_eq!(u64::from(bus.owed_cycles), cycles);
        assert!(cycles <= quiet && quiet < cycles + 8);
    }
}

#[test]
fn repeated_cpu_registers_do_not_hide_a_ram_write() {
    use crate::{Machine, Output};
    let mut image = board();
    image[16..26].copy_from_slice(&[
        0xa9, 0x40, 0x8d, 0x17, 0x40, // Mask audio interrupts.
        0xe6, 0x00, 0x4c, 0x05, 0x80, // INC $00, JMP $8005
    ]);
    image[16 + 0x7ffc..16 + 0x7ffe].copy_from_slice(&[0, 0x80]);
    let mut scalar = Machine::load(&image).unwrap();
    let mut event_driven = Machine::load_event_driven(&image).unwrap();
    let expected = scalar.advance([0; 2], Output::State).unwrap();
    let actual = event_driven.advance([0; 2], Output::State).unwrap();
    assert_ne!(expected.ram[0], 0);
    assert_eq!(actual.ram[0], expected.ram[0]);
    assert_eq!(actual.cycles, expected.cycles);
    assert_eq!(actual.pc, expected.pc);
}

#[test]
fn mmc3_switches_and_acknowledgments_match_at_cpu_cycle_boundaries() {
    let mut image = board();
    image[6] = 0x41;
    for (i, byte) in image[32784..].iter_mut().enumerate() {
        *byte = (i * 127 + i / 1024) as u8;
    }
    let mut a = Devices::new(&image).unwrap();
    let mut b = Devices::new(&image).unwrap();
    b.event_driven = true;
    for bus in [&mut a, &mut b] {
        bus.ppu.prepare_video();
        for _ in 0..262 * 341 {
            bus.ppu.tick::<true>();
        }
        bus.ppu.cpu_write(0x2000, 8);
        bus.ppu.cpu_write(0x2001, 0x1e);
    }
    let mut saw_delay = false;
    let mut saw_irq = false;
    let mut saw_ack = false;
    for i in 0..60000 {
        // Switch CHR banks while drawing, enable after a masked interval,
        // acknowledge once pending and repeat at a different beam position.
        let (addr, v) = match i % 1031 {
            0 => (0x8000, Some((i / 1031) as u8 & 0x87)),
            1 => (0x8001, Some((i / 1031) as u8 & 7)),
            2 => (0xc000, Some(2)),
            3 => (0xc001, Some(0)),
            251 => (0xe001, Some(0)),
            867 => (0xe000, Some(0)),
            _ => (0x8000, None),
        };
        let irq = a.irq;
        assert_eq!(access(&mut a, addr, v), access(&mut b, addr, v));
        assert_eq!((a.irq, a.nmi), (b.irq, b.nmi), "CPU cycle {i}");
        saw_delay |= b.owed_dots != 0;
        saw_irq |= a.irq;
        saw_ack |= addr == 0xe000 && irq && !b.irq;
    }
    b.flush::<true>();
    assert!(saw_delay && saw_irq && saw_ack);
    assert_eq!(a.ppu.board, b.ppu.board);
    assert_eq!(a.ppu.planes(), b.ppu.planes());
}

#[test]
fn mapper_ram_protection_applies_to_debug_and_cpu_reads() {
    let mut image = board();
    image[6] = 0x40;
    let mut machine = crate::Machine::load_event_driven(&image).unwrap();
    assert_eq!(machine.peek_cartridge(0x401f), None);
    access(&mut machine.bus, 0x6000, Some(0x56));
    access(&mut machine.bus, 0xa001, Some(0xc0));
    access(&mut machine.bus, 0x6000, Some(0x34));
    assert_eq!(machine.peek_cartridge(0x6000), Some(0x56));
    access(&mut machine.bus, 0xa001, Some(0));
    access(&mut machine.bus, 1, Some(0xaa));
    assert_eq!(machine.peek_cartridge(0x6000), Some(0xaa));
    assert_eq!(machine.cartridge_ram()[0], 0x56);
    assert_eq!(access(&mut machine.bus, 0x6000, None), 0xaa);
    access(&mut machine.bus, 0xa001, Some(0x80));
    assert_eq!(machine.peek_cartridge(0x6000), Some(0x56));
}

/// The chip of mapper 292 remembers the last byte written anywhere, and a read of
/// $6000 copies it into a pattern bank. That byte can come from a sprite transfer.
#[test]
fn a_mapper_chip_sees_every_write_of_a_sprite_transfer() {
    let image = crate::board::image_for_test(292, 0);
    let [mut scalar, mut lazy] = [false, true].map(|event_driven| {
        let mut bus = Devices::new(&image).unwrap();
        bus.event_driven = event_driven;
        bus.ram_mut()[0x2ff] = 0x35;
        // Turn on the work RAM window, which the register shares.
        access(&mut bus, 0xa001, Some(0x80));
        access(&mut bus, 0x4014, Some(2));
        access(&mut bus, 0x6000, None);
        bus.flush::<true>();
        bus
    });
    assert_eq!(scalar.cycles, lazy.cycles);
    assert!(scalar.ppu.board == lazy.ppu.board);
    let first = scalar.ppu.board.patterns().0;
    // Another last byte selects another bank, so the test can fail.
    for bus in [&mut scalar, &mut lazy] {
        bus.ram_mut()[0x2ff] = 0x12;
        access(bus, 0x4014, Some(2));
        access(bus, 0x6000, None);
        bus.flush::<true>();
        assert_ne!(bus.ppu.board.patterns().0, first);
    }
}

/// Read the reset vector, run LDX #$FF, STX $4010, STX $4012, STX $4013 and
/// STX $4015, then only NOPs. Return the cycles of the first four sample fetches.
fn sample_fetches(bus: &mut Devices) -> [u64; 4] {
    let start = bus.cycles;
    for _ in 0..7 + 2 {
        access(bus, 0x8000, None);
    }
    for register in [0x4010, 0x4012, 0x4013, 0x4015] {
        for _ in 0..3 {
            access(bus, 0x8000, None);
        }
        access(bus, register, Some(0xff));
    }
    [(); 4].map(|()| {
        loop {
            let before = bus.cycles;
            access(bus, 0x8000, None);
            // The halted read completes in the cycle after the fetch.
            if bus.cycles > before + 1 {
                break bus.cycles - 2 - start;
            }
        }
    })
}

/// The cycles come from a gate-level simulation of the 2A03 that ran this program,
/// <https://github.com/emu-russia/breaks>. ConsoleTests.lean expects them too. On a
/// Famicom they count from the moment the button comes up.
#[test]
fn reset_decides_the_cycles_of_the_sample_fetches() {
    for startup in Startup::ALL {
        for case in 0..4 {
            let (event_driven, get_first) = (case & 1 != 0, case & 2 != 0);
            let options = Options {
                event_driven,
                startup: Some(startup),
                phase: Some(Phase { dot: 0, get_first }),
                ..Options::default()
            };
            let mut bus = Devices::load(&board(), &options).unwrap();
            bus.event_driven = event_driven;
            // Power-on, then the reset button twice while the sample plays.
            for press in 0..3 {
                let chip = if bus.apu.even {
                    [30, 1400, 1832, 2264]
                } else {
                    [29, 1403, 1835, 2267]
                };
                let case = (startup, event_driven, get_first, press);
                assert_eq!(sample_fetches(&mut bus), chip, "{case:?}");
                bus.flush::<false>();
                bus.soft_reset();
            }
        }
    }
}
