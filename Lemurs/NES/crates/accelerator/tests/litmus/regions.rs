//! The three consoles. Expected times come from the dot and cycle counts at
//! https://www.nesdev.org/wiki/Cycle_reference_chart, not from the engines.
use crate::{
    asm::Asm,
    cart::{Cart, NMI_COUNT, Run, Scenario, Seen},
    dma, interrupts,
    interrupts::{park, prologue},
    ports, resets, run, sound, sprites,
};
use lemurs_nes_accelerator::Region::{self, Dendy, Ntsc, Pal};
use std::collections::BTreeSet;

/// Ask for a console through the header, which has to be NES 2.0.
pub fn on(region: Region, mut s: Scenario) -> Scenario {
    let header = &mut s.rom[..16];
    if header[7] & 12 != 8 {
        header[7] |= 8;
        header[10] = 7;
        header[11] = if header[5] == 0 { 7 } else { 0 };
    }
    header[12] = match region {
        Ntsc => 0,
        Pal => 1,
        Dendy => 3,
    };
    s.name = format!("{region:?}-{}", s.name).to_lowercase();
    s
}

fn lines(region: Region) -> u64 {
    if region == Ntsc { 262 } else { 312 }
}

/// The line that sets the vertical blank flag.
fn blank(region: Region) -> u64 {
    if region == Dendy { 291 } else { 241 }
}

/// The CPU cycle in which the beam reaches a place in picture `k`, counted from
/// power-on with rendering off. Five PAL cycles last 16 dots.
pub fn cycle_of(region: Region, k: u64, line: u64, dot: u64) -> u64 {
    let dots = (lines(region) * k + line) * 341 + dot;
    match region {
        Pal => (5 * dots + 4) / 16,
        _ => dots / 3,
    }
}

fn last(pictures: &Run) -> &[u8] {
    &pictures.last().unwrap().as_ref().unwrap().ram
}

/// Read $2002 on each cycle around the start and the end of vertical blank.
fn flag_sweep(region: Region) -> Vec<Scenario> {
    let edges = [(blank(region), 1), (lines(region) - 1, 1)];
    let sweep = edges.into_iter().flat_map(|e| (0..8).map(move |d| (e, d)));
    sweep
        .map(|((line, dot), d)| {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            // LDA reads on its fourth cycle.
            a.until(cycle_of(region, 2, line, dot) + d - 4 - 3);
            a.i(&[0xad, 2, 0x20]).i(&[0x8d, 0, 3]);
            park(&mut a);
            cart.place(a);
            Scenario::new(format!("flag-{line}-{d}"), &cart, 4)
        })
        .map(|s| on(region, s))
        .collect()
}

#[test]
fn vertical_blank_starts_and_ends_on_the_published_lines() {
    for region in Region::ALL {
        let runs = run(
            &format!("{region:?}-flags").to_lowercase(),
            flag_sweep(region),
        );
        let seen: Vec<bool> = runs
            .iter()
            .map(|(_, p)| last(p)[0x300] & 128 != 0)
            .collect();
        // The transfer comes two dots into its cycle. It can miss a flag that
        // changes on the last dot of the same cycle, and sees it one cycle later.
        let [start, end] = [&seen[..8], &seen[8..]];
        let rise = start.iter().position(|&set| set).unwrap();
        let fall = end.iter().position(|&set| !set).unwrap();
        assert!((3..=4).contains(&rise), "{region:?} rises at {start:?}");
        assert!((3..=4).contains(&fall), "{region:?} falls at {end:?}");
        assert!(start[rise..].iter().all(|&set| set) && !end[fall..].contains(&true));
    }
}

/// Count interrupts for ten pictures while the program does nothing else.
#[test]
fn every_picture_raises_one_interrupt() {
    for region in Region::ALL {
        let mut cart = Cart::new();
        let mut a = Asm::boot(0x8000);
        prologue(&mut a, true);
        a.until(cycle_of(region, 1, 10, 0));
        a.poke(0x2000, 0x80);
        park(&mut a);
        cart.place(a);
        let s = on(region, Scenario::new("count", &cart, 12));
        let (_, pictures) = run("counts", vec![s]).remove(0);
        assert_eq!(last(&pictures)[usize::from(NMI_COUNT)], 10, "{region:?}");
        let end = |i: usize| {
            let p = pictures[i].as_ref().unwrap();
            let dots = (u64::from(p.scanline) - 240) * 341 + u64::from(p.dot);
            // Measure to the start of line 240.
            (p.cycles, dots)
        };
        let ((a, x), (b, y)) = (end(3), end(11));
        // Eight pictures last a whole number of 16-dot patterns on PAL.
        let dots = 8 * lines(region) * 341 + y;
        let expected = match region {
            Pal => (5 * dots / 16).abs_diff(5 * x / 16),
            _ => (dots - x) / 3,
        };
        assert!(
            (b - a).abs_diff(expected) <= 1,
            "{region:?}: {} cycles",
            b - a
        );
    }
}

