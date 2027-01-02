//! PPU registers at every dot: status polls, raster writes, warm-up and decay.
use crate::asm::Asm;
use crate::cart::{Board, Cart, NMI_COUNT, NMI_CYCLES, Scenario};
use crate::interrupts::{park, prologue, vblank};
use crate::resets::scene;
use crate::run;
use std::collections::{BTreeMap, BTreeSet};

/// Store A in the next free byte of page 3.
fn log(a: &mut Asm, slot: &mut u8) {
    a.i(&[0x8d, *slot, 3]);
    *slot += 1;
}

/// Read $2002 on each cycle around the start and the end of vblank.
fn status_sweep() -> Vec<Scenario> {
    let mut all = vec![];
    for k in 1..=3u64 {
        let clear = (89_342 * k + 261 * 341) / 3;
        for (place, edge) in [("set", vblank(k)), ("clear", clear)] {
            for offset in -4i64..=4 {
                for nmi in [false, true] {
                    // Each form first reads $2002 after this many cycles.
                    for (form, code, lead) in [
                        ("lda", &[0xadu8, 2, 0x20][..], 3u64),
                        ("mirror", &[0xad, 0xfa, 0x3f], 3),
                        ("dummy", &[0xbd, 0xf2, 0x20], 3), // $2002, then $2102
                        ("rmw", &[0x1f, 0xf2, 0x1f], 4),   // SLO reads $1F02, then $2002
                    ] {
                        let mut cart = Cart::new();
                        let mut a = Asm::boot(0x8000);
                        prologue(&mut a, true);
                        a.until(vblank(k - 1) + 3000);
                        a.i(&[0x2c, 2, 0x20]);
                        a.poke(0x2000, if nmi { 0x80 } else { 0 });
                        if nmi && place == "clear" {
                            a.cycle += NMI_CYCLES; // the handler interrupts this wait
                        }
                        let mut slot = 0;
                        a.until((edge as i64 + offset) as u64 - lead - 4);
                        a.i(&[0xa2, 0x10]).i(&[0xa9, 0]);
                        a.raw(code);
                        log(&mut a, &mut slot);
                        for _ in 0..2 {
                            a.i(&[0xad, 2, 0x20]);
                            log(&mut a, &mut slot);
                        }
                        park(&mut a);
                        cart.place(a);
                        let name =
                            format!("status-{place}-k{k}-{offset:+}-{form}-nmi{}", u8::from(nmi));
                        all.push(Scenario::new(name, &cart, k as usize + 2));
                    }
                }
            }
        }
    }
    all
}

/// Read the sprite flags around the pre-render clear. Rendering stops early, so
/// every picture keeps 89,342 dots and the two flags survive until line 261.
fn sprite_flags_clear() -> Vec<Scenario> {
    let mut all = vec![];
    for k in 2..=4u64 {
        let clear = (89_342 * k + 261 * 341) / 3;
        for offset in -3i64..=3 {
            let mut cart = Cart::new();
            cart.chr.fill(0xff);
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until(29_800);
            scene(&mut a);
            // Nine opaque sprites on one line raise both flags.
            a.poke(0x2003, 0);
            for _ in 0..9 {
                for v in [40, 0, 0, 60] {
                    a.poke(0x2004, v);
                }
            }
            a.poke(0x2003, 0);
            let line = |n: u64| (89_342 * k + n * 341) / 3;
            a.until(line(0) + 40);
            a.poke(0x2001, 0x1e);
            a.until(line(200));
            a.poke(0x2001, 0);
            let mut slot = 0;
            a.until((clear as i64 + offset) as u64 - 3);
            for _ in 0..3 {
                a.i(&[0xad, 2, 0x20]);
                log(&mut a, &mut slot);
            }
            park(&mut a);
            cart.place(a);
            all.push(Scenario::new(
                format!("flags-k{k}-{offset:+}"),
                &cart,
                k as usize + 2,
            ));
        }
    }
    all
}

