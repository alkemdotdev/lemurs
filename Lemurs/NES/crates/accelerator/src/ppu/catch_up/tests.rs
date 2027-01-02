use super::{
    paint::{COLOR, store_row},
    programs::Random,
    still::Columns,
};
use crate::{board::Board, ppu::Ppu};

#[test]
fn a_whole_row_names_exactly_its_new_columns() {
    let mut random = Random::new(1);
    let mut plane = [0; 256];
    for case in 0..20_000 {
        // The painter keeps notes in the two high bits. They never reach the plane.
        let notes = random.byte() & !COLOR;
        let mut row = plane.map(|color| color | notes);
        for _ in 0..random.below(5) {
            row[random.below(256) as usize] = random.byte();
        }
        let colors = row.map(|pixel| pixel & COLOR);
        let is_new = |column: &usize| {
            let here = 8 * column..8 * column + 8;
            colors[here.clone()] != plane[here]
        };
        let expected: Columns = (0..32).filter(is_new).map(|column| 1 << column).sum();
        assert_eq!(store_row(&mut plane, &row), expected, "case {case}");
        assert!(plane == colors, "case {case}");
    }
}

fn compare<const VIDEO: bool>(initial: &Ppu, dots: u32, case: u32) {
    let mut scalar = initial.clone();
    let mut event_driven = initial.clone();
    for _ in 0..dots {
        scalar.tick::<VIDEO>();
    }
    event_driven.catch_up::<VIDEO>(dots);
    let line = initial.scanline;
    for (plane, expected, actual) in [
        ("color", &scalar.video.pixels, &event_driven.video.pixels),
        (
            "emphasis",
            &scalar.video.emphasis,
            &event_driven.video.emphasis,
        ),
    ] {
        assert_eq!(expected.len(), actual.len());
        if let Some(x) = expected.iter().zip(actual.iter()).position(|(a, b)| a != b) {
            panic!(
                "{plane} ({x}, {line}), case {case}: scalar {}, event-driven {}",
                expected[x], actual[x]
            );
        }
    }
    assert_eq!(
        scalar.status, event_driven.status,
        "status at line {line}, case {case}"
    );
    assert_eq!(
        scalar.v, event_driven.v,
        "scroll at line {line}, case {case}"
    );
    assert_eq!(
        scalar.sprites, event_driven.sprites,
        "sprite state at line {line}, case {case}"
    );
    assert!(
        scalar == event_driven,
        "PPU state at line {line}, case {case}, video {VIDEO}"
    );
}

#[test]
fn event_driven_lines_match_scalar_state_across_scroll_sprite_and_clipping_modes() {
    let mut seed = 0x936a_f835_u32;
    let mut next = || {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        seed
    };
    let chr = std::array::from_fn::<_, 8192, _>(|_| next() as u8);
    for case in 0..1024 {
        let vertical = case & 8 == 0;
        let mut p = Ppu::new(&chr, vertical);
        p.warming = false;
        p.scanline = (1 + next() % 239) as u16;
        p.frame = u64::from(next());
        p.odd = p.frame & 1 != 0;
        p.mask = next() as u8;
        if p.mask & 0x18 == 0 {
            p.mask |= 8;
        }
        p.prepare_rows(p.scanline, p.scanline + 1);
        p.ctrl = next() as u8;
        p.v = next() as u16 & 0x7fff;
        p.t = next() as u16 & 0x7fff;
        // Exercise every horizontal scroll offset with both mirroring modes.
        p.fine_x = (case & 7) as u8;
        p.status = next() as u8 & 0x60;
        for byte in &mut p.oam {
            *byte = next() as u8;
        }
        if case % 3 == 0 {
            // Force overflow instead of relying on random sprites to overlap.
            for sprite in p.oam.as_chunks_mut::<4>().0.iter_mut().take(16) {
                sprite[0] = p.scanline as u8;
            }
        }
        for base in [0x2000, if vertical { 0x2400 } else { 0x2800 }] {
            for i in 0..1024 {
                p.board.ppu_write(base + i, next() as u8);
            }
        }
        for color in &mut p.palette {
            *color = next() as u8 & 63;
        }
        p.oam_addr = if case % 5 == 0 { next() as u8 } else { 0 };
        p.sprites.addr = if case % 7 == 0 { next() as u8 & 31 } else { 0 };
        p.sprites.counting = true;
        let mut lanes = || u64::from(next()) | (u64::from(next()) << 32);
        p.sprites.x = lanes();
        p.sprites.lo = lanes();
        p.sprites.hi = lanes();
        // Each lane has sprite, priority and palette bits. Only the first
        // lane can carry the sprite-zero flag.
        p.sprites.flags = (lanes() & 0x2c2c_2c2c_2c2c_2c6c) | 0x1010_1010_1010_1010;
        p.bg_lo = next() as u16;
        p.bg_hi = next() as u16;
        p.attr_lo = next() as u16;
        p.attr_hi = next() as u16;
        compare::<true>(&p, 340, case);
        compare::<false>(&p, 340, case);
    }
}