/// Turn on the interrupt once, a moment after power-on. The video chip of a
/// front-loading console is not listening yet. Then press reset. A Dendy keeps
/// both the setting and the beam, and loses the interrupt that comes while the
/// button is down.
#[test]
fn only_a_front_loading_console_ignores_an_early_write() {
    for region in Region::ALL {
        let mut cart = Cart::new();
        let mut a = Asm::boot(0x8000);
        // Count on from the last picture after a reset, and write nothing then.
        a.i(&[0xa5, 0x10]).rel(0xd0, "park");
        prologue(&mut a, true);
        a.i(&[0xe6, 0x10]);
        a.poke(0x2000, 0x80);
        park(&mut a);
        cart.place(a);
        let mut s = on(region, Scenario::new("early", &cart, 9));
        s.script[5].reset = true;
        let (_, pictures) = run("early", vec![s]).remove(0);
        let count = |i: usize| {
            let p: &Seen = pictures[i].as_ref().unwrap();
            p.ram[usize::from(NMI_COUNT)]
        };
        let listens = region == Dendy;
        // A picture ends before its own interrupt.
        assert_eq!(count(4), if listens { 4 } else { 0 }, "{region:?}");
        assert_eq!(count(8), if listens { 7 } else { 0 }, "{region:?}");
        // The reset restarts the picture of a front-loading console.
        let [before, after] = [4, 5].map(|i| pictures[i].as_ref().unwrap().cycles);
        let picture = after - before;
        let whole = cycle_of(region, 1, 0, 0);
        let expected = if listens {
            whole
        } else {
            cycle_of(region, 0, 240, 0)
        };
        assert!(
            picture.abs_diff(expected) < 20,
            "{region:?}: {picture} cycles"
        );
    }
}

/// Write one sprite byte, read one and start a transfer in the lines around the
/// point at which a 2C07 begins to refresh sprite memory. Copy all of it later.
fn sprite_memory(region: Region) -> Vec<Scenario> {
    let mut all = vec![];
    for line in [258u64, 261, 264, 265, 266, 290, 309, 310, 311] {
        for d in [0u64, 1, 2, 53, 90] {
            for transfer in [false, true] {
                let mut cart = Cart::new();
                let mut a = Asm::boot(0x8000);
                prologue(&mut a, true);
                // LDX #0, loop: TXA, STA $0600,X, EOR #$5A, STA $2004, INX, BNE.
                a.until(cycle_of(region, 1, blank(region), 2));
                a.raw(&[
                    0xa2, 0, 0x8a, 0x9d, 0, 6, 0x49, 0x5a, 0x8d, 4, 0x20, 0xe8, 0xd0, 0xf4,
                ]);
                // 256 rounds of 18 cycles take 44 lines on PAL. The refresh begins
                // after 24 of them and drops the rest.
                a.cycle += 2 + 256 * 18 - 1;
                a.until(cycle_of(region, 2, line, 0) + d);
                if transfer {
                    a.poke(0x2003, 0).poke(0x4014, 6);
                    a.cycle += 513 + 1;
                } else {
                    a.poke(0x2003, 0x10).poke(0x2004, 0xc3);
                    a.i(&[0xad, 4, 0x20]).i(&[0x8d, 0, 3]);
                }
                a.until(cycle_of(region, 3, blank(region), 2));
                // A whole copy would run into the refresh, so read half at a time.
                for half in [0u8, 128] {
                    let k = 3 + u64::from(half / 128);
                    a.until(cycle_of(region, k, blank(region), 2));
                    a.poke(0x2003, half);
                    // LDY #half, loop: LDA $2004, STA $0500,Y, INY, STY $2003, CPY, BNE.
                    a.raw(&[
                        0xa0,
                        half,
                        0xad,
                        4,
                        0x20,
                        0x99,
                        0,
                        5,
                        0xc8,
                        0x8c,
                        3,
                        0x20,
                        0xc0,
                        half.wrapping_add(127),
                        0xd0,
                        0xf2,
                    ]);
                    a.cycle += 2 + 127 * (4 + 5 + 2 + 4 + 2 + 3) - 1;
                }
                park(&mut a);
                cart.place(a);
                let name = format!("sprites-{line}-{d}-{transfer}");
                all.push(on(region, Scenario::new(name, &cart, 7)));
            }
        }
    }
    all
}

