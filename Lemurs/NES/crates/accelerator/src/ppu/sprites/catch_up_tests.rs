use super::Ppu;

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
        p.prepare_rows(p.scanline, p.scanline + 1);
        p.frame = u64::from(next());
        p.odd = p.frame & 1 != 0;
        p.mask = next() as u8;
        if p.mask & 0x18 == 0 {
            p.mask |= 8;
        }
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
