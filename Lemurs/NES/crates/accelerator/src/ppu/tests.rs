use super::*;

fn blank() -> Ppu {
    Ppu::new(&[0; 8192], false)
}

#[test]
fn cold_writes_and_vblank_have_dot_boundaries() {
    let mut p = blank();
    p.cpu_write(0x2000, 0x80);
    p.cpu_write(0x2005, 0x61);
    assert_eq!((p.ctrl, p.second_write, p.latch), (0, false, 0x61));

    p.scanline = 261;
    p.tick::<false>();
    p.cpu_write(0x2000, 0x80);
    p.scanline = 241;
    p.dot = 0;
    let mut suppressed = p.clone();
    suppressed.cpu_read(0x3ffa);
    suppressed.tick::<false>();
    assert!(!suppressed.nmi());
    p.tick::<false>();
    assert!(p.nmi());
    assert_eq!(p.cpu_read(0x2002), 0x80);
    assert!(!p.nmi());
}

#[test]
fn soft_reset_rephases_the_beam_without_rewinding_or_erasing_memory() {
    let mut p = blank();
    p.frame = 5;
    p.odd = true;
    p.cycles = 500000;
    p.scanline = 240;
    p.dot = 2;
    p.warming = false;
    p.status = 0xe0;
    p.ctrl = 0x80;
    p.mask = 0x18;
    p.v = 0x2100;
    p.oam_addr = 0x83;
    p.oam[0x83] = 0x47;
    p.board.ppu_write(0x2100, 0x21);
    p.soft_reset();
    assert_eq!((p.frame, p.cycles, p.scanline, p.dot), (5, 500000, 0, 0));
    assert!(p.warming && !p.odd && !p.nmi());
    assert_eq!((p.status, p.ctrl, p.mask), (0x80, 0, 0));
    assert_eq!((p.v, p.read(p.v)), (0x2100, 0x21));
    assert_eq!((p.oam_addr, p.oam[0x83]), (0x83, 0x47));
}

#[test]
fn odd_skip_needs_a_rendering_mask_at_dot_339() {
    let mut early = blank();
    early.warming = false;
    early.scanline = 261;
    early.frame = 1;
    early.odd = true;
    early.dot = 337;
    let mut late = early.clone();
    early.cpu_write(0x2001, 8);
    late.tick::<false>();
    late.cpu_write(0x2001, 8);
    for _ in 0..3 {
        early.tick::<false>();
    }
    for _ in 0..2 {
        late.tick::<false>();
    }
    assert_eq!((early.frame, early.scanline, early.dot), (2, 0, 0));
    assert_eq!((late.frame, late.scanline, late.dot), (1, 261, 340));
}

#[test]
fn scroll_carry_and_delayed_refill() {
    assert_eq!(inc_x(31), 0x400);
    assert_eq!(inc_x(0x41f), 0);
    assert_eq!(inc_y(0x73a0), 0x0800);
    assert_eq!(inc_y(0x73c0), 0x03e0);
    assert_eq!(inc_y(0x73e0), 0);
    let mut p = blank();
    p.mask = 8;
    p.v = 0x73bf;
    p.cpu_read(0x2007);
    for _ in 0..4 {
        p.tick::<false>();
    }
    assert_eq!(p.v, 0x73bf);
    p.tick::<false>();
    assert_eq!(p.v, 0xc00);
}

#[test]
fn palette_mirrors_refill_and_partial_bus_decay() {
    let mut p = blank();
    p.v = 0x2f10;
    p.cpu_write(0x2007, 0x57);
    p.v = 0x3f00;
    p.cpu_write(0x2007, 0xef);
    p.cycles = DECAY_DOTS - 1;
    p.v = 0x3f10;
    assert_eq!(p.cpu_read(0x2007), 0xef);
    assert_eq!(p.buffer, 0x57);
    p.tick::<false>();
    assert_eq!(p.cpu_read(0x2000), 0x2f);
}

#[test]
fn nrom_mirroring_and_read_only_patterns() {
    for vertical in [false, true] {
        let mut p = Ppu::new(&[0x55; 8192], vertical);
        p.cpu_write(0x2007, 0x11);
        assert_eq!(p.read(0), 0x55);
        p.v = 0x2000;
        p.cpu_write(0x2007, 0x2a);
        assert_eq!(p.read(0x3000), 0x2a);
        assert_eq!(p.read(0x2400), if vertical { 0 } else { 0x2a });
        assert_eq!(p.read(0x2800), if vertical { 0x2a } else { 0 });
    }
}

#[test]
fn generated_mix_resolves_priority_independently_of_sprite_zero_hit() {
    let behind = 0x71;
    assert_eq!(MIX[(behind << 4) | 2], 0x82);
    assert_eq!(MIX[(behind << 4) | 8], 0x11); // transparent background
    assert_eq!(MIX[(0x51 << 4) | 2], 0x91);
    assert_eq!(MIX[(0x11 << 4) | 2], 0x11);
}

