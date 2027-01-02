//! Find the cartridge addresses that a program stores to, without running it.
//!
//! A run only shows the registers that the program reaches in time. The ROM
//! holds every store instruction, between data that looks the same.
use lemurs_nes_accelerator::watch::Target;
use std::collections::BTreeMap;

/// STA, STX and STY with an absolute address.
const STORES: [u8; 3] = [0x8d, 0x8e, 0x8c];

/// The length of an instruction, or 0 for an opcode that programs avoid.
const fn length(opcode: u8) -> usize {
    match opcode {
        0x00 | 0x40 | 0x60 => 1,
        0x20 => 3,
        _ => match opcode & 31 {
            0x00 | 0x02 if opcode == 0xa0 || opcode == 0xa2 || opcode == 0xc0 || opcode == 0xe0 => {
                2
            }
            0x01 | 0x05 | 0x06 | 0x10 | 0x11 | 0x15 | 0x16 => 2,
            0x04 | 0x14 if matches!(opcode, 0x24 | 0x84 | 0x94 | 0xa4 | 0xb4 | 0xc4 | 0xe4) => 2,
            0x08 | 0x18 | 0x0a => 1,
            0x1a if matches!(opcode, 0x9a | 0xba) => 1,
            0x09 if opcode != 0x89 => 2,
            0x0c if opcode != 0x0c => 3,
            0x1c if opcode == 0xbc => 3,
            0x0d | 0x0e | 0x19 | 0x1d => 3,
            0x1e if opcode != 0x9e => 3,
            _ => 0,
        },
    }
}

/// Whether three instructions in a row make sense from here.
fn reads_like_code(program: &[u8], mut at: usize) -> bool {
    for _ in 0..3 {
        let Some(&opcode) = program.get(at) else {
            return true;
        };
        match length(opcode) {
            0 => return false,
            n => at += n,
        }
        if matches!(opcode, 0x4c | 0x60 | 0x6c | 0x40) {
            return true;
        }
    }
    true
}

/// The addresses from $4020 up that at least two stores name, with their number.
/// Chance alone seldom repeats an address.
pub fn stores(program: &[u8]) -> BTreeMap<u16, Target> {
    let mut counts = BTreeMap::new();
    for (at, window) in program.windows(3).enumerate() {
        let address = u16::from_le_bytes([window[1], window[2]]);
        if STORES.contains(&window[0]) && address >= 0x4020 && reads_like_code(program, at + 3) {
            *counts.entry(address).or_insert(0) += 1;
        }
    }
    let common = counts.into_iter().filter(|&(_, n)| n >= 2);
    common
        .map(|(address, n)| (address, Target::found(n)))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn repeated_stores_count_and_data_does_not() {
        let mut program = vec![0xff; 64];
        // LDA #1, STA $8000, LDX #2, STX $a001, RTS, twice.
        let code = [0xa9, 1, 0x8d, 0, 0x80, 0xa2, 2, 0x8e, 1, 0xa0, 0x60];
        program[8..19].copy_from_slice(&code);
        program[30..41].copy_from_slice(&code);
        // The same opcode among bytes that no program runs.
        program[50..53].copy_from_slice(&[0x8d, 0, 0x90]);
        program[56..59].copy_from_slice(&[0x8d, 0, 0x90]);
        let found: Vec<_> = stores(&program)
            .into_iter()
            .map(|(a, t)| (a, t.times))
            .collect();
        assert_eq!(found, [(0x8000, 2), (0xa001, 2)]);
    }

    #[test]
    fn documented_lengths() {
        for (opcode, n) in [
            (0xa9, 2),
            (0xad, 3),
            (0x0a, 1),
            (0xbd, 3),
            (0xb1, 2),
            (0x6c, 3),
        ] {
            assert_eq!(length(opcode), n, "{opcode:02x}");
        }
        for (opcode, n) in [
            (0x02, 0),
            (0x9e, 0),
            (0x1a, 0),
            (0xa2, 2),
            (0x24, 2),
            (0x2c, 3),
        ] {
            assert_eq!(length(opcode), n, "{opcode:02x}");
        }
    }
}
