//! Repeat the random music that Lean played on every sound chip. Lean writes each
//! register access with its answer, and the level at every 48kHz sample. See
//! `Accelerator/Sound.lean`.
use super::{Part, Parts};
use crate::board::{Board, table, vectors};

const BYTES: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/sound_vectors.bin"));

/// The order of the chips in Lean.
const CHIPS: [Part; 6] = [
    Part::Vrc6Sound,
    Part::Mmc5Sound,
    Part::Namco163Sound,
    Part::Sunsoft5BSound,
    Part::FdsSound,
    Part::Vrc7Sound,
];

struct Access {
    cycle: u32,
    port: u32,
    value: u32,
    answer: u32,
}

struct Program {
    part: Part,
    cycles: u32,
    accesses: Vec<Access>,
    levels: Vec<i32>,
}

fn programs() -> Vec<Program> {
    let (words, rest) = BYTES.as_chunks::<4>();
    assert!(rest.is_empty());
    let mut words = words.iter().map(|&bytes| u32::from_le_bytes(bytes));
    let mut programs = Vec::new();
    while let Some(chip) = words.next() {
        let mut word = || words.next().expect("a whole program");
        let [cycles, accesses, samples] = [(); 3].map(|()| word());
        programs.push(Program {
            part: CHIPS[chip as usize],
            cycles,
            accesses: (0..accesses)
                .map(|_| Access {
                    cycle: word(),
                    port: word(),
                    value: word(),
                    answer: word(),
                })
                .collect(),
            levels: (0..samples).map(|_| word() as i32).collect(),
        });
    }
    programs
}

/// The number of cycles that have passed when sample `n` falls due.
fn due(n: usize) -> u32 {
    (13125 * (n as u32 + 1)).div_ceil(352)
}

impl Program {
    /// Apply the accesses of this cycle. Return how many there were.
    fn access(&self, parts: &mut Parts, next: usize, cycle: u32) -> usize {
        let now = self.accesses[next..].iter();
        let now = now.take_while(|access| access.cycle == cycle);
        now.inspect(|access| {
            if access.port >> 31 == 0 {
                parts.send(self.part, access.port, access.value);
            } else {
                let port = access.port & !(1 << 31);
                assert_eq!(
                    parts.ask(self.part, port),
                    access.answer,
                    "{:?} answers port {port:#x} at cycle {cycle}",
                    self.part
                );
            }
        })
        .count()
    }

    /// Stop for accesses and samples, and after `longest` cycles at the latest.
    fn play(&self, longest: u32) -> Parts {
        let mut parts = Parts::default();
        let (mut cycle, mut next, mut heard) = (0, 0, 0);
        while cycle < self.cycles {
            next += self.access(&mut parts, next, cycle);
            let access = self.accesses.get(next).map_or(self.cycles, |a| a.cycle);
            let stop = access.min(due(heard)).min(cycle.saturating_add(longest));
            parts.advance(self.part, stop - cycle, true);
            cycle = stop;
            if cycle == due(heard) {
                assert_eq!(
                    parts.level(self.part),
                    self.levels[heard],
                    "{:?} sample {heard} after cycle {cycle}, steps of {longest} cycles",
                    self.part
                );
                heard += 1;
            }
        }
        assert_eq!(heard, self.levels.len());
        parts
    }
}

#[test]
fn every_chip_agrees_with_lean_on_every_sample_and_answer() {
    let programs = programs();
    assert_eq!(programs.len(), 3 * CHIPS.len());
    for program in &programs {
        let steps = program.play(1);
        for longest in [7, u32::MAX] {
            assert_eq!(program.play(longest), steps, "{:?}", program.part);
        }
    }
}

/// Without a listener, a chip may skip what the program cannot read.
#[test]
fn a_silent_replay_gives_the_program_the_same_answers() {
    for program in programs() {
        if !program.part.needs_clock(false) {
            assert!(program.accesses.iter().all(|access| access.port >> 31 == 0));
            continue;
        }
        let mut parts = Parts::default();
        let (mut cycle, mut next) = (0, 0);
        while let Some(access) = program.accesses.get(next) {
            parts.advance(program.part, access.cycle - cycle, false);
            cycle = access.cycle;
            next += program.access(&mut parts, next, cycle);
        }
    }
}

/// Play random accesses on every board with a sound chip. The event-driven engine takes
/// long steps, and a listener must not change what the program reads.
#[test]
fn a_board_sounds_the_same_in_long_and_single_steps() {
    let sounds = |part: &Part| part.makes_sound();
    for wiring in table::BOARDS
        .iter()
        .filter(|wiring| wiring.parts.iter().any(sounds))
    {
        let image = vectors::image(wiring.mapper.into(), wiring.submappers[0].into(), 0);
        let mut mute = Board::parse(&image).unwrap();
        let mut steps = mute.clone();
        steps.enable_audio();
        let mut jumps = steps.clone();
        for i in 0..4000u32 {
            let hash = i.wrapping_mul(0x9e37_79b9) >> 7;
            // Half of the accesses stay below the program ROM.
            let addr = if i % 2 == 0 {
                0x4020 + hash % 0x3fe0
            } else {
                0x8000 + hash % 0x8000
            } as u16;
            let value = (hash >> 15) as u8;
            let wait = 1 + hash % 90;
            let boards = [&mut mute, &mut steps, &mut jumps];
            let bytes = boards.map(|board| {
                if i % 5 == 0 {
                    board.cpu_fetch(addr, value, i.into())
                } else {
                    board.cpu_write_at(addr, value, i.into());
                    0
                }
            });
            assert_eq!(bytes, [bytes[0]; 3], "{} access {i}", wiring.name);
            mute.advance(wait);
            jumps.advance(wait);
            let level = jumps.play(wait);
            for _ in 1..wait {
                steps.advance(1);
                steps.play(1);
            }
            steps.advance(1);
            assert_eq!(steps.play(1), level, "{} access {i}", wiring.name);
            assert_eq!(steps, jumps, "{} access {i}", wiring.name);
        }
    }
}
