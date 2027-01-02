//! Repeat the random accesses that Lean ran on every board. Lean writes each
//! access with a digest of the state after it, so a failure names the board and
//! the first access on which both models differ.
use super::{Board, table};

const BYTES: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/board_vectors.bin"));

/// The same sizes as `Boards.setups` in Lean.
const SETUPS: [[u8; 5]; 4] = [
    [8, 16, 7, 0, 0],
    [32, 32, 9, 7, 1],
    [2, 0, 0, 7, 9],
    [3, 1, 7, 0, 1],
];

/// Each chip byte depends on its bank and its offset.
pub(super) fn pattern(size: usize) -> impl Iterator<Item = u8> {
    (0..size).map(|i| ((i >> 10) * 37 + i * 11 + (i >> 18)) as u8)
}

/// An image for a board with one of four sets of chips. A board that needs an extra
/// ROM gets 1 KiB.
pub(crate) fn image(mapper: u32, submapper: u32, setup: usize) -> Vec<u8> {
    let [prg, chr, work, chr_ram, flags] = SETUPS[setup];
    let wiring = table::find(mapper as u16, submapper as u8);
    let extra = wiring.is_some_and(|wiring| wiring.needs_extra_rom);
    let mut image = b"NES\x1a".to_vec();
    image.extend([
        prg,
        chr,
        (mapper as u8 & 15) << 4 | flags,
        mapper as u8 & 0xf0 | 8,
        (mapper >> 8) as u8 | (submapper as u8) << 4,
        0,
        work,
        chr_ram,
        0,
        0,
        extra.into(),
        0,
    ]);
    image.extend(pattern(usize::from(prg) * 16384));
    image.extend(pattern(usize::from(chr) * 8192));
    image.extend(pattern(if extra { 1024 } else { 0 }));
    image
}

/// A board with the usual chips, for tests of the whole bus.
pub(crate) fn image_for_test(mapper: u32, submapper: u32) -> Vec<u8> {
    image(mapper, submapper, 0)
}

fn mix(hash: u32, n: u32) -> u32 {
    (hash ^ n).wrapping_mul(16_777_619)
}

fn digest(board: &Board, answer: u32) -> u32 {
    let slots = board
        .map
        .cpu
        .iter()
        .chain(&board.map.ppu)
        .map(|slot| slot.0);
    [answer, u32::from(board.irq())]
        .into_iter()
        .chain(slots)
        .chain(board.core.r)
        .fold(2_166_136_261, mix)
}

fn access(board: &mut Board, [kind, addr, value]: [u32; 3], time: u64) -> u32 {
    let (a, v) = (addr as u16, value as u8);
    match kind {
        0 => board.cpu_write_at(a, v, time),
        1 => return board.cpu_fetch(a, v, time).into(),
        2 => return board.ppu_fetch(a).into(),
        3 => board.ppu_write(a, v),
        4 => board.observe(a, 3 * time + u64::from(value % 3)),
        // Each cycle has another address, for a chip that watches them.
        5 if board.wiring.addressed.is_some() => (0..value).for_each(|i| {
            board.follow((addr + i * i * 16) as u16);
            board.advance(1);
        }),
        5 => board.advance(value),
        7 => board.insert_side(value as usize % 3).unwrap(),
        8 => board.type_key(v).unwrap(),
        _ => board.soft_reset(),
    }
    0
}

#[test]
fn every_board_agrees_with_lean_after_each_random_access() {
    let (words, rest) = BYTES.as_chunks::<4>();
    assert!(rest.is_empty());
    let mut words = words.iter().map(|&bytes| u32::from_le_bytes(bytes));
    let mut boards = 0;
    let mut failures = Vec::new();
    while let Some(mapper) = words.next() {
        let [submapper, setup, count] = [(); 3].map(|()| words.next().expect("a whole title"));
        let script: Vec<u32> = words.by_ref().take(3 * count as usize).collect();
        let parsed = Board::parse(&image(mapper, submapper, setup as usize));
        let Ok(mut board) = parsed else {
            assert_eq!(
                count, 0,
                "mapper {mapper}.{submapper} setup {setup}: Rust rejects the image"
            );
            continue;
        };
        assert_ne!(
            count, 0,
            "mapper {mapper}.{submapper} setup {setup}: Lean rejects the image"
        );
        // A disk drive gets two sides of noise, which has a byte after every gap.
        board = board.with_disk(pattern(2 * super::disk::TRACK).collect());
        boards += 1;
        for (i, &[op, value, expected]) in script.as_chunks::<3>().0.iter().enumerate() {
            let step = [op & 255, op >> 8, value];
            let before = board.describe();
            let answer = access(&mut board, step, 7 * i as u64);
            if digest(&board, answer) != expected {
                let after = board.describe();
                failures.push(format!(
                    "mapper {mapper}.{submapper} setup {setup}, access {i}: {step:x?} answered \
                     {answer:#x}\n  before {before}\n  after  {after}"
                ));
                break;
            }
        }
    }
    assert!(boards >= table::BOARDS.len(), "{boards} boards ran");
    let shown = failures.len().min(12);
    assert!(
        failures.is_empty(),
        "{} failures, first {shown}:\n{}",
        failures.len(),
        failures[..shown].join("\n")
    );
}

/// The event-driven bus lets the counter of a mapper chip run ahead of the program.
#[test]
fn every_counter_keeps_its_pin_for_as_long_as_it_promises() {
    for wiring in table::BOARDS
        .iter()
        .filter(|wiring| wiring.ticker.is_some())
    {
        let image = image(wiring.mapper.into(), wiring.submappers[0].into(), 0);
        let mut board = Board::parse(&image).unwrap();
        for i in 0..2000u32 {
            let (addr, value) = (0x6000 + i * 7919 % 0xa000, (i * 31) ^ (i >> 3));
            board.cpu_write_at(addr as u16, value as u8, i.into());
            let (pin, quiet) = (board.irq(), board.cycles_to_irq(300));
            let mut step = board.clone();
            for cycle in 0..quiet {
                step.advance(1);
                assert_eq!(step.irq(), pin, "{} cycle {cycle} of {quiet}", wiring.name);
            }
            board.advance(quiet);
            assert_eq!(board, step, "{}", wiring.name);
            board.advance(1);
        }
    }
}
