//! Synthetic PRG and CHR banks each contain their own index.
use super::{Board, Mapper};

fn image(flags: u8, prg: u8, chr: u8) -> Vec<u8> {
    let mut rom = vec![0; 16];
    rom[..4].copy_from_slice(b"NES\x1a");
    rom[4..7].copy_from_slice(&[prg, chr, flags]);
    if flags & 4 != 0 {
        rom.extend((0..512).map(|i| i as u8));
    }
    for (count, size) in [(usize::from(prg) * 2, 8192), (usize::from(chr) * 8, 1024)] {
        for bank in 0..count {
            rom.extend(std::iter::repeat_n(bank as u8, size));
        }
    }
    rom
}

fn nes2(mut rom: Vec<u8>, part: u8) -> Vec<u8> {
    rom[7] = 8;
    rom[8] = part << 4;
    rom
}

fn select(b: &mut Board, register: u8, value: u8) {
    // Mirrors of $8000 and $8001.
    b.cpu_write(0x9ffe, register);
    b.cpu_write(0x9fff, value);
}

fn check_prg(b: &Board, banks: [u8; 4]) {
    for (i, bank) in banks.into_iter().enumerate() {
        let addr = 0x8000 + (i as u16) * 8192;
        for a in [addr, addr + 8191] {
            assert_eq!(b.cpu_read(a, 0xff), bank, "CPU {a:#06x}");
        }
    }
}

fn check_chr(b: &Board, banks: [u8; 8]) {
    for (i, bank) in banks.into_iter().enumerate() {
        let addr = (i as u16) * 1024;
        for a in [addr, addr + 1023] {
            assert_eq!(b.ppu_read(a), bank, "PPU {a:#06x}");
        }
    }
}

#[test]
fn cnrom_conflicts_use_the_driven_byte_of_the_mirrored_prg() {
    let rom = image(0x31, 1, 4);
    for (image, expected) in [
        (rom.clone(), 8),
        (nes2(rom.clone(), 0), 8),
        (nes2(rom.clone(), 1), 24),
        (nes2(rom, 2), 8),
    ] {
        let mut b = Board::parse(&image).unwrap();
        assert!(!b.clocks_irq());
        b.cpu_write(0xffff, 3); // Mirrored ROM drives $01.
        b.ppu_write(0, 0xde); // ROM ignores writes.
        assert_eq!(b.ppu_read(0), expected);
        b.cpu_write(0x8000, 4); // Bank 4 wraps to 0.
        check_chr(&b, [0, 1, 2, 3, 4, 5, 6, 7]);
        check_prg(&b, [0, 1, 0, 1]);
    }
}

#[test]
fn mmc3_select_switches_both_windows_before_the_next_data_write() {
    let mut b = Board::parse(&image(0x40, 4, 2)).unwrap();
    assert!(b.clocks_irq());
    check_prg(&b, [0, 1, 6, 7]);
    check_chr(&b, [0, 1, 2, 3, 4, 5, 6, 7]);
    for (index, value) in [9, 13, 31, 2, 3, 4, 0xc3, 0x0c].into_iter().enumerate() {
        select(&mut b, index as u8, value);
    }
    for mode in [0, 0x40, 0xc0, 0x80, 0] {
        b.cpu_write(0x8000, mode);
        check_prg(
            &b,
            if mode & 0x40 == 0 {
                [3, 4, 6, 7]
            } else {
                [6, 4, 3, 7]
            },
        );
        check_chr(
            &b,
            if mode & 0x80 == 0 {
                [8, 9, 12, 13, 15, 2, 3, 4]
            } else {
                [15, 2, 3, 4, 8, 9, 12, 13]
            },
        );
    }
}

#[test]
fn mmc3_chr_ram_keeps_aliases_across_bank_changes() {
    let mut b = Board::parse(&image(0x40, 2, 0)).unwrap();
    select(&mut b, 5, 0);
    b.ppu_write(0x1dbe, 0xab);
    assert_eq!(b.ppu_read(0x1be), 0xab);
    select(&mut b, 5, 1);
    assert_eq!(b.ppu_read(0x1dbe), 0);
    select(&mut b, 0x85, 8); // Missing high bank lines wrap to zero.
    assert_eq!(b.ppu_read(0x0dbe), 0xab);
}

