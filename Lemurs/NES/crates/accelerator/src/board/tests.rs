//! Synthetic PRG and CHR banks each contain their own index.
use super::Board;
use crate::{Options, Region, Startup};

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
fn work_ram_in_two_windows_is_never_lent_out() {
    // Mapper 199 shows a second part of the chip at $5000 if it has one.
    for (shift, second) in [(7, false), (9, true)] {
        let mut rom = nes2(image(0x70, 2, 0), 0);
        rom[7] |= 0xc0;
        rom[10] = shift;
        rom[11] = 7;
        let mut b = Board::parse(&rom).unwrap();
        b.cpu_write(0x5000, 9);
        assert_eq!(b.cpu_read(0x5000, 3), if second { 9 } else { 3 });
        assert_eq!(b.ram_window().is_none(), second);
    }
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
}

#[test]
fn a_trainer_wraps_in_a_small_work_ram() {
    let mut rom = nes2(image(0x46, 2, 1), 0);
    rom[10] = 0x31; // 128 bytes and 512 bytes with a battery.
    let b = Board::parse(&rom).unwrap();
    // $7000 is byte 4096 of the window, which is byte 256 of these 640.
    assert_eq!(
        (b.ram()[256], b.ram()[639], b.ram()[0], b.ram()[127]),
        (0, 127, 128, 255)
    );
}

#[test]
fn pattern_ram_below_one_window_repeats() {
    for (shift, size) in [(1, 128), (2, 256), (3, 512), (4, 1024), (7, 8192)] {
        let mut rom = nes2(image(0x30, 2, 0), 0);
        rom[11] = shift;
        let mut b = Board::parse(&rom).unwrap();
        b.ppu_write(5, 0xab);
        assert_eq!(b.ppu_read(5 + size % 8192), 0xab);
        // The event-driven renderer reads whole windows, so it leaves these chips alone.
        assert_eq!(b.plain_video(), size >= 1024, "{size} bytes");
    }
}

#[test]
fn reject_unknown_boards_and_damaged_images() {
    for (offset, value) in [(7, 11), (8, 15), (8, 0xf0), (14, 1)] {
        let mut rom = nes2(image(0x40, 2, 1), 0);
        rom[offset] = value;
        assert!(Board::parse(&rom).is_err(), "header[{offset}] = {value:#x}");
    }
    assert!(
        Board::parse(&nes2(image(0x40, 2, 0), 0)).is_err(),
        "no patterns"
    );
    let mut huge = nes2(image(0x30, 1, 1), 0);
    huge[9] = 0xff;
    huge[4] = 0xff;
    huge[5] = 0xff;
    assert!(Board::parse(&huge).is_err());
    let mut rom = image(0x44, 2, 1);
    assert!(Board::parse(&rom[..rom.len() - 1]).is_err());
    rom.extend_from_slice(&[0; 128]);
    assert!(Board::parse(&rom).is_ok(), "old dumps can end with a title");
}

#[test]
fn the_header_names_the_console_unless_the_caller_does() {
    use Region::{Dendy, Ntsc, Pal};
    let region = |rom: &[u8], region| {
        let options = Options {
            region,
            ..Options::default()
        };
        Board::load(rom, &options).map(|b| b.region())
    };
    let old = image(0x40, 2, 1);
    let mut new = nes2(old.clone(), 0);
    for (timing, expected) in [(0, Ntsc), (1, Pal), (2, Ntsc), (3, Dendy)] {
        new[12] = timing;
        assert_eq!(region(&new, None), Ok(expected), "byte 12 = {timing}");
    }
    let mut claim = old.clone();
    claim[9] = 1;
    assert_eq!(region(&old, None), Ok(Ntsc));
    assert!(region(&claim, None).is_err(), "byte 9 needs a decision");
    for given in Region::ALL {
        for rom in [&old, &claim, &new] {
            assert_eq!(region(rom, Some(given)), Ok(given));
        }
    }
}

