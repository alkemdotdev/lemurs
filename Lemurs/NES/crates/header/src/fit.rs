//! How well a board's registers explain the addresses that a program writes.
//!
//! A programmer picks the plainest address of each register, so the bits that a
//! board ignores are usually all 0, or all 1. A program that sets ignored bits
//! in some of its addresses was made for another board. The score is the
//! logarithm of a probability, so it compares boards with few registers and
//! boards with many without a table of known games.
use crate::image::{Board, Format, Header, Region, Wiring};
use lemurs_nes_accelerator::watch::{Bench, Effect, Target};
use std::collections::{BTreeMap, HashMap, HashSet};

/// Values that together move every kind of register.
const VALUES: [u8; 4] = [0x15, 0xea, 0x07, 0xff];

/// An image without a program, to put a board on the bench.
pub fn blank_image(board: Board) -> Vec<u8> {
    let header = Header {
        format: Format::Nes2,
        board,
        wiring: Wiring::Stacked,
        vertical: false,
        battery: false,
        trainer: false,
        program: 0x8000,
        patterns: 0x2000,
        ram: Some([7, 0, 7, 0]),
        region: Region::Ntsc,
        rest: [0; 4],
    };
    let mut image = header.nes2([0; 4]).to_vec();
    image.resize(16 + 0x8000 + 0x2000, 0xff);
    image
}

/// A register, known by what writes do to it in a few states of the board.
/// `None` means that the board ignores the address.
type Class = Option<[Effect; VALUES.len() * 2]>;

/// The registers of one board.
pub struct Registers {
    /// At power-on, and after the start of a serial transfer.
    benches: [Bench; 2],
    numbers: HashMap<Class, u32>,
    known: HashMap<u16, u32>,
    count: f64,
}

/// A class number that stands for no register.
const IGNORED: u32 = 0;

impl Registers {
    pub fn new(board: Board) -> Option<Self> {
        let bench = Bench::new(&blank_image(board)).ok()?;
        let mut serial = bench.clone();
        (0..4).for_each(|i| serial.write(0x8000, 1, 100 * (i + 1)));
        let mut registers = Self {
            benches: [bench, serial],
            numbers: HashMap::from([(None, IGNORED)]),
            known: HashMap::new(),
            count: 0.0,
        };
        let pages = [0x4100, 0x5000, 0x5800, 0x6000, 0x7000, 0x7ff0];
        let pages = pages.into_iter().chain((8..16).map(|n| n << 12));
        let lines = [0, 1, 2, 3, 4, 8, 0x10, 0x20, 0x40, 0x80, 0x100, 0x800];
        let found: HashSet<u32> = pages
            .flat_map(|page| lines.map(|line| page | line))
            .map(|address| registers.class(address))
            .filter(|&class| class != IGNORED)
            .collect();
        registers.count = found.len().max(1) as f64;
        Some(registers)
    }

    fn class(&mut self, address: u16) -> u32 {
        if let Some(&class) = self.known.get(&address) {
            return class;
        }
        let [power, serial] = &mut self.benches;
        let effects: [Effect; VALUES.len() * 2] = std::array::from_fn(|i| {
            let value = VALUES[i % VALUES.len()];
            let bench = if i < VALUES.len() {
                &mut *power
            } else {
                &mut *serial
            };
            bench.effect(address, value)
        });
        let class = (!effects.iter().all(Effect::is_nothing)).then_some(effects);
        let next = self.numbers.len() as u32;
        let number = *self.numbers.entry(class).or_insert(next);
        self.known.insert(address, number);
        number
    }

    /// Whether the board has a register at this address.
    pub fn decodes(&mut self, address: u16) -> bool {
        self.class(address) != IGNORED
    }

    /// The logarithm of the chance that a program for this board writes here.
    fn chance(&mut self, address: u16, target: &Target) -> f64 {
        /// Any address at all.
        const SPREAD: f64 = 1.0 / 65536.0;
        let class = self.class(address);
        if class == IGNORED {
            return (0.02 * SPREAD).ln();
        }
        let free = (0..16)
            .map(|bit| 1u16 << bit)
            .filter(|bit| address ^ bit >= 0x4020 && self.class(address ^ bit) == class)
            .fold(0, |free, bit| free | bit);
        let plain = f64::from(u8::from(address & free == 0));
        let full = f64::from(u8::from(address & free == free));
        // A bus conflict forces the program to look for a fitting ROM byte.
        let matched = f64::from(u8::from(target.same_as_rom == target.times));
        ((0.6 * plain + 0.1 * full) / self.count + 0.2 * matched / 1024.0 + 0.1 * SPREAD).ln()
    }

    /// How much better than chance the board explains what a program wrote while
    /// it ran on this board. A few addresses say less than many.
    pub fn evidence(&mut self, writes: &BTreeMap<u16, Target>) -> f64 {
        let busiest = busiest(writes);
        let count = busiest.len() as f64;
        if busiest.is_empty() {
            return 0.0;
        }
        let sum: f64 = busiest
            .into_iter()
            .map(|(address, target)| self.chance(address, target))
            .sum();
        (sum / count - (1.0f64 / 65536.0).ln()) * count.min(10.0)
    }

    /// The score for all addresses. Higher is better.
    pub fn score(&mut self, writes: &BTreeMap<u16, Target>) -> f64 {
        let busiest = busiest(writes);
        busiest
            .into_iter()
            .map(|(address, target)| self.chance(address, target))
            .sum()
    }
}

/// The addresses that the program writes most. A program that runs wild, or one
/// that uses a table, can touch hundreds.
fn busiest(writes: &BTreeMap<u16, Target>) -> Vec<(u16, &Target)> {
    let mut all: Vec<_> = writes
        .iter()
        .map(|(&address, target)| (address, target))
        .collect();
    all.sort_by_key(|(address, target)| (std::cmp::Reverse(target.times), *address));
    all.truncate(48);
    all
}