#[test]
fn mmc3_respects_fixed_and_four_screen_wiring() {
    fn tables(b: &mut Board) -> [u8; 4] {
        for i in 0..4 {
            b.ppu_write(0x2001 + 0x400 * i, 1 + i as u8);
        }
        [0x3001, 0x2401, 0x3801, 0x2c01].map(|a| b.ppu_read(a))
    }
    let mut b = Board::parse(&image(0x41, 2, 1)).unwrap();
    assert_eq!(tables(&mut b), [3, 4, 3, 4]);
    b.cpu_write(0xbffe, 1);
    assert_eq!(tables(&mut b), [2, 2, 4, 4]);
    b.cpu_write(0xa000, 0);
    assert_eq!(tables(&mut b), [3, 4, 3, 4]);
    let mut fixed = Board::parse(&nes2(image(0x41, 2, 1), 2)).unwrap();
    fixed.cpu_write(0xa000, 1);
    assert_eq!(tables(&mut fixed), [3, 4, 3, 4]);
    let mut four = Board::parse(&image(0x48, 2, 1)).unwrap();
    four.cpu_write(0xa000, 0);
    assert_eq!(tables(&mut four), [1, 2, 3, 4]);
}

#[test]
fn mmc3_work_ram_protection_and_open_bus() {
    let mut b = Board::parse(&image(0x40, 2, 1)).unwrap();
    b.cpu_write(0x6000, 9);
    b.cpu_write(0xbfff, 0xc0);
    b.cpu_write(0x6000, 7);
    assert_eq!(b.cpu_read(0x6000, 3), 9);
    b.cpu_write(0xa001, 0);
    b.cpu_write(0x6000, 8);
    assert_eq!(b.cpu_read(0x6000, 3), 3);
    b.cpu_write(0xa001, 0x80);
    assert_eq!(b.cpu_read(0x6000, 3), 9);
    b.cpu_write(0x6000, 5);
    // Only MMC6 ties the RAM to a bit of the bank select register.
    b.cpu_write(0x8000, 6);
    assert_eq!(b.cpu_read(0x6000, 3), 5);
}

#[test]
fn nes2_exponent_sizes_trainer_and_explicit_ram() {
    let mut rom = nes2(image(0x30, 1, 1), 1);
    rom[4] = 56;
    rom[5] = 52;
    rom[9] = 0xff;
    let mut b = Board::parse(&rom).unwrap();
    assert!(b.ram().is_empty());
    b.cpu_write(0x6000, 5);
    assert_eq!(b.cpu_read(0x6000, 0x7e), 0x7e);
    check_prg(&b, [0, 1, 0, 1]);
    check_chr(&b, [0, 1, 2, 3, 4, 5, 6, 7]);

    let mut rom = nes2(image(0x46, 2, 0), 0);
    rom[10] = 0x50; // 2 KiB battery-backed WRAM.
    rom[11] = 7; // 8 KiB CHR RAM.
    let mut b = Board::parse(&rom).unwrap();
    assert_eq!(b.ram().len(), 2048);
    assert_eq!(b.cpu_read(0x71ff, 0), 255);
    assert_eq!(b.cpu_read(0x7200, 1), 0);
    b.cpu_write(0x60aa, 7);
    assert_eq!(b.cpu_read(0x78aa, 0), 7);
    b.ppu_write(0x1fff, 0x55);
    assert_eq!(b.ppu_read(0x1fff), 0x55);
}

#[test]
fn mmc6_permissions_and_mirrors() {
    let mut rom = nes2(image(0x42, 2, 1), 1);
    rom[10] = 0x40;
    let mut b = Board::parse(&rom).unwrap();
    assert_eq!(b.ram().len(), 1024);
    assert!(b.set_chip(super::Mmc3Chip::NecBC).is_err());
    let mut mmc3 = Board::parse(&image(0x40, 2, 1)).unwrap();
    assert!(mmc3.set_chip(super::Mmc3Chip::Mmc6).is_err());
    b.cpu_write(0xa001, 0xff);
    b.cpu_write(0x9ffe, 0x20);
    assert_eq!(b.cpu_read(0x7000, 0x55), 0x55);
    b.cpu_write(0xbfff, 0xf0);
    b.cpu_write(0x7000, 0x5a);
    b.cpu_write(0x71ff, 0x5b);
    b.cpu_write(0x7200, 0x62);
    b.cpu_write(0x7fff, 0x63);
    b.cpu_write(0x6000, 1);
    for addr in 0x6000..0x7000 {
        assert_eq!(b.cpu_read(addr, 0x55), 0x55);
    }
    for base in [0x7000, 0x7400, 0x7800, 0x7c00] {
        assert_eq!(b.cpu_read(base, 0x55), 0x5a);
        assert_eq!(b.cpu_read(base + 1023, 0x55), 0x63);
    }
    // Try every read/write mask, including write-only combinations.
    for mask in 0..16 {
        let mut c = b.clone();
        c.cpu_write(0xa001, mask << 4);
        c.cpu_write(0x8000, 0x26); // An ordinary bank select that keeps bit 5
        for (addr, read, write, old) in [
            (0x7000, 2, 1, 0x5a),
            (0x71ff, 2, 1, 0x5b),
            (0x7200, 8, 4, 0x62),
            (0x73ff, 8, 4, 0x63),
        ] {
            let expected = if mask & read != 0 {
                old
            } else if mask & 10 == 0 {
                0x55
            } else {
                0
            };
            assert_eq!(c.cpu_read(addr, 0x55), expected);
            c.cpu_write(addr + 1024, 0x11);
            let changed = mask & read != 0 && mask & write != 0;
            assert_eq!(
                c.ram()[usize::from(addr & 1023)],
                if changed { 0x11 } else { old }
            );
        }
    }
    b.cpu_write(0x8000, 0);
    b.cpu_write(0xa001, 0xf0);
    b.cpu_write(0x8000, 0x20);
    assert_eq!(b.cpu_read(0x7400, 0x55), 0x55);
    b.cpu_write(0xa001, 0xb0);
    assert_eq!(b.cpu_read(0x7400, 0x55), 0x5a);
    rom[10] = 0x50;
    assert!(Board::parse(&rom).is_err());
    rom[10] = 0x40;
    rom[6] |= 8;
    assert!(Board::parse(&rom).is_err());
}