/// Turn NMI on and off inside vblank, with single and double writes.
pub fn control_toggles() -> Vec<Scenario> {
    let sta = |v: u8| vec![0xa9, v, 0x8d, 0, 0x20];
    // Each program first writes $2000 after this many cycles.
    let programs: Vec<(&str, u64, Vec<Vec<u8>>)> = vec![
        ("on", 5, vec![sta(0x80)]),
        ("on-off", 5, vec![sta(0x80), sta(0)]),
        ("on-off-on", 5, vec![sta(0x80), sta(0), sta(0x80)]),
        ("on-on", 5, vec![sta(0x80), sta(0x80)]),
        ("read-on", 9, vec![vec![0xad, 2, 0x20], sta(0x80)]),
        (
            "on-read-off-on",
            5,
            vec![sta(0x80), vec![0xad, 2, 0x20], sta(0), sta(0x80)],
        ),
        // ROL $2000 reads open bus, then writes the old and the shifted byte.
        (
            "rol",
            12,
            vec![vec![0xa9, 0x40, 0x8d, 2, 0x20, 0x18, 0x2e, 0, 0x20]],
        ),
        (
            "lsr",
            10,
            vec![vec![0xa9, 0x80, 0x8d, 2, 0x20, 0x4e, 0, 0x20]],
        ),
        (
            "rol-rol",
            10,
            vec![vec![
                0xa9, 0x40, 0x8d, 2, 0x20, 0x2e, 0, 0x20, 0x2e, 0, 0x20,
            ]],
        ),
    ];
    let mut all = vec![];
    for (name, lead, parts) in programs {
        // The write can beat, match or follow the rise and the fall of the flag.
        for offset in (-8i64..=8).chain([400, 2200]).chain(2270..=2276) {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until(vblank(1) + 3000);
            a.i(&[0x2c, 2, 0x20]);
            a.until((vblank(2) as i64 + offset) as u64 - lead);
            for part in &parts {
                a.raw(part);
            }
            for _ in 0..8 {
                a.i(&[0xe8]);
            }
            park(&mut a);
            cart.place(a);
            all.push(Scenario::new(format!("ctrl-{name}-{offset:+05}"), &cart, 5));
        }
    }
    all
}

/// A loop that takes this many cycles is one dot longer than `lines` scanlines.
fn drift(lines: u64) -> u64 {
    assert_eq!(lines % 3, 1);
    (341 * lines + 1) / 3
}

