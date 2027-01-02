//! Fork the event-driven NES at a picture boundary. Compare resumed output with a
//! new scalar machine that rendered every picture from power-on.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_search::batch::Engine;

/// Ignore picture 1. Latch both pads in picture 2. Read them on picture 4,
/// after a whole picture with identical live inputs, CPU registers and RAM.
fn delayed_read() -> Vec<u8> {
    let mut image = vec![0; 16 + 32768 + 8192];
    image[..6].copy_from_slice(b"NES\x1a\x02\x01");
    image[16 + 0x7ffc..16 + 0x7ffe].copy_from_slice(&0x8000u16.to_le_bytes());
    let mut code = Vec::new();
    // LDX #0, DEX, BNE back to DEX. Each loop takes about 1,281 CPU cycles.
    let delay = [0xa2, 0, 0xca, 0xd0, 0xfd];
    code.extend(delay.repeat(27));
    code.extend([0xa9, 1, 0x8d, 0x16, 0x40, 0xa9, 0, 0x8d, 0x16, 0x40]); // strobe
    code.extend(delay.repeat(47));
    for _ in 0..8 {
        for port in 0..2 {
            // LDA $4016 or $4017, LSR A, ROR $10 or $11.
            code.extend([0xad, 0x16 + port, 0x40, 0x4a, 0x66, 0x10 + port]);
        }
    }
    // Write pad 1 to the backdrop palette and DAC. Pad 2 drives emphasis.
    code.extend([0xa9, 0x3f, 0x8d, 6, 0x20, 0xa9, 0, 0x8d, 6, 0x20]);
    code.extend([0xa5, 0x10, 0x8d, 7, 0x20, 0x8d, 0x11, 0x40]);
    code.extend([0xa9, 0, 0x8d, 6, 0x20, 0x8d, 6, 0x20]);
    code.extend([0xa5, 0x11, 0x8d, 0, 0x60, 0x29, 0xe0, 0x8d, 1, 0x20]);
    let [lo, hi] = (0x8000 + u16::try_from(code.len()).unwrap()).to_le_bytes();
    code.extend([0x4c, lo, hi]); // JMP to itself
    image[16..16 + code.len()].copy_from_slice(&code);
    image
}

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Action {
    Pads([u8; 2]),
    Reset,
}
use Action::{Pads, Reset};
const IDLE: Action = Pads([0; 2]);

fn advance(
    machine: &mut Machine,
    action: Action,
    output: Output,
) -> Result<lemurs_nes_accelerator::Frame<'_>, String> {
    let pads = match action {
        Pads(pads) => pads,
        Reset => {
            machine.soft_reset();
            [0, 0]
        }
    };
    machine.advance(pads, output)
}

fn step(machine: &mut Machine, &action: &Action) -> Result<(), String> {
    let f = advance(machine, action, Output::State)?;
    assert!(f.colors.is_empty() && f.emphasis.is_empty());
    Ok(())
}