#[test]
fn reject_bad_mapper_headers_and_sizes_before_allocating() {
    for (offset, value) in [
        (7, 9),
        (8, 1),
        (8, 0x10),
        (8, 0x30),
        (8, 0x50),
        (6, 0x42),
        (10, 8),
        (10, 0x77),
        (11, 7),
        (12, 1),
        (13, 1),
        (14, 1),
        (15, 64),
    ] {
        let mut rom = nes2(image(0x40, 2, 1), 0);
        rom[offset] = value;
        assert!(Board::parse(&rom).is_err(), "header[{offset}] = {value:#x}");
    }
    for rom in [
        image(0x40, 1, 1),
        image(0x40, 3, 1),
        image(0x30, 2, 3),
        nes2(image(0x30, 2, 1), 3),
        image(0x30, 4, 1),
        nes2(image(0x40, 2, 0), 0),
    ] {
        assert!(Board::parse(&rom).is_err());
    }
    let mut huge = nes2(image(0x30, 1, 1), 0);
    huge[9] = 0xff;
    huge[4] = 0xff;
    huge[5] = 0xff;
    assert!(Board::parse(&huge).is_err());
    let mut rom = image(0x44, 2, 1);
    assert!(Board::parse(&rom[..rom.len() - 1]).is_err());
    rom.extend_from_slice(&[0; 127]);
    assert!(Board::parse(&rom).is_ok());
    rom.push(0);
    assert!(Board::parse(&rom).is_ok());
    rom.push(0);
    assert!(Board::parse(&rom).is_err());
}

fn edge(board: &mut Board, dot: u64) {
    board.observe(0x2000, dot - 9);
    board.observe(0x1000, dot);
}

#[test]
fn a12_filter_counts_m2_falls_instead_of_elapsed_dots() {
    let mut early = Board::parse(&image(0x40, 2, 1)).unwrap();
    early.cpu_write(0xe001, 0);
    early.observe(0x1000, 8);
    assert!(!early.irq());
    let mut held = early.clone();
    held.observe(0x1000, 80);
    assert!(!held.irq());
    early.observe(0x2000, 11);
    for (phase, dot, expected) in [(0, 17, false), (0, 18, true), (1, 18, false), (1, 19, true)] {
        let mut b = early.clone();
        let Mapper::Mmc3(m) = &mut b.mapper else {
            unreachable!()
        };
        m.m2_phase = phase;
        b.observe(0, 16); // Remaining low does not restart the filter.
        b.observe(0x3000, dot); // A12 is high before nametable mirroring.
        assert_eq!(b.irq(), expected, "phase {phase} dot {dot}");
    }
}

#[test]
fn disabled_irq_keeps_counting_and_acknowledgment_clears_the_pin() {
    let mut b = Board::parse(&image(0x40, 2, 1)).unwrap();
    b.cpu_write(0xc000, 2);
    edge(&mut b, 9);
    assert!(!b.irq_enabled());
    b.cpu_write(0xffff, 0);
    edge(&mut b, 21);
    assert!(!b.irq());
    edge(&mut b, 33);
    assert!(b.irq());
    edge(&mut b, 45);
    assert!(b.irq());
    b.cpu_write(0xfffe, 255);
    assert!(!b.irq() && !b.irq_enabled());
}