/// Each pass of the loop moves its port accesses by one dot, so 341 passes visit
/// every dot of a line. The lines between two passes draw without interruption.
pub fn raster_sweeps() -> Vec<Scenario> {
    type Body = Vec<(u8, u8)>; // register and value, or 0xff to read
    let programs: Vec<(&str, u8, Body)> = vec![
        ("mask-off-on", 0x1e, vec![(1, 0), (1, 0x1e)]),
        ("mask-bg-only", 0x1e, vec![(1, 0x0a), (1, 0x1e)]),
        ("mask-grey-emphasis", 0x1e, vec![(1, 0xff), (1, 0x18)]),
        ("ctrl-size-tables", 0x1e, vec![(0, 0x28), (0, 8), (0, 0x10)]),
        ("ctrl-nametable", 0x1e, vec![(0, 1), (0, 2)]),
        (
            "scroll",
            0x1e,
            vec![(5, 0x35), (5, 0x4e), (5, 2), (5, 0x90)],
        ),
        ("address", 0x1e, vec![(6, 0x21), (6, 0x45)]),
        ("address-half", 0x1e, vec![(6, 0x0b), (2, 0xff)]),
        ("data-read", 0x1e, vec![(7, 0xff), (7, 0xff)]),
        ("data-write", 0x1e, vec![(7, 0x3c)]),
        ("oam-read", 0x1e, vec![(4, 0xff), (4, 0xff)]),
        ("oam-write", 0x1e, vec![(4, 0x55)]),
        ("oam-address", 0x1e, vec![(3, 0x2b)]),
        ("oam-address-read", 0x1e, vec![(3, 0x83), (4, 0xff)]),
        ("blank-address", 0, vec![(6, 0x3f), (6, 0x07)]),
        ("blank-data", 0, vec![(7, 0x21), (7, 0xff)]),
        ("blank-oam", 0, vec![(4, 0x77), (1, 0x18), (1, 0)]),
        ("status", 0x1e, vec![(2, 0xff), (2, 0xff)]),
    ];
    let mut all = vec![];
    for (name, mask, body) in programs {
        for lines in [1, 4, 7] {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until(29_800);
            scene(&mut a);
            a.poke(0x2003, 0);
            // LDX #0, TXA, ASL, EOR #$5A, ADC #7, STA $2004, INX, BNE.
            a.raw(&[
                0xa2, 0, 0x8a, 0x0a, 0x49, 0x5a, 0x69, 7, 0x8d, 4, 0x20, 0xe8, 0xd0, 0xf4,
            ]);
            a.cycle += 2 + 256 * (2 + 2 + 2 + 2 + 4 + 2 + 3) - 1;
            a.poke(0x2003, 0);
            a.until(vblank(3) + 50);
            a.poke(0x2001, mask);
            a.i(&[0xa0, 0]);
            a.skip_to_page();
            let begin = a.cycle;
            a.label("line");
            for &(reg, value) in &body {
                if value == 0xff && reg != 1 {
                    a.i(&[0xad, reg, 0x20]).i(&[0x59, 0, 6]).i(&[0x99, 0, 6]);
                } else {
                    a.poke(0x2000 + u16::from(reg), value);
                }
            }
            a.i(&[0xc8]);
            let used = a.cycle - begin + 3;
            a.wait(drift(lines) - used);
            a.abs(0x4c, "line");
            cart.place(a);
            all.push(Scenario::new(format!("raster-{name}-{lines}"), &cart, 14));
        }
    }
    all
}

/// Turn rendering on or off next to the dot that decides the short frame.
fn odd_frames() -> Vec<Scenario> {
    let mut all = vec![];
    for k in 1..=4u64 {
        let decide = (89_342 * k + 261 * 341 + 336) / 3;
        for offset in -4i64..=4 {
            for (name, before, after) in [("on", 0u8, 0x08u8), ("off", 0x10, 0), ("grey", 8, 9)] {
                let mut cart = Cart::new();
                let mut a = Asm::boot(0x8000);
                prologue(&mut a, true);
                a.until(vblank(k) + 200);
                a.i(&[0x2c, 2, 0x20]);
                a.poke(0x2001, before);
                a.poke(0x2000, 0x80);
                a.until((decide as i64 + offset) as u64 - 5);
                a.poke(0x2001, after);
                a.poke(0x2001, 0);
                park(&mut a);
                cart.place(a);
                let name = format!("odd-k{k}-{name}-{offset:+}");
                all.push(Scenario::new(name, &cart, k as usize + 4));
            }
        }
    }
    all
}

/// Write the four inhibited registers and two others next to the end of the
/// warm-up interval.
fn warm_up() -> Vec<Scenario> {
    let end = (261 * 341) / 3;
    let mut all = vec![];
    for reg in [0u8, 1, 5, 6, 3, 7] {
        for offset in -4i64..=4 {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until((end as i64 + offset) as u64 - 5);
            a.poke(0x2000 + u16::from(reg), 0x9f);
            // Open bus always sees the write, even when the register ignores it.
            a.i(&[0xad, 0, 0x20]).i(&[0x8d, 0, 3]);
            a.until(end + 200);
            // A half-written address pair shows whether the toggle moved.
            a.poke(0x2006, 0x21).poke(0x2006, 0x23).poke(0x2007, 0x5a);
            a.i(&[0x2c, 2, 0x20]);
            for at in [0x21u8, 0x23] {
                a.poke(0x2006, 0x21).poke(0x2006, at);
                a.i(&[0xad, 7, 0x20]).i(&[0xad, 7, 0x20]).i(&[0x8d, at, 3]);
            }
            park(&mut a);
            cart.place(a);
            all.push(Scenario::new(format!("warm-{reg}-{offset:+}"), &cart, 4));
        }
    }
    all
}