#[test]
fn pending_mask_address_and_data_refill_keep_their_dot_boundaries() {
    let mut p = Ppu::new(&[0xff; 8192], true);
    p.warming = false;
    p.scanline = 120;
    p.prepare_rows(120, 121);
    p.sprites.counting = true;
    p.mask = 0x1e;
    p.palette[3] = 0x33;
    for case in 0..3 {
        let mut pending = p.clone();
        match case {
            0 => pending.cpu_write(0x2001, 0),
            1 => {
                pending.cpu_write(0x2006, 0x23);
                pending.cpu_write(0x2006, 0xff);
            }
            _ => {
                pending.cpu_read(0x2007);
            }
        }
        for dots in [1, 2, 3, 4, 5, 6, 339, 340, 341] {
            compare::<true>(&pending, dots, case);
        }
    }
}

#[test]
fn new_planes_get_the_emphasis_that_the_old_ones_had() {
    let mut scalar = Ppu::new(&[0xff; 8192], true);
    scalar.warming = false;
    scalar.mask = 0x3e;
    let mut event_driven = scalar.clone();
    for end in [240, 240, 120] {
        for chip in [&mut scalar, &mut event_driven] {
            chip.prepare_rows(0, end);
        }
        (0..341 * 262).for_each(|_| scalar.tick::<true>());
        event_driven.catch_up::<true>(341 * 262);
        assert!(scalar.video == event_driven.video, "{end} rows");
        assert!(scalar.video.emphasis.iter().all(|&byte| byte == 1));
    }
}

#[test]
fn a_short_emphasis_leaves_no_trace_in_the_next_picture() {
    let mut scalar = Ppu::new(&[0xff; 8192], true);
    scalar.warming = false;
    scalar.mask = 0x1e;
    scalar.prepare_video();
    let mut event_driven = scalar.clone();
    // At a deadline the bus ticks the chip itself. Change the emphasis and
    // change it back between two of its whole spans.
    for (write, dots, ticks) in [(0x3e, 341 * 60, 6), (0x1e, 0, 6), (0x1e, 341 * 262, 0)] {
        for chip in [&mut scalar, &mut event_driven] {
            if chip.scanline == 60 && dots != 0 {
                chip.prepare_video();
            }
        }
        (0..dots).for_each(|_| scalar.tick::<true>());
        event_driven.catch_up::<true>(dots);
        for chip in [&mut scalar, &mut event_driven] {
            chip.cpu_write(0x2001, write);
            (0..ticks).for_each(|_| chip.tick::<true>());
        }
        assert!(
            scalar.video == event_driven.video,
            "after writing ${write:02x}"
        );
    }
    assert!(scalar.video.emphasis.iter().all(|&byte| byte == 0));
}

#[test]
fn cnrom_whole_line_reads_the_selected_chr_bank() {
    let mut image = vec![0; 16 + 16384 + 16384];
    image[..7].copy_from_slice(b"NES\x1a\x01\x02\x30");
    image[16] = 0xff;
    image[16 + 16384 + 8192..].fill(0xff);
    let mut p = Ppu::from_board(crate::board::Board::parse(&image).unwrap());
    p.scanline = 20;
    p.prepare_rows(20, 21);
    p.mask = 0x0a;
    p.sprites.counting = true;
    p.palette[3] = 0x27;

    for bank in [0, 1] {
        let mut line = p.clone();
        line.board.cpu_write(0x8000, bank);
        compare::<true>(&line, 340, u32::from(bank));
        compare::<false>(&line, 340, u32::from(bank));
        line.catch_up::<true>(340);
        let expected = if bank == 1 { 0x27 } else { 0 };
        assert!(
            line.video.pixels[16..]
                .iter()
                .all(|&pixel| pixel == expected)
        );
    }
}

