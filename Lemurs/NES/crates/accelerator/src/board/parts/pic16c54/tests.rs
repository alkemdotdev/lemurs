//! Draw the same random states as `Accelerator/Microcontroller.lean`, and reach the
//! same ones after nine clocks.
use super::Pic16C54;

const DIGESTS: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/microcontroller_vectors.bin"));
const STATES: usize = 6;
const CLOCKS: usize = 9;

struct Dice(u64);

impl Dice {
    fn roll(&mut self) -> u32 {
        self.0 = self
            .0
            .wrapping_mul(6_364_136_223_846_793_005)
            .wrapping_add(1_442_695_040_888_963_407);
        (self.0 >> 33) as u32
    }

    fn chip(&mut self, word: u16) -> Pic16C54 {
        let mut files: [u8; 32] = std::array::from_fn(|_| self.roll() as u8);
        let f = usize::from(word & 31);
        let edge = self.roll();
        if edge.is_multiple_of(4) {
            files[f] = [0, 1, 255, 16][(edge >> 8) as usize % 4];
        }
        let w = self.roll();
        let w = if w.is_multiple_of(4) {
            files[f]
        } else {
            (w >> 8) as u8
        };
        Pic16C54 {
            program: vec![word; 512].into(),
            w,
            files,
            pc: self.roll() as u16 & 0x1ff,
            stack: std::array::from_fn(|_| self.roll() as u16 & 0x1ff),
            option: self.roll() as u8 & 0x3f,
            tris: [self.roll() as u8 & 15, self.roll() as u8],
            prescaler: self.roll() as u8,
            timer_rests: self.roll() as u8 & 3,
            quarter: self.roll() as u8 & 3,
            seen: self.roll() & 0xfff,
            flush: self.roll().is_multiple_of(8),
            asleep: self.roll().is_multiple_of(16),
        }
    }
}

fn digest(chip: &Pic16C54) -> u32 {
    let words = [
        chip.w.into(),
        chip.pc.into(),
        chip.stack[0].into(),
        chip.stack[1].into(),
        chip.option.into(),
        chip.tris[0].into(),
        chip.tris[1].into(),
        chip.prescaler.into(),
        chip.timer_rests.into(),
        chip.quarter.into(),
        chip.seen,
        chip.flush.into(),
        chip.asleep.into(),
        chip.ask(0),
    ];
    let files = chip.files.iter().map(|&file| u32::from(file));
    words
        .into_iter()
        .chain(files)
        .fold(2_166_136_261, |hash, n| (hash ^ n).wrapping_mul(16_777_619))
}

#[test]
fn every_word_agrees_with_lean_from_random_states() {
    let (digests, rest) = DIGESTS.as_chunks::<4>();
    assert!(rest.is_empty());
    assert_eq!(digests.len(), 4096 * STATES);
    let mut dice = Dice(355);
    for (i, &expected) in digests.iter().enumerate() {
        let word = (i / STATES) as u16;
        let start = dice.chip(word);
        let mut chip = start.clone();
        for _ in 0..CLOCKS {
            chip.send(0, dice.roll() & 0xfff);
        }
        assert_eq!(
            digest(&chip),
            u32::from_le_bytes(expected),
            "word {word:03x}\n  before {start:x?}\n  after  {chip:x?}"
        );
    }
}