#[test]
fn the_last_visible_pixel_can_show_a_sprite_but_cannot_raise_a_hit() {
    for x in [254, 255] {
        let mut p = Ppu::new(&[0xff; 8192], true);
        p.prepare_video();
        p.mask = 0x1e;
        p.palette[3] = 1;
        p.palette[19] = 2;
        p.oam.fill(255);
        p.oam[..4].copy_from_slice(&[0, 1, 0, x]);
        // Evaluate on line 0, then fetch and shift the sprite on line 1.
        for _ in 0..341 + usize::from(x) + 1 {
            p.tick::<true>();
        }
        assert_eq!(p.planes().unwrap().0[256 + usize::from(x) - 1], 1);
        assert_eq!(p.planes().unwrap().0[256 + usize::from(x)], 2);
        assert_eq!(p.status & 0x40, 0);
        p.tick::<true>();
        assert_eq!(p.status & 0x40 != 0, x == 254);
    }
}

// Stop on the same picture boundary as the console. Compare the signals at
// each dot, so even a one-dot difference in a sprite hit or NMI fails.
fn picture<const VIDEO: bool>(reference: &mut Ppu, candidate: &mut Ppu) {
    loop {
        reference.tick::<true>();
        candidate.tick::<VIDEO>();
        assert_eq!(reference.status, candidate.status);
        assert_eq!(reference.nmi(), candidate.nmi());
        assert_eq!(reference.oam_data, candidate.oam_data);
        assert_eq!(reference.fetch_addr, candidate.fetch_addr);
        assert_eq!(reference.v, candidate.v);
        if reference.scanline == 240 && reference.dot == 0 {
            assert_eq!(candidate.scanline, 240);
            assert_eq!(candidate.dot, 0);
            assert_eq!(candidate.frame, reference.frame);
            assert_eq!(candidate.cycles, reference.cycles);
            return;
        }
    }
}

#[test]
fn state_only_preserves_hits_and_full_output_can_resume() {
    let mut p = Ppu::new(&[0xff; 8192], true);
    p.ctrl = 0x80;
    p.mask = 0x1e;
    p.oam.fill(255);
    p.oam[..4].copy_from_slice(&[0, 1, 0, 128]);
    p.palette[3] = 11;
    p.palette[19] = 26;
    let mut reference = p.clone();
    reference.prepare_video();
    picture::<false>(&mut reference, &mut p);
    assert!(p.planes().is_none());
    assert!(p.video.pixels.is_empty() && p.video.emphasis.is_empty());
    assert_eq!(p.status & 0x40, 0x40);

    p.prepare_video();
    picture::<true>(&mut reference, &mut p);
    assert!(reference.planes() == p.planes());
    let saved = p.video.clone();
    for machine in [&mut p, &mut reference] {
        machine.cpu_write(0x2001, 0x80); // forced blank, different emphasis
        machine.palette[0] = 5;
    }
    picture::<false>(&mut reference, &mut p);
    assert!(saved.pixels == p.video.pixels && saved.emphasis == p.video.emphasis);
    assert!(reference.planes() != p.planes());

    p.prepare_video();
    picture::<true>(&mut reference, &mut p);
    assert!(reference.planes() == p.planes());
    assert!(p.video.pixels.iter().all(|&v| v == 5));
    assert!(p.video.emphasis.iter().all(|&v| v == 4));
}

#[test]
fn selected_rows_are_rebased_and_keep_edges_outside_the_crop() {
    let mut p = Ppu::new(&[0xff; 8192], true);
    p.mask = 0x7e;
    p.oam.fill(255);
    p.oam[..4].copy_from_slice(&[0, 1, 0, 128]);
    p.palette[3] = 11;
    p.palette[19] = 26;
    let mut reference = p.clone();
    reference.prepare_video();
    for (first, end) in [(238, 240), (0, 2), (1, 2), (2, 10), (239, 240)] {
        p.prepare_rows(first, end);
        picture::<true>(&mut reference, &mut p);
        let (colors, emphasis) = p.planes().unwrap();
        let range = usize::from(first) * 256..usize::from(end) * 256;
        assert_eq!(colors.len(), range.len());
        assert_eq!(emphasis.len(), range.len());
        assert!(colors == &reference.video.pixels[range.clone()]);
        assert!(emphasis == &reference.video.emphasis[range]);
        assert_eq!(p.status & 0x40, 0x40);
    }
}

#[test]
#[should_panic]
fn invalid_row_span_is_rejected_before_allocating() {
    blank().prepare_rows(200, 241);
}

#[test]
fn chr_ram_writes_are_buffered_like_chr_rom_reads() {
    let mut p = Ppu::with_chr_ram(false);
    p.cpu_write(0x2007, 0x5a);
    p.v = 0;
    assert_eq!(p.cpu_read(0x2007), 0);
    assert_eq!(p.cpu_read(0x2007), 0x5a);
}

