use super::Ppu;

fn compare<const VIDEO: bool>(initial: &Ppu, dots: u32, case: u32) {
    let mut scalar = initial.clone();
    let mut batched = initial.clone();
    for _ in 0..dots {
        scalar.tick::<VIDEO>();
    }
    batched.catch_up::<VIDEO>(dots);
    let line = initial.scanline;
    for (plane, expected, actual) in [
        ("color", &scalar.video.pixels, &batched.video.pixels),
        ("emphasis", &scalar.video.emphasis, &batched.video.emphasis),
    ] {
        assert_eq!(expected.len(), actual.len());
        if let Some(x) = expected.iter().zip(actual.iter()).position(|(a, b)| a != b) {
            panic!(
                "{plane} ({x}, {line}), case {case}: scalar {}, batched {}",
                expected[x], actual[x]
            );
        }
    }
    assert_eq!(
        scalar.status, batched.status,
        "status at line {line}, case {case}"
    );
    assert_eq!(scalar.v, batched.v, "scroll at line {line}, case {case}");
    assert_eq!(
        scalar.sprites, batched.sprites,
        "sprite state at line {line}, case {case}"
    );
    assert!(
        scalar == batched,
        "PPU state at line {line}, case {case}, video {VIDEO}"
    );
}

#[test]
fn batched_lines_match_scalar_state_across_scroll_sprite_and_clipping_modes() {
    let mut seed = 0x936a_f835_u32;
    let mut next = || {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        seed
    };
    let chr = std::array::from_fn::<_, 8192, _>(|_| next() as u8);
    let mut p = Ppu::new(&chr, true);
    p.warming = false;
    for case in 0..1024 {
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
        p.vertical = case & 8 == 0;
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
        for byte in &mut p.ciram {
            *byte = next() as u8;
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