/// On this board a byte that the program stores behind a pattern address picks the banks
/// that are RAM. Without any RAM their patterns are gone, in the middle of a line.
#[test]
fn a_store_that_lands_while_drawing_can_take_the_patterns_away() {
    // Mapper 195 with 32 KiB of program, 256 KiB of patterns and no RAM.
    let mut image = b"NES\x1a\x02\x20\x30\xc8\0\0\0\0\0\0\0\0".to_vec();
    image.resize(16 + 0x8000, 0);
    image.extend((0..0x40000).map(|i| (i * 7 + i / 16) as u8));
    let mut board = Board::parse(&image).unwrap();
    // Tiles $00 to $7F come from banks $82 and $83, and tiles $80 to $FF from 0 and 1. A
    // store into bank $82 turns the banks from 0 to 3 into RAM.
    for (register, bank) in [(0, 0x82), (1, 0)] {
        board.cpu_write(0x8000, register);
        board.cpu_write(0x8001, bank);
    }
    for i in 0..0x3c0 {
        board.ppu_write(0x2000 + i, if i & 1 == 0 { 0x12 } else { 0x92 });
    }
    let mut p = Ppu::from_board(board);
    p.palette = std::array::from_fn(|i| i as u8);
    p.scanline = 20;
    p.prepare_rows(20, 22);
    p.mask = 0x0a;
    let mut lost = 0;
    for dot in 1..330 {
        let mut store = p.clone();
        store.dot = dot;
        store.cpu_write(0x2007, 0x55);
        compare::<true>(&store, 341, dot.into());
        compare::<false>(&store, 341, dot.into());
        store.catch_up::<false>(341);
        lost += u32::from(!store.board.plain_video());
    }
    assert!(
        (40..330).contains(&lost),
        "{lost} stores took the patterns away"
    );
}

#[test]
fn rendering_can_begin_on_the_dot_that_an_odd_picture_skips() {
    let mut p = Ppu::new(&[0xff; 8192], true);
    p.warming = false;
    (p.scanline, p.dot, p.odd) = (261, 338, true);
    p.cpu_write(0x2001, 0x1e);
    p.tick::<false>();
    p.tick::<false>();
    // The mask lands now. The picture keeps the dot it would have skipped.
    assert!(p.rendering());
    assert_eq!((p.scanline, p.dot), (261, 340));
    assert_eq!(p.dots_to(0, 0), 1);
    compare::<false>(&p, 1, 0);
    compare::<false>(&p, 342, 0);

    // A mask that lands one dot earlier is in time to skip it.
    (p.scanline, p.dot, p.mask) = (261, 337, 0);
    p.cpu_write(0x2001, 0x1e);
    p.tick::<false>();
    assert_eq!(p.dots_to(0, 0), 2);
    // One that lands after dot 339 cannot bring the dot back.
    (p.scanline, p.dot, p.mask) = (261, 339, 0x1e);
    p.cpu_write(0x2001, 0);
    assert_eq!(p.dots_to(0, 0), 1);
}

#[test]
fn a_read_on_the_dot_before_vertical_blank_postpones_the_nmi() {
    let mut p = Ppu::new(&[0; 8192], true);
    p.warming = false;
    (p.scanline, p.dot, p.ctrl) = (241, 0, 0x80);
    p.cpu_read(0x2002);
    let said = p.dots_to_nmi_change();
    let nmi = (1..).find(|_| {
        p.tick::<false>();
        p.nmi()
    });
    assert_eq!((said, nmi), (Some(262 * 341 + 1), Some(262 * 341 + 1)));
}

/// An MMC3 board with tall sprites, the background on the low table and an
/// interrupt on the next qualified rise of A12.
fn tall_mmc3() -> Ppu {
    let mut image = vec![0; 16 + 32768 + 8192];
    image[..7].copy_from_slice(b"NES\x1a\x02\x01\x40");
    let mut p = Ppu::from_board(Board::parse(&image).unwrap());
    p.warming = false;
    p.cycles = 1000;
    (p.ctrl, p.mask) = (0x20, 0x1e);
    p.oam.fill(0xff);
    p.board.cpu_write(0xe001, 0);
    p
}

fn first_irq(p: &Ppu) -> u32 {
    let mut p = p.clone();
    (1..)
        .find(|_| {
            p.tick::<false>();
            p.board.irq()
        })
        .unwrap()
}

