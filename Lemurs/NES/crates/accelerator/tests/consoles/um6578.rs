//! A program for the enhanced mode of a UM6578. It unlocks the chip, copies tiles,
//! names and colors without the CPU, and counts the interrupts of the timer.
use crate::{Scenario, Step, check};
use lemurs_nes_accelerator::{ConsoleKind, Device, Input, Machine, Output};

const BOARDS: [u16; 4] = [405, 600, 601, 602];

struct Code(Vec<u8>);

impl Code {
    fn store(&mut self, a: u16, v: u8) {
        let [low, high] = a.to_le_bytes();
        self.0.extend([0xa9, v, 0x8d, low, high]);
    }

    /// Copy to video RAM, or to the CPU's bus if `to_bus` is true.
    fn copy(&mut self, source: u16, target: u16, bytes: u16, to_bus: bool) {
        let words = [source, target, bytes - 1].map(u16::to_le_bytes);
        self.store(0x4049, 0);
        for (i, &byte) in words.as_flattened().iter().enumerate() {
            self.store(0x404a + i as u16, byte);
        }
        self.store(0x4048, if to_bus { 0xe0 } else { 0xc0 });
    }
}

fn image(mapper: u16) -> Vec<u8> {
    let mut code = Code(vec![0x78, 0xa2, 0xff, 0x9a]);
    // LDA #$65, LDX #$76, STA $4031, STX $4031
    code.0
        .extend([0xa9, 0x65, 0xa2, 0x76, 0x8d, 0x31, 0x40, 0x8e, 0x31, 0x40]);
    code.store(0x4020, 0x80);
    code.copy(0x9000, 0x8000, 64, false);
    code.copy(0x9100, 0x2000, 4, false);
    code.copy(0x9200, 0x2040, 64, true);
    // 16 colors in a tile, the single name table, no sprites.
    code.store(0x2008, 0x81);
    for _ in 0..2 {
        code.store(0x2006, 0);
    }
    code.store(0x2001, 0x0a);
    // An interrupt on every 100th line. CLI, then loop.
    code.store(0x4035, 99);
    code.store(0x4034, 0xe0);
    code.store(0x4032, 0x7f);
    let here = 0x8000 + code.0.len() as u16 + 1;
    let [low, high] = here.to_le_bytes();
    code.0.extend([0x58, 0x4c, low, high]);

    let mut program = vec![0; 32768];
    program[..code.0.len()].copy_from_slice(&code.0);
    // Tile $802 counts through its 16 colors on two rows: 0 to 7 and 8 to 15.
    for (plane, rows) in [[0x55, 0x55], [0x33, 0x33], [0x0f, 0x0f], [0, 0xff]]
        .into_iter()
        .enumerate()
    {
        program[0x1020 + 8 * plane..][..2].copy_from_slice(&rows);
    }
    // Two words: the tile with palette 1, and with palette 3 and an odd number.
    program[0x1100..0x1104].copy_from_slice(&[0x02, 0x48, 0x03, 0xc8]);
    for (i, color) in program[0x1200..0x1240].iter_mut().enumerate() {
        *color = i as u8;
    }
    // INC $10, LDA #$FF, STA $4032, LDA #$7F, STA $4032, RTI
    let irq = [
        0xe6, 0x10, 0xa9, 0xff, 0x8d, 0x32, 0x40, 0xa9, 0x7f, 0x8d, 0x32, 0x40, 0x40,
    ];
    program[0x1300..][..irq.len()].copy_from_slice(&irq);
    program[0x7ffa..].copy_from_slice(&[0x0c, 0x93, 0x00, 0x80, 0x00, 0x93]);

    let [low, high] = mapper.to_le_bytes();
    let mut rom = b"NES\x1a\x02\0".to_vec();
    rom.extend([low << 4, low & 0xf0 | 0x0b, high, 0, 7, 9, 0, 11, 0, 0]);
    // Mapper 601 starts in the upper 1 MiB. A small ROM repeats there.
    rom.extend(program);
    rom
}