/// The data latch fades 3,221,591 dots after the last drive, one group at a time.
fn decay() -> Vec<Scenario> {
    let cycles = 3_221_591 / 3;
    let mut all = vec![];
    for offset in -3i64..=3 {
        for (name, refresh) in [("plain", false), ("status-refreshes-high-bits", true)] {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until(40_000);
            a.poke(0x2002, 0xff);
            let drive = a.cycle - 1;
            if refresh {
                a.until(drive + cycles / 2);
                a.i(&[0xad, 2, 0x20]).i(&[0x8d, 0x10, 3]);
            }
            a.until((drive + cycles).strict_add_signed(offset) - 3);
            a.i(&[0xad, 0, 0x20]).i(&[0x8d, 0x11, 3]);
            a.i(&[0xad, 2, 0x20]).i(&[0x8d, 0x12, 3]);
            a.i(&[0xad, 5, 0x20]).i(&[0x8d, 0x13, 3]);
            park(&mut a);
            cart.place(a);
            all.push(Scenario::new(format!("decay-{name}-{offset:+}"), &cart, 39));
        }
    }
    // Wait for the low bits to fade by polling status. The lap count is the test.
    for slide in 0..9u64 {
        let mut cart = Cart::new();
        let mut a = Asm::boot(0x8000);
        prologue(&mut a, true);
        a.until(40_000 + slide);
        a.poke(0x2001, 0x1f & 0xe7); // rendering stays off
        a.poke(0x2000, 0x1f);
        a.label("fade");
        a.i(&[0xad, 2, 0x20]).i(&[0x29, 0x1f]);
        a.rel(0xd0, "fade");
        a.i(&[0xe6, 0x30]);
        a.i(&[0xad, 2, 0x20]).i(&[0x8d, 0x14, 3]);
        // Count until the next picture so the exit cycle reaches RAM.
        a.label("count");
        a.i(&[0xe6, 0x31]);
        a.rel(0xd0, "count");
        a.i(&[0xe6, 0x32]);
        a.abs(0x4c, "count");
        cart.place(a);
        all.push(Scenario::new(format!("decay-poll-{slide}"), &cart, 39));
    }
    all
}

/// Upload patterns through $2007 between and during pictures on a CHR RAM board.
fn pattern_ram() -> Vec<Scenario> {
    [1, 4, 7]
        .map(|lines| {
            let mut cart = Cart::new();
            cart.board = Board::ChrRam;
            let mut a = Asm::boot(0xc000);
            prologue(&mut a, true);
            a.until(29_800);
            scene(&mut a);
            a.poke(0x2006, 0).poke(0x2006, 0);
            a.skip_to_page();
            for _ in 0..16 {
                a.raw(&[
                    0xa2, 0, 0x8a, 0x0a, 0x49, 0x35, 0x8d, 7, 0x20, 0xe8, 0xd0, 0xf6,
                ]);
                a.cycle += 2 + 256 * (2 + 2 + 2 + 4 + 2 + 3) - 1;
            }
            a.until(vblank(3) + 100);
            a.skip_to_page();
            let begin = a.cycle;
            a.label("line");
            // Blank, rewrite one pattern byte, restore the scroll and show it.
            a.poke(0x2001, 0).poke(0x2006, 0);
            a.i(&[0x8c, 6, 0x20]).i(&[0x8c, 7, 0x20]);
            a.poke(0x2006, 0x20).i(&[0x8c, 6, 0x20]).poke(0x2001, 0x0e);
            a.i(&[0xc8]);
            let used = a.cycle - begin + 3;
            a.wait(drift(lines) - used);
            a.abs(0x4c, "line");
            cart.place(a);
            cart.vectors(0xf000, 0xc000, 0xf000);
            Scenario::new(format!("pattern-ram-{lines}"), &cart, 14)
        })
        .into()
}