/// Compare the prediction with the dots left, on every dot before the interrupt.
fn follow_to_irq(p: &Ppu, agree: fn(&u32, &u32) -> bool) {
    let mut p = p.clone();
    for left in (1..=first_irq(&p)).rev() {
        let (dot, said) = (p.dot, p.dots_to_mapper_irq().unwrap());
        assert!(agree(&said, &left), "dot {dot}: {said} dots, really {left}");
        p.tick::<false>();
    }
}

#[test]
fn rendering_can_begin_on_any_dot_of_the_sprite_fetches() {
    let mut r = Random::new(1);
    for start in 257..=320 {
        for address in 0..32 {
            let mut p = tall_mmc3();
            // Rendering stopped earlier. Evaluation left these bytes and this
            // address behind, and an older fetch this tile.
            p.sprites.secondary.fill_with(|| r.byte());
            (p.sprites.addr, p.sprites.tile) = (address, r.byte());
            (p.scanline, p.dot, p.mask) = (100, start - 2, 0);
            p.cpu_write(0x2001, 0x1e);
            p.catch_up::<false>(2);
            if !p.board.irq() {
                follow_to_irq(&p, u32::le);
            }
        }
    }
    // While rendering stays on, the prediction is exact from the first fetch.
    for _ in 0..64 {
        let mut p = tall_mmc3();
        p.sprites.secondary.fill_with(|| r.byte());
        (p.scanline, p.dot) = (100, 256);
        follow_to_irq(&p, u32::eq);
    }
}

#[test]
fn the_mapper_interrupt_is_exact_from_the_end_of_a_line() {
    let mut r = Random::new(2);
    for case in 0..400 {
        let mut p = tall_mmc3();
        for sprite in p.oam.as_chunks_mut::<4>().0 {
            *sprite = [r.byte(), r.byte(), 0, 0];
        }
        // Tall and small sprites with the background on either table.
        p.cpu_write(0x2000, [0x20, 0x30, 0x08, 0x10][case % 4]);
        p.board.cpu_write(0xc000, r.byte() & 31);
        p.board.cpu_write(0xc001, 0);
        (p.scanline, p.dot) = (r.below(239) as u16, 320 + r.below(21) as u16);
        let (said, real) = (p.dots_to_mapper_irq().unwrap(), first_irq(&p));
        // The prediction stops at the end of the picture.
        assert_eq!(said, real.min(p.dots_to(240, 0)), "case {case}");
    }
}

#[test]
fn dot_zero_can_raise_the_mapper_interrupt() {
    let mut p = tall_mmc3();
    // The background moves to the high table after the last fetch of a line.
    (p.scanline, p.dot) = (100, 338);
    p.cpu_write(0x2000, 0x30);
    assert_eq!((p.dots_to_mapper_irq(), first_irq(&p)), (Some(3), 3));
}

#[test]
fn the_pre_render_line_can_replace_two_sprites() {
    let mut p = tall_mmc3();
    // The first eight sprites use the low table, all others the high one.
    p.sprites.secondary.fill(0);
    for (i, sprite) in p.oam.as_chunks_mut::<4>().0.iter_mut().enumerate() {
        *sprite = [0, u8::from(i >= 8), 0, 0];
    }
    // Dot 1 of line 261 copies sprites eight and nine over the first two.
    (p.scanline, p.dot, p.oam_addr) = (260, 300, 4 * 8);
    assert_eq!(first_irq(&p), 41 + 341 + 261);
    follow_to_irq(&p, u32::le);
}

#[test]
fn a_moved_sprite_address_hides_the_fetches_of_the_next_line() {
    let mut p = tall_mmc3();
    // Sprite zero uses the low table, so only the second unit clocks.
    p.oam[..4].copy_from_slice(&[10, 2, 0, 0]);
    (p.scanline, p.dot) = (9, 322);
    p.board.cpu_write(0xe000, 0);
    p.board.cpu_write(0xe001, 0);
    let exact = first_irq(&p);
    assert_eq!(p.dots_to_mapper_irq(), Some(exact));
    assert_eq!(exact, 341 - 322 + 269);
    // Evaluation now starts at sprite one and finds nothing in range.
    p.cpu_write(0x2003, 4);
    assert_eq!(first_irq(&p), 341 - 322 + 261);
    assert_eq!(p.dots_to_mapper_irq(), Some(341 - 322 + 261));
}