#[test]
fn a_dendy_starts_like_a_famicom_unless_the_caller_objects() {
    let old = image(0x40, 2, 1);
    for region in Region::ALL {
        let startup = |startup| {
            let options = Options {
                region: Some(region),
                startup,
                ..Options::default()
            };
            Board::load(&old, &options).unwrap().startup()
        };
        let usual = match region {
            Region::Dendy => Startup::Famicom,
            _ => Startup::Nes001,
        };
        assert_eq!(startup(None), usual, "{region:?}");
        for given in Startup::ALL {
            assert_eq!(startup(Some(given)), given, "{region:?}");
        }
    }
}

#[test]
fn a_signature_over_the_header_leaves_the_low_mapper_digit() {
    let mut rom = image(0x31, 2, 1);
    rom[7..16].copy_from_slice(b"DiskDude!");
    let board = Board::parse(&rom).unwrap();
    assert!(board.core.pins.vertical);
    assert_eq!(board.wiring.name, "CNROM");
    assert_eq!(board.ram().len(), 8192);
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
        b.align_clock(phase);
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
fn an_mc_acc_counts_the_first_of_every_eight_falls() {
    let mut board = Board::parse(&nes2(image(0x40, 2, 1), 3)).unwrap();
    board.cpu_write(0xe001, 0);
    let pulse = |b: &mut Board, dot: u64| {
        b.observe(0x1000, dot);
        let risen = b.irq();
        b.observe(0x2000, dot + 4);
        (risen, b.irq())
    };
    // A rise never counts. Four dots between two pulses are enough.
    for n in 0..24 {
        assert_eq!(pulse(&mut board, 8 * n), (false, n % 8 == 0), "pulse {n}");
        board.cpu_write(0xe000, 0);
        board.cpu_write(0xe001, 0);
    }
    pulse(&mut board, 200);
    board.cpu_write(0xe000, 0);
    board.cpu_write(0xe001, 0);
    assert!(!pulse(&mut board, 208).1);
    board.cpu_write(0xc001, 0);
    assert!(pulse(&mut board, 216).1, "$C001 starts a new group");
}

/// The counter skips the division for short and long gaps.
#[test]
fn a12_counts_after_three_edges_of_m2_on_every_console() {
    for region in crate::Region::ALL {
        let ratio = crate::region::Ratio::new(region);
        for phase in 0..3u8 {
            // The edges repeat after 5 cycles or 16 dots on PAL.
            for (low, gap) in (0..64u64).flat_map(|low| (1..40u64).map(move |gap| (low, gap))) {
                let mut counter = super::A12Counter::default();
                counter.low_since = low;
                counter.m2_phase = phase;
                counter.ratio = ratio;
                counter.counter = 2;
                counter.observe(0x1000, low + gap);
                let since = |dot: u64| dot.saturating_sub(phase.into());
                let counts = ratio.edges(since(low), since(low + gap)) >= 3;
                let case = format_args!("{region:?}, phase {phase}, dots {low} to {}", low + gap);
                assert_eq!(counter.counter == 1, counts, "{case}");
            }
        }
    }
}

/// The engine presents any number of addresses of a line at once and asks which of
/// them interrupts. Compare all 57,970 spans with their single addresses, each from
/// another state of the counter.
#[test]
fn every_span_of_a_line_acts_like_its_single_addresses() {
    use crate::{Mmc3Chip, Region, region::Ratio};
    let mut seed = 1u32;
    let mut random = |n: u32| {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        seed % n
    };
    let line = 1_000;
    for from in 1..=340u16 {
        for to in from..=340 {
            let (background, sprites) = (random(2) == 1, random(256) as u8 & random(256) as u8);
            let tables = super::PatternTables::new(background, sprites);
            let mut span = super::A12Counter::default();
            if random(2) == 0 {
                span.set_chip(Mmc3Chip::McAcc);
                span.falls = random(8) as u8;
            }
            span.ratio = Ratio::new(Region::ALL[random(3) as usize]);
            span.enabled = true;
            (span.counter, span.latch) = (1 + random(4) as u8, 200);
            (span.a12, span.m2_phase) = (random(2) == 1, random(3) as u8);
            // A12 fell up to twelve dots before the span.
            span.low_since = line + u64::from(from) - 1 - u64::from(random(12));
            let (mut single, mut interrupt) = (span.clone(), None);
            // A tile presents two nametable addresses, then two pattern addresses.
            for dot in (from..=to).filter(|dot| !dot.is_multiple_of(2)) {
                let table = match dot {
                    257..=320 => sprites >> ((dot - 257) / 8) & 1 != 0,
                    _ => background,
                };
                let high = table && (dot - 1) % 8 >= 4;
                single.observe(u16::from(high) << 12, line + u64::from(dot));
                interrupt = interrupt.or(single.pending.then_some(dot));
            }
            let case = format!("{:?}, {tables:?}, dots {from} to {to}", span.chip());
            let mut ahead = span.clone();
            assert_eq!(
                ahead.dot_of_irq(tables, from, to, line),
                interrupt,
                "{case}"
            );
            if interrupt.is_none() {
                // The search goes on with the next line from here.
                assert_eq!(ahead, single, "{case}");
            }
            span.present(tables, from, to, line);
            assert_eq!(span, single, "{case}");
        }
    }
}

#[test]
fn a_write_that_misses_the_video_chip_changes_only_the_cpu_side() {
    // The event-driven engine settles the video chip before a write that reaches it.
    // Any other write must leave alone all that the chip reads or clocks.
    for wiring in super::table::all() {
        let image = super::vectors::image(wiring.mapper.into(), wiring.submappers[0].into(), 0);
        let mut board = Board::parse(&image).unwrap();
        let mut seed = 1u32;
        for i in 0..4000 {
            seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            let addr = 0x4020 + (seed >> 16) as u16 % 0xbfe0;
            let value = (seed >> 8) as u8;
            let reach = board.write_reaches(addr, value, i);
            // One byte of every window stands for the others.
            let shown = (0..15).map(|i| i << 10 | addr & 0x3ff);
            let video = |b: &Board| {
                let bytes: Vec<_> = shown.clone().map(|a| b.ppu_read(a)).collect();
                (b.map.ppu, b.patterns(), b.parts.a12.clone(), bytes)
            };
            let before = (!reach.video).then(|| video(&board));
            let counter = board.parts.a12.clone();
            board.cpu_write_at(addr, value, i);
            if !reach.counter {
                assert!(board.parts.a12 == counter, "{} ${addr:04x}", wiring.name);
            }
            if let Some(before) = before {
                let name = wiring.name;
                assert_eq!(video(&board), before, "{name} ${addr:04x} = {value:#x}");
            }
        }
    }
}

/// The event-driven CPU borrows the whole chip, so nobody else may look at it then.
#[test]
fn work_ram_is_only_lent_out_while_no_other_window_shows_it() {
    let work = super::Memory::Work as usize;
    for wiring in super::table::all() {
        let image = super::vectors::image(wiring.mapper.into(), wiring.submappers[0].into(), 1);
        let mut board = Board::parse(&image).unwrap();
        let mut seed = 7u32;
        for i in 0..2000 {
            seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            let noise = (seed >> 16) as u16;
            let mark = wiring
                .marks
                .get(usize::from(noise) % wiring.marks.len().max(1));
            let addr = mark.map_or(0x4020 + noise % 0xbfe0, |mark| mark | noise & 3);
            board.cpu_write_at(addr, (seed >> 8) as u8, i);
            if board.ram_window().is_some() {
                let others = board.map.cpu[..4].iter().chain(&board.map.cpu[8..]);
                let seen = others.filter(|slot| slot.chip() == work).count();
                assert_eq!(seen, 0, "{} after ${addr:04x}", wiring.name);
            }
        }
    }
}
