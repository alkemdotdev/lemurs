//! Graphics, sprites and zero page stored beside the code.
use super::{asm, rng::Rng};

// Offsets from the start of the 16 KiB half that holds the program. Tables
// take its first 8 KiB bank. Code takes the second, which no board can move.
pub const ROUTINES: u16 = 0x0100;
pub const SPRITES: u16 = 0x0400;
pub const NOISE: u16 = 0x0600;
pub const TILES: u16 = 0x0700;
pub const NAMES: u16 = 0x0b00;
pub const ZERO_PAGE: u16 = 0x0c00;
pub const PALETTE: u16 = 0x0d00;
pub const CODE: u16 = 0x2040;
pub const CODE_END: u16 = 0x3e00;
/// Offsets of two routines that every 8 KiB bank repeats. The second one
/// starts on the last byte of a bank and continues in the next window.
pub const BANKED: u16 = 0x1e00;
pub const CROSSING: u16 = 0x1fff;

/// Sixteen zero-page pointers into memory that any instruction may use.
pub const POINTERS: u8 = 0xd0;

/// Wild jumps land in the bytes around a program. Leave out the opcodes that
/// stop the CPU, or most cases would end early.
pub fn filler(rng: &mut Rng, size: usize) -> Vec<u8> {
    match rng.pick(&[None, None, Some(0x60), Some(0xea), Some(0x40)]) {
        Some(byte) => vec![byte; size],
        None => noise(rng, size),
    }
}

fn noise(rng: &mut Rng, size: usize) -> Vec<u8> {
    let mut bytes = rng.bytes(size);
    for byte in &mut bytes {
        if asm::jams(*byte) {
            *byte ^= 0x88;
        }
    }
    bytes
}

/// Fill the table bank.
pub fn write(rng: &mut Rng, bank: &mut [u8]) {
    let mut put = |offset: u16, bytes: &[u8]| {
        bank[usize::from(offset)..][..bytes.len()].copy_from_slice(bytes);
    };
    for page in [SPRITES, SPRITES + 0x100] {
        put(page, &sprites(rng));
    }
    put(NOISE, &noise(rng, 0x100));
    put(TILES, &patterns(rng, 0x400));
    let limit = rng.pick(&[4, 64, 256]);
    let names: Vec<_> = (0..0x100).map(|_| rng.below(limit) as u8).collect();
    put(NAMES, &names);
    // Distinct colors expose any wrong palette index.
    let mut colors: Vec<u8> = (0..64).collect();
    for i in (1..64).rev() {
        colors.swap(i, rng.below(i + 1));
    }
    put(PALETTE, &colors.repeat(4));
    let mut zero = rng.bytes(0x100);
    zero[..0x20].fill(0);
    for pointer in zero[usize::from(POINTERS)..0xf0].as_chunks_mut::<2>().0 {
        pointer[1] = rng.pick(&[0x03, 0x06, 0x07, 0x0b, 0x1e, 0x60, 0x82, 0xb2, 0xf2]);
    }
    put(ZERO_PAGE, &zero);
}

/// Solid, striped, sparse, empty and random tiles. A sprite-zero hit needs
/// opaque pixels on both layers. Priority needs transparent ones.
pub fn patterns(rng: &mut Rng, size: usize) -> Vec<u8> {
    let mut out = Vec::with_capacity(size);
    while out.len() < size {
        let style = rng.below(6);
        for plane in 0..2 {
            for row in 0..8 {
                out.push(match style {
                    0 => 0,
                    1 => 0xff,
                    2 => 0x55 << (row & 1),
                    3 => u8::from(row == plane) << rng.below(8),
                    _ => rng.byte(),
                });
            }
        }
    }
    out
}

fn sprites(rng: &mut Rng) -> [u8; 256] {
    let style = rng.below(6);
    let line = rng.below(232);
    let mut page = [0; 256];
    for (i, sprite) in page.as_chunks_mut::<4>().0.iter_mut().enumerate() {
        let y = match style {
            0 => rng.byte(),
            // Up to 64 sprites compete for the eight slots of a few lines.
            1 => (line + rng.below(12)) as u8,
            2 => (line + i / 8 * 9) as u8,
            3 => rng.pick(&[0, 1, 7, 15, 231, 238, 239, 240, 254, 255]),
            4 if i > 7 => 0xf0 | rng.below(16) as u8,
            _ => (i * 4) as u8,
        };
        let x = match rng.below(4) {
            0 => rng.pick(&[0, 1, 7, 8, 247, 248, 249, 254, 255]),
            _ => rng.byte(),
        };
        *sprite = [y, rng.byte(), rng.byte(), x];
    }
    // Put sprite zero on the screen, sometimes where only one column shows.
    if rng.one_in(2) {
        page[0] = rng.below(238) as u8;
        if rng.one_in(4) {
            page[3] = 255;
        }
    }
    page
}