#[test]
fn an_odd_picture_that_keeps_its_last_dot_clocks_the_mapper_on_time() {
    for phase in 0..3 {
        for low in 1..=12 {
            let mut p = tall_mmc3();
            // The background alone uses the high table, from dot 5 of line 0.
            (p.ctrl, p.mask) = (0x10, 0);
            (p.scanline, p.dot, p.odd) = (261, 338, true);
            p.board.align_clock(phase);
            p.board.observe(0x1000, p.cycles - 20);
            p.board.observe(0, p.cycles + 2 - low);
            p.board.cpu_write(0xe000, 0);
            p.board.cpu_write(0xe001, 0);
            p.cpu_write(0x2001, 0x1e);
            p.tick::<false>();
            p.tick::<false>();
            // Rendering begins on the dot that it would have skipped.
            assert_eq!((p.dot, p.rendering()), (340, true));
            let forecast = p.dots_to_mapper_irq();
            let case = format_args!("clock phase {phase}, A12 low for {low} dots");
            assert_eq!(forecast, Some(first_irq(&p)), "{case}");
        }
    }
}

#[test]
fn stopping_on_dot_256_can_raise_the_mapper_interrupt_on_line_240() {
    let mut p = tall_mmc3();
    (p.scanline, p.dot) = (200, 254);
    (p.v, p.fetch_addr) = (0x0000, 0x2000);
    // The mask lands on dot 256, which still moves the scroll row to 1.
    p.cpu_write(0x2001, 0);
    p.catch_up::<false>(2);
    assert!(!p.rendering());
    assert_eq!(p.v & 0x1000, 0x1000);
    assert!(!p.board.irq());
    let blank = p.dots_to(240, 0);
    assert_eq!(first_irq(&p), blank);
    assert_eq!(p.dots_to_mapper_irq(), Some(blank));
}

#[test]
fn a_latched_position_counts_after_the_sprite_address_moves() {
    let mut p = Ppu::new(&[0; 8192], true);
    p.warming = false;
    (p.scanline, p.mask) = (100, 0x1e);
    p.oam.fill(0xff);
    for sprite in [0, 1, 2, 3, 4, 5, 8, 55] {
        p.oam[4 * sprite] = 100;
    }
    // The faulty search compares this tile number with the line.
    p.oam[4 * 57 + 1] = 100;
    // Six copies and two misses. The next dot reads sprite eight.
    p.catch_up::<false>(64 + 2 * 26 + 1);
    assert_eq!((p.sprites.used, p.oam_addr, p.oam_data), (24, 32, 100));
    // Sprite 54 is elsewhere, but the latched position still takes a place.
    p.cpu_write(0x2003, 4 * 54);
    let quiet = p.dots_to_status_change();
    let overflow = (1..)
        .find(|_| {
            p.tick::<false>();
            p.status & 0x20 != 0
        })
        .unwrap();
    assert_eq!(overflow, 1 + 2 * (4 + 4 + 2 - 1));
    assert!(quiet <= overflow);
}

#[test]
fn a_short_picture_can_collide_on_its_first_pixel() {
    let mut p = Ppu::new(&[0xff; 8192], true);
    p.warming = false;
    (p.scanline, p.dot, p.odd) = (261, 335, true);
    p.mask = 0x1e;
    (p.bg_lo, p.bg_hi) = (0xffff, 0xffff);
    // Sprite zero waits at the right edge, where it could never collide.
    let units = &mut p.sprites;
    (units.x, units.lo, units.flags) = (0xff, 0x80, 0x50);
    let quiet = p.dots_to_status_change();
    let hit = (1..)
        .find(|_| {
            p.tick::<false>();
            p.status & 0x40 != 0
        })
        .unwrap();
    // Dots 336 to 339, then dots 0, 1 and 2 of the early line.
    assert_eq!((hit, quiet), (4 + 3, 4 + 3));
}

#[test]
fn a_hit_on_the_next_line_is_predicted_to_the_dot() {
    let mut p = Ppu::new(&[0xff; 8192], true);
    p.warming = false;
    (p.scanline, p.dot, p.mask) = (100, 320, 0x1e);
    // The first unit holds its sprite. Its counter starts on dot 339.
    let units = &mut p.sprites;
    (units.x, units.lo, units.flags) = (200, 0x80, 0x50);
    while p.scanline == 100 {
        let quiet = p.dots_to_status_change();
        assert_eq!(quiet, p.dots_to(101, 200 + 2), "from dot {}", p.dot);
        p.tick::<false>();
    }
    let hit = (1..).find(|_| {
        p.tick::<false>();
        p.status & 0x40 != 0
    });
    assert_eq!(hit, Some(200 + 2));
}

