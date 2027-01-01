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
    p.ciram[0x100] = 0x21;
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