#[test]
fn hidden_pad_latches_survive_forks_and_video_resumes() -> Result<(), String> {
    let rom = delayed_read();
    let a = Pads([0x11, 0x40]);
    let b = Pads([0x22, 0x80]);
    let paths = [
        vec![IDLE, a, IDLE], // both controller bytes are still hidden
        vec![IDLE, b, IDLE],
        vec![IDLE, a], // stop before the shared neutral picture
        vec![IDLE, a, IDLE, IDLE],
        vec![IDLE, a, Reset, IDLE],
        vec![],
        vec![IDLE, b, IDLE], // retain a duplicate in its original slot
    ];
    let engine = Engine::new(2)?;
    let boot = Machine::load_with_audio(&rom, true)?;
    let save = |machine: &Machine| Ok(machine.clone());
    let tree = engine.tree(boot.clone(), &paths, step, save)?;
    let joined = engine.dag(boot, &paths, step, save)?;
    assert!(tree.outputs == joined.outputs);
    assert_eq!(joined.outputs.len(), paths.len());
    let states = joined.outputs;
    assert_eq!(states[0].ram(), states[1].ram());
    assert!(states[0] != states[1]);
    assert!(states[1] == states[6]);
    assert!(states.iter().all(|m| m.last_video().is_none()));

    for (slot, (mut m, path)) in states.into_iter().zip(&paths).enumerate() {
        let mut cold = Machine::load_with_audio(&rom, true)?;
        let mut scalar = Machine::load_with_audio(&rom, false)?;
        for action in path {
            step(&mut cold, action)?;
            advance(&mut scalar, *action, Output::Full)?;
        }
        assert!(
            cold == m,
            "slot {slot} differs from cold event-driven replay"
        );
        let tail = [
            Output::Rows {
                first: 80,
                end: 112,
            },
            Output::Full,
            Output::Changes,
            Output::State,
            Output::Changes,
        ];
        for (i, output) in tail.into_iter().enumerate() {
            let f = advance(&mut m, IDLE, output)?;
            let reference = advance(&mut scalar, IDLE, Output::Full)?;
            let pixels = match output {
                Output::Full | Output::Changes => 0..256 * 240,
                Output::State => 0..0,
                Output::Rows { first, end } => usize::from(first) * 256..usize::from(end) * 256,
            };
            let row = path.len() + i + 1;
            assert_eq!(
                (f.cycles, f.scanline, f.dot, f.pc, f.registers),
                (
                    reference.cycles,
                    reference.scanline,
                    reference.dot,
                    reference.pc,
                    reference.registers
                ),
                "slot {slot} picture {row}: timing or CPU"
            );
            assert!(f.ram == reference.ram, "slot {slot} picture {row}: RAM");
            assert!(
                f.colors == &reference.colors[pixels.clone()],
                "slot {slot} picture {row}: colors"
            );
            assert!(
                f.emphasis == &reference.emphasis[pixels],
                "slot {slot} picture {row}: emphasis"
            );
            assert!(
                f.audio == reference.audio,
                "slot {slot} picture {row}: audio"
            );
            if slot < 2 && i == 1 {
                let [color, flags] = [[0x11, 0x40], [0x22, 0x80]][slot];
                assert_eq!(&f.ram[0x10..0x12], &[color, flags]);
                assert!(f.colors.iter().all(|&c| c == color));
                assert!(f.emphasis.iter().all(|&e| e == flags >> 5));
                assert!(!f.audio.is_empty());
            }
            assert!(
                m.cartridge_ram() == scalar.cartridge_ram(),
                "slot {slot} picture {row}: cartridge RAM"
            );
        }
    }
    Ok(())
}

#[test]
fn joining_requires_the_same_scoring_history() -> Result<(), String> {
    // Picture 1 never polls a controller. Only the input cost remembers A.
    let paths = [vec![IDLE; 5], vec![Pads([1, 0]), IDLE, IDLE, IDLE, IDLE]];
    let m = Machine::load_event_driven(&delayed_read())?;
    let pool = Engine::new(2)?;
    let same_score = pool.dag(m.clone(), &paths, step, |m| Ok(m.clone()))?;
    assert!(same_score.outputs[0] == same_score.outputs[1]);
    assert_eq!(same_score.stats.merges, 1);
    assert_eq!(same_score.stats.steps, 7); // two pairs of steps, then three shared steps
    let scored = pool.dag(
        (m, 0usize),
        &paths,
        |(m, cost), a| {
            *cost += usize::from(*a != IDLE);
            step(m, a)
        },
        |(_, cost)| Ok(*cost),
    )?;
    assert_eq!(scored.outputs, [0, 1]);
    assert_eq!(scored.stats.merges, 0);
    assert_eq!(scored.stats.steps, 10);
    Ok(())
}

#[test]
fn a_bad_second_port_input_fails_the_batch() -> Result<(), String> {
    let m = Machine::load_with_ports(&delayed_read(), true, false)?;
    let paths = [vec![IDLE; 3], vec![IDLE, Pads([0, 1])]];
    let pool = Engine::new(2)?;
    let result = pool.dag(m, &paths, step, |_| Ok(()));
    assert_eq!(result.unwrap_err(), "controller 2 is disconnected");
    Ok(())
}