/// No flag in $2002 may change before the chip says so.
fn check_status_forecast(p: &Ppu) {
    let quiet = p.dots_to_status_change();
    let mut p = p.clone();
    let (from, before) = (p.dot, p.status);
    for dots in 1..quiet {
        p.tick::<false>();
        assert_eq!(p.status, before, "{dots} dots after dot {from}");
    }
}

/// Check every dot before a flag. Return the dot that raises it.
fn follow_to_flag(p: &Ppu, flag: u8) -> u16 {
    let mut p = p.clone();
    while p.status & flag == 0 {
        check_status_forecast(&p);
        p.tick::<false>();
    }
    p.dot
}

#[test]
fn a_flag_on_the_current_line_never_comes_sooner_than_predicted() {
    // Nine sprites in a row raise the overflow flag as early as the chip can.
    let mut nine = Ppu::new(&[0; 8192], true);
    nine.warming = false;
    (nine.scanline, nine.mask) = (100, 0x1e);
    nine.oam.fill(0xff);
    let mut eight = nine.clone();
    nine.oam[..36].fill(100);
    assert_eq!(follow_to_flag(&nine, 0x20), 64 + 2 * 33);

    // After eight, the faulty search takes a tile number for a position.
    for sprite in 0..8 {
        eight.oam[4 * sprite] = 100;
    }
    eight.oam[4 * 9 + 1] = 100;
    assert_eq!(follow_to_flag(&eight, 0x20), 64 + 2 * 34);
    // Rendering that begins after dot 1 keeps eight sprites from an older line, so
    // the search comes first.
    let mut kept = eight.clone();
    (kept.dot, kept.mask, kept.sprites.used) = (1, 0, 32);
    kept.cpu_write(0x2001, 0x1e);
    kept.catch_up::<false>(2);
    assert_eq!(follow_to_flag(&kept, 0x20), 66);

    // Evaluation that starts on byte two or three takes those for positions. No
    // real position is in range, and the ninth match still raises the flag.
    let mut shifted = eight.clone();
    for sprite in shifted.oam.as_chunks_mut::<4>().0 {
        *sprite = [0xff, 96, 96, 96];
    }
    for byte in [2, 3] {
        shifted.oam_addr = byte;
        (shifted.scanline, shifted.dot) = (97, 10);
        follow_to_flag(&shifted, 0x20);
        // The same address can also wait for the next line.
        (shifted.scanline, shifted.dot) = (96, 330);
        check_status_forecast(&shifted);
    }
    // So does an address that moves in the middle of a copy.
    (shifted.scanline, shifted.dot, shifted.oam_addr) = (97, 0, 0);
    shifted.oam[0] = 96;
    shifted.catch_up::<false>(70);
    shifted.cpu_write(0x2003, 2);
    follow_to_flag(&shifted, 0x20);

    // The first dot of an early line ignores the sprite counters.
    let mut early = Ppu::new(&[0xff; 8192], true);
    (early.warming, early.mask) = (false, 0x1e);
    (early.bg_lo, early.bg_hi) = (0xffff, 0xffff);
    let units = &mut early.sprites;
    (units.x, units.lo, units.flags, units.counting) = (100, 0x80, 0x50, true);
    assert_eq!(follow_to_flag(&early, 0x40), 2);

    // On other lines the sprite waits. Two clear pixels come before the opaque one.
    let mut line = early.clone();
    (line.scanline, line.dot, line.sprites.lo) = (99, 320, 0x20);
    assert_eq!(follow_to_flag(&line, 0x40), 100 + 2 + 2);
    // It does not wait if rendering began after dot 339 of the line before.
    (line.dot, line.mask, line.sprites.counting) = (338, 0, false);
    line.cpu_write(0x2001, 0x1e);
    line.catch_up::<false>(2);
    assert_eq!(follow_to_flag(&line, 0x40), 2 + 2);
}

#[test]
fn sprite_memory_rests_until_the_last_dot_of_vertical_blank() {
    let mut p = Ppu::new(&[0; 8192], true);
    p.warming = false;
    (p.scanline, p.dot, p.mask) = (250, 100, 0x1e);
    let rest = p.dots_sprites_rest();
    let first_byte_after = |dots: u32| {
        let mut p = p.clone();
        p.catch_up::<false>(dots);
        p.cpu_write(0x2004, 0x5a);
        p.oam[0]
    };
    // One dot later the pre-render line begins. A write then only moves the address.
    assert_eq!(first_byte_after(rest), 0x5a);
    assert_eq!(first_byte_after(rest + 1), 0);
}