// A zero reload and enabled interrupts turn the first qualified A12 rise
// into an observable IRQ. Start after at least three low M2 edges.
fn mmc3() -> Ppu {
    let mut image = vec![0; 16 + 32768 + 8192];
    image[..7].copy_from_slice(b"NES\x1a\x02\x01\x40");
    let mut p = Ppu::from_board(Board::parse(&image).unwrap());
    p.board.cpu_write(0xe001, 0);
    p.warming = false;
    p.cycles = 24;
    p
}

#[test]
fn mmc3_sees_address_and_increment_edges_only_when_the_cpu_owns_the_pins() {
    for masked in [false, true] {
        let mut p = mmc3();
        if masked {
            p.mask = 8;
        }
        p.cpu_write(0x2006, 0x10);
        p.cpu_write(0x2006, 0);
        p.tick::<false>();
        assert!(!p.board.irq());
        p.tick::<false>();
        assert_eq!(p.board.irq(), !masked);
        if masked {
            p.cpu_write(0x2001, 0);
            p.tick::<false>();
            assert!(!p.board.irq());
            p.tick::<false>(); // Mask took effect, so v now drives the bus.
            assert!(p.board.irq());
        }
    }
    for read in [false, true] {
        let mut p = mmc3();
        p.v = 0x0fff;
        if read {
            p.cpu_read(0x2007);
        } else {
            p.cpu_write(0x2007, 5);
        }
        assert_eq!(p.v, 0x1000);
        assert!(p.board.irq());
    }
}

#[test]
fn mmc3_observes_background_address_even_on_a_coincident_refill() {
    let mut p = mmc3();
    p.ctrl = 0x10;
    p.mask = 8;
    p.cpu_read(0x2007);
    for _ in 0..4 {
        p.tick::<false>();
        assert!(!p.board.irq());
    }
    p.tick::<false>(); // Dot 5 presents the first high-table pattern address.
    assert_eq!(p.fetch_addr & 0x1000, 0x1000);
    assert!(p.board.irq());
}

#[test]
fn mmc3_observes_empty_sprite_slots_and_counts_when_disabled() {
    let mut p = mmc3();
    p.ctrl = 8;
    p.mask = 0x18;
    p.dot = 338;
    p.oam.fill(0xff);
    p.catch_up::<false>(3); // Dot 339 arms the next line's sprite counters.
    p.board.cpu_write(0xe000, 0);
    p.board.cpu_write(0xc000, 1);
    // Dot 261 reloads 1 even with the interrupt output masked. Delayed
    // execution must include this clock and preserve the next A12 rise.
    p.catch_up::<false>(340);
    p.board.cpu_write(0xe001, 0);
    p.catch_up::<false>(261);
    assert_eq!((p.scanline, p.dot), (2, 260));
    assert!(!p.board.irq());
    p.tick::<false>();
    assert!(p.board.irq());
}

#[test]
fn mmc3_distinguishes_idle_dots_and_preserves_the_fetch_latch() {
    for (line, dot, odd, v, irq) in [
        (1, 340, false, 0, true),    // ordinary idle pattern address
        (239, 340, false, 0, false), // post-render now drives v
        (239, 340, false, 0x1000, true),
        (260, 340, false, 0, false), // pre-render has no idle fetch
        (261, 340, false, 0, true),
        (261, 339, true, 0, false), // shortened scanline
    ] {
        let mut p = mmc3();
        p.ctrl = 0x10;
        p.mask = 8;
        p.scanline = line;
        p.dot = dot;
        p.odd = odd;
        p.v = v;
        p.fetch_addr = 0x2345;
        p.tick::<false>();
        assert_eq!((p.dot, p.fetch_addr), (0, 0x2345));
        assert_eq!(p.board.irq(), irq, "after {line}:{dot} with v={v:04x}");
    }

    let mut p = mmc3();
    p.v = 0x1000;
    p.soft_reset();
    assert!(p.board.irq());
}

#[test]
fn mmc3_high_background_table_clocks_once_on_each_scanline() {
    let mut p = mmc3();
    p.cycles = 0;
    p.ctrl = 0x10;
    p.mask = 0x1e;
    p.oam.fill(0xff);
    p.board.cpu_write(0xc000, 1);
    // The low sprite table qualifies the pattern fetch at dot 325.
    // The idle address interrupts the low interval after the dummy fetches.
    p.catch_up::<false>(325 + 340);
    assert!(!p.board.irq());
    p.tick::<false>();
    assert_eq!((p.scanline, p.dot), (1, 325));
    assert!(p.board.irq());
}

#[test]
fn mmc3_uses_the_sprite_tile_low_bit_for_8x16_fetches() {
    let mut p = mmc3();
    p.ctrl = 0x20;
    p.mask = 0x1e;
    p.oam.fill(0xff);
    p.oam[..8].copy_from_slice(&[0, 2, 0x80, 7, 0, 3, 0, 9]);
    p.catch_up::<false>(261);
    assert_eq!(p.fetch_addr, 0x37);
    assert!(!p.board.irq());
    p.catch_up::<false>(8);
    assert_eq!(p.fetch_addr, 0x1020);
    assert!(p.board.irq());
}