#[test]
fn a_program_draws_16_colors_and_counts_lines() {
    for mapper in BOARDS {
        let rom = image(mapper);
        let machines = [Machine::load, Machine::load_event_driven].map(|load| load(&rom).unwrap());
        assert_eq!(machines[0].console(), ConsoleKind::Um6578);
        let scenario = Scenario {
            name: ["um6578", "um6578-abl", "um6578-gear", "um6576"]
                [BOARDS.iter().position(|&m| m == mapper).unwrap()],
            files: vec![("nes", rom)],
            script: vec![Step::default(); 9],
        };
        let (run, _) = check(&scenario, machines);
        let count = |i: usize| run[i].as_ref().unwrap().ram[0x10];
        // 262 lines a picture, and one interrupt in 100 lines.
        assert_eq!(count(8).wrapping_sub(count(3)), 13, "mapper {mapper}");
        let picture = &run[8].as_ref().unwrap().colors;
        let row = |y: usize| picture[256 * y..][..16].to_vec();
        // Color 0 of a tile shows color 0 of the whole palette. The lowest bit of a
        // tile number has no say.
        let colors = |first: u8| {
            let eight = |n: u8| (n..n + 8).map(|n| if n % 16 == 0 { 0 } else { n });
            [eight(16 + first), eight(48 + first)]
        };
        let expected = |first| colors(first).into_iter().flatten().collect::<Vec<u8>>();
        assert_eq!(row(0), expected(0), "mapper {mapper}");
        assert_eq!(row(1), expected(8), "mapper {mapper}");
        assert!(picture[256 * 2..].iter().all(|&color| color == 0));
    }
}

/// The program of City Patrolman asks line 4 of $4026 and then reads pairs of bits.
#[test]
fn the_gun_sends_its_aim_and_its_trigger() {
    let mut code = Code(vec![
        0xa9, 0x65, 0xa2, 0x76, 0x8d, 0x31, 0x40, 0x8e, 0x31, 0x40,
    ]);
    // Wait for the vertical blank twice, so that a new input has arrived.
    for _ in 0..2 {
        code.0.extend([0x2c, 2, 0x20, 0x10, 0xfb]);
    }
    // LDA $4026, STA $20, LDX #10
    code.0.extend([0xad, 0x26, 0x40, 0x85, 0x20, 0xa2, 10]);
    // LDA #2, STA $4016, LDA $4016, ROR, ROR $21, ROR, ROR $22, LDA #0, STA $4016
    let step = [
        0xa9, 2, 0x8d, 0x16, 0x40, 0xad, 0x16, 0x40, 0x6a, 0x66, 0x21, 0x6a, 0x66, 0x22, 0xa9, 0,
        0x8d, 0x16, 0x40,
    ];
    // After 8 steps, move the bytes: CPX #3, BNE, LDA $21, STA $23, LDA $22, STA $24
    let keep = [
        0xe0, 3, 0xd0, 8, 0xa5, 0x21, 0x85, 0x23, 0xa5, 0x22, 0x85, 0x24,
    ];
    code.0.extend(step);
    code.0.extend(keep);
    let back = -(step.len() as i8 + keep.len() as i8 + 3);
    code.0.extend([0xca, 0xd0, back as u8]);
    let here = (0x8000 + code.0.len() as u16).to_le_bytes();
    code.0.extend([0x4c, here[0], here[1]]);
    let mut rom = image(405);
    rom[16..16 + code.0.len()].copy_from_slice(&code.0);
    rom[15] = 0x2f;
    let devices = Device::suggested(&rom).unwrap();
    assert_eq!(devices[2], Device::PatrolmanGun);
    for (aim, trigger, expected) in [
        (Some((200, 97)), true, [200, 97, 0xc0]),
        (Some((1, 128)), false, [1, 128, 0]),
        (None, false, [255, 255, 0]),
    ] {
        let mut runs = [false, true].map(|event_driven| {
            let mut machine = Machine::load_with_ports(&rom, event_driven, true).unwrap();
            machine.connect(devices).unwrap();
            let gun = Input::Gun {
                aim,
                trigger,
                buttons: 0,
            };
            for _ in 0..4 {
                let inputs = [Input::Idle, Input::Idle, gun, Input::Idle];
                machine.play(&inputs, Output::State).unwrap();
            }
            let ram = machine.ram();
            assert_eq!(ram[0x20] & 0x10, 0, "the gun has a report");
            [ram[0x23], ram[0x24], ram[0x21] & 0xc0]
        });
        runs.sort();
        assert_eq!(runs, [expected; 2]);
    }
    // Without the gun every line of the port is high.
    let mut alone = Machine::load(&rom).unwrap();
    for _ in 0..4 {
        alone.run_frame([0; 2]).unwrap();
    }
    assert_eq!(alone.ram()[0x20], 0xff);
}