#[test]
fn status_reads_sample_each_flag_at_its_own_dot() {
    let mut seen = BTreeMap::new();
    let mut clears = BTreeSet::new();
    for (s, pictures) in run("status-sweep", status_sweep()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        let first = last.ram[0x300] & 0x80 != 0;
        let nmi = last.ram[usize::from(NMI_COUNT)];
        let armed = s.name.ends_with("nmi1");
        if s.name.contains("status-clear") {
            clears.insert((armed, first));
        } else if s.name.contains("-lda-") {
            seen.entry((armed, first, nmi.min(1)))
                .or_insert_with(Vec::new)
                .push(s.name);
        }
    }
    assert_eq!(
        clears.len(),
        4,
        "both sides of the clear, with and without NMI"
    );
    // Armed reads must show all three outcomes: too early, suppressed or too late.
    for key in [(true, false, 1), (true, false, 0), (true, true, 0)] {
        assert!(
            seen.contains_key(&key),
            "no cartridge gave {key:?}: {seen:#?}"
        );
    }
}

#[test]
fn sprite_flags_need_both_sides_of_the_last_dot() {
    let mut first = BTreeSet::new();
    for (_, pictures) in run("sprite-flags-clear", sprite_flags_clear()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        first.insert(last.ram[0x300] & 0xe0);
    }
    // $E0 before the clear, $80 when the clear lands on the third dot, then zero.
    assert!(first.is_superset(&[0xe0, 0x80, 0].into()), "{first:x?}");
}

#[test]
fn control_writes_create_and_cancel_edges() {
    let (mut counts, mut falls) = (BTreeSet::new(), BTreeSet::new());
    for (s, pictures) in run("control-toggles", control_toggles()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        let count = last.ram[usize::from(NMI_COUNT)];
        counts.insert(count);
        if s.name.starts_with("ctrl-on-+227") {
            falls.insert(count);
        }
    }
    assert!(counts.len() >= 4, "{counts:?}");
    assert_eq!(falls.len(), 2, "both sides of the last dot of vblank");
}

#[test]
fn raster_writes_reach_every_dot() {
    for (s, pictures) in run("raster-sweeps", raster_sweeps()) {
        let p = pictures.last().unwrap().as_ref().unwrap();
        let colors: BTreeSet<u8> = p.colors.iter().copied().collect();
        // The palette trick shows two entries. Every rendering case shows many.
        assert!(
            colors.len() >= if s.name.contains("blank") { 1 } else { 4 },
            "{}",
            s.name
        );
    }
}

#[test]
fn the_short_frame_depends_on_a_late_mask() {
    let ends: BTreeSet<u64> = run("odd-frames", odd_frames())
        .into_iter()
        .map(|(_, p)| {
            let f = p.last().unwrap().as_ref().unwrap();
            let dots = 3 * f.cycles - u64::from(f.scanline - 240) * 341 - u64::from(f.dot);
            dots % 89_342
        })
        .collect();
    assert!(ends.len() >= 2, "{ends:?}");
}

#[test]
fn warm_up_ignores_writes_until_the_pre_render_line() {
    run("warm-up", warm_up());
}

#[test]
fn open_bus_bits_fade_on_their_own_clock() {
    let mut values = BTreeSet::new();
    for (s, pictures) in run("decay", decay()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        if s.name.starts_with("decay-poll") {
            assert_ne!(last.ram[0x30], 0xff, "{} never faded", s.name);
        } else {
            values.insert(last.ram[0x311]);
        }
    }
    assert!(values.is_superset(&[0xff, 0].into()), "{values:x?}");
}

#[test]
fn pattern_ram_changes_apply_between_dots() {
    run("pattern-ram", pattern_ram());
}
