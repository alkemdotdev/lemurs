//! Fork the fast NES at a picture boundary. Compare resumed output with a
//! new scalar machine that rendered every picture from power-on.
#![forbid(unsafe_code)]

#[path = "litmus/asm.rs"]
#[allow(dead_code)] // Only the instructions used by this cartridge.
mod asm;
#[path = "litmus/cart.rs"]
#[allow(dead_code)] // Reuse the litmus reader and first-difference reports.
mod cart;

use asm::Asm;
use cart::{Cart, Picture, play, same};
use lemurs_nes_accelerator::{Machine, Output};
use lemurs_search::batch::Engine;

/// Ignore picture 1. Latch both pads in picture 2. Read them on picture 4,
/// after a whole picture with identical live inputs, CPU registers and RAM.
fn delayed_read() -> Vec<u8> {
    let mut cart = Cart::new();
    let mut a = Asm::boot(0x8000);
    a.until(35_000).poke(0x4016, 1).poke(0x4016, 0);
    a.until(95_000);
    for _ in 0..8 {
        for port in 0..2 {
            a.i(&[0xad, 0x16 + port, 0x40]) // LDA $4016 or $4017
                .i(&[0x4a]) // LSR A
                .i(&[0x66, 0x10 + port]); // ROR into RAM
        }
    }
    // Pad 1 selects the backdrop and DAC level. Pad 2 controls emphasis.
    a.poke(0x2006, 0x3f).poke(0x2006, 0);
    a.i(&[0xa5, 0x10])
        .i(&[0x8d, 7, 0x20])
        .i(&[0x8d, 0x11, 0x40]);
    a.poke(0x2006, 0).poke(0x2006, 0);
    a.i(&[0xa5, 0x11]).i(&[0x8d, 0, 0x60]); // save to cartridge RAM too
    a.i(&[0x29, 0xe0]).i(&[0x8d, 1, 0x20]);
    a.label("idle").abs(0x4c, "idle");
    cart.place(a);
    cart.rom()
}

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Action {
    Pads([u8; 2]),
    Reset,
}
use Action::{Pads, Reset};
const IDLE: Action = Pads([0; 2]);

impl Action {
    fn picture(self, output: Output) -> Picture {
        let (pads, reset) = match self {
            Pads(pads) => (pads, false),
            Reset => ([0; 2], true),
        };
        Picture {
            pads,
            reset,
            output,
        }
    }
}

fn step(machine: &mut Machine, action: &Action) -> Result<(), String> {
    let p = action.picture(Output::State);
    if p.reset {
        machine.soft_reset();
    }
    let f = machine.advance(p.pads, p.output)?;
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

    for (slot, (m, path)) in states.into_iter().zip(&paths).enumerate() {
        let mut cold = Machine::load_with_audio(&rom, true)?;
        for action in path {
            step(&mut cold, action)?;
        }
        assert!(cold == m, "slot {slot} differs from a cold fast machine");
        // Compare the resumed crop, a complete picture and video after a
        // second state-only step. The scalar reference never disables video.
        let tail = [
            Output::Rows {
                first: 80,
                end: 112,
            },
            Output::Full,
            Output::State,
            Output::Full,
        ]
        .map(|output| IDLE.picture(output));
        let mut script = path
            .iter()
            .map(|a| a.picture(Output::Full))
            .collect::<Vec<_>>();
        script.extend([IDLE.picture(Output::Full); 4]);
        let mut expected =
            play(Machine::load_with_audio(&rom, false)?, &script).split_off(path.len());
        for (row, p) in expected.iter_mut().zip(tail) {
            let seen = row.as_mut().unwrap();
            let pixels = match p.output {
                Output::Full => continue,
                Output::State => 0..0,
                Output::Rows { first, end } => usize::from(first) * 256..usize::from(end) * 256,
            };
            seen.colors = seen.colors[pixels.clone()].to_vec();
            seen.emphasis = seen.emphasis[pixels].to_vec();
        }
        let resumed = play(m, &tail);
        same(
            &format!("slot {slot} after {} steps", path.len()),
            &expected,
            &resumed,
        )?;
        if slot < 2 {
            let f = resumed[1].as_ref().unwrap();
            let [color, flags] = [[0x11, 0x40], [0x22, 0x80]][slot];
            assert_eq!(&f.ram[0x10..0x12], &[color, flags]);
            assert_eq!(f.wram[0], flags);
            assert!(f.colors.iter().all(|&c| c == color));
            assert!(f.emphasis.iter().all(|&e| e == flags >> 5));
            assert!(!f.audio.is_empty());
        }
    }
    Ok(())
}

#[test]
fn joining_requires_the_same_scoring_history() -> Result<(), String> {
    // Picture 1 never polls a controller. Only the input cost remembers A.
    let paths = [vec![IDLE; 5], vec![Pads([1, 0]), IDLE, IDLE, IDLE, IDLE]];
    let m = Machine::load_fast(&delayed_read())?;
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