#[test]
fn sharp_and_nec_disagree_on_automatic_zero_reload() {
    for part in [0, 2, 4] {
        let mut board = Board::parse(&nes2(image(0x40, 2, 1), part)).unwrap();
        board.cpu_write(0xe001, 0);
        edge(&mut board, 9);
        assert_eq!(board.irq(), part != 4);
        board.cpu_write(0xe000, 0);
        board.cpu_write(0xe001, 0);
        board.cpu_write(0xc001, 0);
        edge(&mut board, 21);
        assert!(board.irq());
    }
}

#[test]
fn consecutive_reload_requests_clear_different_counter_bits() {
    for (part, ram, clocks) in [(0, 0, 0xa8), (1, 4, 0xff), (2, 0, 0xa8), (4, 0, 0xff)] {
        let mut rom = nes2(image(0x40, 2, 1), part);
        rom[10] = ram;
        let mut board = Board::parse(&rom).unwrap();
        board.cpu_write(0xe001, 0);
        board.cpu_write(0xc000, 0x28);
        board.cpu_write(0xc001, 0);
        edge(&mut board, 9);
        board.cpu_write(0xdfff, 0);
        for n in 1..=clocks {
            edge(&mut board, 9 + 12 * n);
            assert_eq!(board.irq(), n == clocks, "part {part} edge {n}");
        }
        board.cpu_write(0xe000, 0);
        board.cpu_write(0xe001, 0);
        board.cpu_write(0xc001, 0);
        edge(&mut board, 21 + 12 * clocks);
        assert!(!board.irq());
        // With a latch of zero the counter rests there. NEC needs a transition.
        edge(&mut board, 33 + 12 * clocks);
        board.cpu_write(0xc000, 0);
        board.cpu_write(0xc001, 0);
        edge(&mut board, 45 + 12 * clocks);
        assert!(board.irq());
        board.cpu_write(0xe000, 0);
        board.cpu_write(0xe001, 0);
        edge(&mut board, 57 + 12 * clocks);
        assert_eq!(board.irq(), part != 4, "part {part}");
    }
}

#[test]
fn known_die_overrides_model_measured_reload_and_zero_behavior() {
    use super::Mmc3Chip::*;
    for (chip, clocks) in [(SharpBC, 0xa8), (SharpA, 0xa8), (NecBC, 0xff), (NecA, 0xf8)] {
        let mut b = Board::parse(&image(0x40, 2, 1)).unwrap();
        b.set_chip(chip).unwrap();
        b.cpu_write(0xe001, 0);
        edge(&mut b, 9);
        assert_eq!(b.irq(), chip == SharpBC);
        b.cpu_write(0xe000, 0);
        b.cpu_write(0xe001, 0);
        b.cpu_write(0xc000, 0x28);
        b.cpu_write(0xc001, 0);
        edge(&mut b, 21);
        b.cpu_write(0xc001, 0);
        for n in 1..=clocks {
            edge(&mut b, 21 + n * 12);
            assert_eq!(b.irq(), n == clocks, "{chip:?} edge {n}");
        }
        for event_driven in [false, true] {
            assert!(crate::Machine::load_mmc3(&image(0x40, 2, 1), chip, event_driven).is_ok());
            assert!(crate::Machine::load_mmc3(&image(0x30, 2, 1), chip, event_driven).is_err());
        }
    }
}

#[test]
fn a_write_that_misses_the_video_chip_changes_only_the_cpu_side() {
    let mut image = vec![0; 16 + 131_072 + 32_768];
    image[..8].copy_from_slice(b"NES\x1a\x08\x04\x40\0");
    let mut board = Board::parse(&image).unwrap();
    let (mut seed, mut missed) = (0x1234_5678u32, 0);
    for step in 0..4000 {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        let (addr, value) = (0x8000 | seed as u16, (seed >> 16) as u8);
        let mut before = board.clone();
        let reaches = board.write_reaches_video(addr, value);
        board.cpu_write(addr, value);
        if reaches {
            continue;
        }
        missed += 1;
        before.prg_base = board.prg_base;
        before.ram_control = board.ram_control;
        let (Mapper::Mmc3(old), Mapper::Mmc3(new)) = (&mut before.mapper, &board.mapper) else {
            unreachable!()
        };
        old.select = new.select;
        old.banks[6..].copy_from_slice(&new.banks[6..]);
        assert_eq!(before, board, "step {step}, ${addr:04x} = ${value:02x}");
    }
    assert!(missed > 500, "only {missed} writes missed it");
}