#[test]
fn a_2c07_keeps_sprite_memory_to_itself_from_line_265() {
    for region in Region::ALL {
        let group = format!("{region:?}-sprites").to_lowercase();
        for (s, pictures) in run(&group, sprite_memory(region)) {
            let fields: Vec<&str> = s.name.split('-').collect();
            let (line, transfer) = (fields[2].parse::<u64>().unwrap(), fields[4] == "true");
            if region != Ntsc && !transfer {
                // The write comes 12 to 102 cycles after the line began.
                let blocked = region == Pal && (265..311).contains(&line);
                let kept = last(&pictures)[0x510] == 0xc3;
                assert_eq!(kept, !blocked, "{}", s.name);
            }
        }
    }
}

/// Play the fastest sample without an end and read registers all the while.
fn halted_reads(region: Region) -> Vec<Scenario> {
    (0..24u64)
        .map(|lead| {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until(cycle_of(region, 1, blank(region), 2));
            // Video memory counts up from $2000, so the buffer shows lost reads.
            a.poke(0x2006, 0x20).poke(0x2006, 0);
            a.raw(&[0xa2, 0, 0x8e, 7, 0x20, 0xe8, 0xd0, 0xfa]);
            a.cycle += 2 + 256 * 9 - 1;
            a.poke(0x2006, 0x20).poke(0x2006, 0);
            a.poke(0x4010, 0x4f).poke(0x4013, 1).poke(0x4015, 16);
            a.wait(3000 + lead);
            for slot in 0..32u8 {
                a.i(&[0xad, 7, 0x20]).i(&[0x8d, slot, 3]);
            }
            // The pads send eight buttons, then ones.
            a.poke(0x4016, 1).poke(0x4016, 0);
            for slot in 32..40u8 {
                a.i(&[0xad, 0x16, 0x40]).i(&[0x8d, slot, 3]);
            }
            a.poke(0x4015, 0);
            park(&mut a);
            cart.place(a);
            on(region, Scenario::new(format!("halted-{lead}"), &cart, 4))
        })
        .collect()
}

#[test]
fn a_halted_2a07_repeats_no_register_read() {
    for region in Region::ALL {
        let group = format!("{region:?}-halted").to_lowercase();
        let mut logs = BTreeSet::new();
        for (_, pictures) in run(&group, halted_reads(region)) {
            let log = &last(&pictures)[0x300..0x328];
            let pads: Vec<u8> = log[32..].iter().map(|b| b & 1).collect();
            logs.insert((log[1..32].to_vec(), pads));
        }
        if region == Pal {
            // The scripts hold $41 on the first pad, which are A and Left.
            let bytes: Vec<u8> = (0..31).collect();
            let clean = (bytes, vec![1, 0, 0, 0, 0, 0, 1, 0]);
            assert_eq!(logs, BTreeSet::from([clean]));
        } else {
            assert!(logs.len() > 1, "{region:?} always reads {logs:?}");
        }
    }
}

/// Programs that aim at NTSC times still do something everywhere. Play some on
/// the other consoles and compare the engines.
#[test]
fn other_groups_match_on_every_console() {
    for region in [Pal, Dendy] {
        let groups = [
            ("rows", sprites::row_corruption(), 9),
            ("first-line", sprites::first_line(), 5),
            ("raster", ports::raster_sweeps(), 29),
            ("toggles", ports::control_toggles(), 23),
            ("reader", dma::reader_edges(), 31),
            ("transfers", dma::sprite_dma(), 31),
            ("collisions", interrupts::collisions(), 29),
            ("pulse", sound::status_pulse(), 7),
            ("resets", sound::sequencer_resets(), 11),
            ("voices", sound::voices(), 5),
        ];
        if region == Dendy {
            // The video chip draws on to the next picture, so no old pixels stay behind.
            let some = resets::soft_resets().into_iter().map(|s| on(region, s));
            run("dendy-soft-resets", some.collect());
        }
        for (name, scenarios, step) in groups {
            let some = scenarios.into_iter().step_by(step);
            let group = format!("{region:?}-{name}").to_lowercase();
            run(&group, some.map(|s| on(region, s)).collect());
        }
    }
}
