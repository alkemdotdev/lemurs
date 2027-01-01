//! Controller strobes on both CPU phases and reads held across other cycles.
use crate::asm::Asm;
use crate::cart::{Cart, Scenario};
use crate::dma::{aim, set_rate, start};
use crate::interrupts::{park, prologue, vblank};
use crate::run;
use std::collections::BTreeSet;

/// Each form strobes or reads $4016 in a way that depends on neighboring cycles.
fn forms() -> Vec<(&'static str, Vec<u8>)> {
    let read = |n: usize| [0xad, 0x16, 0x40, 0x99, 0, 3, 0xc8].repeat(n);
    let strobe = vec![0xa9, 1, 0x8d, 0x16, 0x40, 0xa9, 0, 0x8d, 0x16, 0x40];
    let with = |code: Vec<u8>, n| [code, read(n)].concat();
    vec![
        ("plain", with(strobe.clone(), 9)),
        // INC writes the old and the new byte on adjacent cycles.
        (
            "rmw-strobe",
            with(
                vec![
                    0xa9, 0, 0x8d, 0x16, 0x40, 0xee, 0x16, 0x40, 0xce, 0x16, 0x40,
                ],
                4,
            ),
        ),
        ("held-high", with(vec![0xa9, 1, 0x8d, 0x16, 0x40], 3)),
        // INC $4016 keeps the port selected for both of its reads.
        (
            "indexed-double",
            [
                strobe.clone(),
                vec![0xa2, 0x16, 0xfe, 0, 0x40],
                strobe.clone(),
                read(3),
            ]
            .concat(),
        ),
        (
            "two-ports",
            [
                strobe.clone(),
                [
                    0xad, 0x16, 0x40, 0x99, 0, 3, 0xc8, 0xad, 0x17, 0x40, 0x99, 0, 3, 0xc8,
                ]
                .repeat(5),
            ]
            .concat(),
        ),
        // LDA $3FF6,X reads $3F16 and then $4016.
        (
            "crossing",
            [
                strobe.clone(),
                vec![0xa2, 0x20],
                [0xbd, 0xf6, 0x3f, 0x99, 0, 3, 0xc8].repeat(4),
            ]
            .concat(),
        ),
        // A store after the read releases the port with a write cycle.
        (
            "read-then-write",
            [
                strobe.clone(),
                [0xad, 0x16, 0x40, 0x48, 0x68, 0x99, 0, 3, 0xc8].repeat(4),
            ]
            .concat(),
        ),
    ]
}

fn serial() -> Vec<Scenario> {
    let mut all = vec![];
    for (name, code) in forms() {
        for slide in 0..4u64 {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.i(&[0xa9, 0xff]).i(&[0x85, 0x42]);
            a.until(29_000 + slide);
            a.i(&[0xa0, 0]);
            a.label("again");
            a.raw(&code);
            // Eight laps spread over several pictures fill at most one page.
            a.i(&[0xe6, 0x42]);
            a.i(&[0xa5, 0x42]).i(&[0xc9, 7]);
            a.rel(0xd0, "more");
            park(&mut a);
            a.label("more").i(&[0x84, 0x43]);
            a.wait(12_001);
            a.i(&[0xa4, 0x43]);
            a.abs(0x4c, "again");
            cart.place(a);
            let mut s = Scenario::new(format!("pads-{name}-{slide}"), &cart, 6);
            for (i, p) in s.script.iter_mut().enumerate() {
                let i = i as u8;
                p.pads = [0x93 ^ i.wrapping_mul(37), 0x6c ^ i.wrapping_mul(91)];
            }
            all.push(s);
        }
    }
    all
}

/// Put a sample fetch on each cycle of a controller read, and of other reads
/// whose repeated halt cycles have side effects.
fn conflicts() -> Vec<Scenario> {
    let mut all = vec![];
    for (name, code) in [
        ("pad", vec![0xadu8, 0x16, 0x40]),
        ("pad-two", vec![0xad, 0x17, 0x40]),
        ("pad-indexed", vec![0xbd, 0xf6, 0x3f]),
        ("status", vec![0xad, 0x15, 0x40]),
        ("vblank", vec![0xad, 2, 0x20]),
        ("data", vec![0xad, 7, 0x20]),
        ("open", vec![0xad, 0, 0x40]),
        ("rmw-data", vec![0xee, 7, 0x20]),
        ("sha", vec![0x9f, 0xf8, 6]),
    ] {
        for lead in 0..=9u64 {
            // Fetch 16 ends a 17-byte sample. Fetches 21-23 read $C015-$C017.
            for (fetches, length) in [(0u64, 1u8), (15, 1), (20, 2), (21, 2), (22, 2)] {
                let fetch = (vblank(2) + 14_000) & !1;
                let mut cart = Cart::new();
                // Sample addresses whose low bits select different ports.
                for (i, b) in cart.prg[0x4000..0x4040].iter_mut().enumerate() {
                    *b = (i * 29 + 1) as u8;
                }
                let mut a = Asm::boot(0x8000);
                prologue(&mut a, true);
                set_rate(&mut a, aim(fetch), 0x80);
                a.until(vblank(1) + 100);
                a.poke(0x2006, 0x21).poke(0x2006, 0);
                a.poke(0x4016, 1).poke(0x4016, 0);
                start(&mut a, fetch, length, fetches);
                a.until(fetch - lead - 4);
                a.i(&[0xa2, 0x20]).i(&[0xa0, 0x10]);
                a.raw(&code);
                a.i(&[0x8d, 0, 3]);
                for slot in 1..6 {
                    a.i(&[0xad, 0x16, 0x40]).i(&[0x8d, slot, 3]);
                }
                a.i(&[0xad, 7, 0x20]).i(&[0x8d, 6, 3]);
                a.i(&[0xad, 0x15, 0x40]).i(&[0x8d, 7, 3]);
                a.i(&[0x58]);
                park(&mut a);
                cart.place(a);
                let name = format!("conflict-{name}-{lead}-{fetches}");
                all.push(Scenario::new(name, &cart, 5));
            }
        }
    }
    all
}

#[test]
fn strobes_and_reads_follow_the_cpu_phase() {
    // Only the adjacent writes of INC and DEC depend on the phase of the strobe.
    let mut phases = BTreeSet::new();
    for (s, pictures) in run("serial", serial()) {
        if s.name.contains("rmw-strobe") {
            phases.insert(pictures.last().unwrap().as_ref().unwrap().ram[0x300..0x400].to_vec());
        }
    }
    assert_eq!(phases.len(), 2, "one log per CPU phase");
}

#[test]
fn sample_fetches_repeat_the_halted_read() {
    let mut logs = BTreeSet::new();
    for (_, pictures) in run("conflicts", conflicts()) {
        logs.insert(pictures.last().unwrap().as_ref().unwrap().ram[0x300..0x308].to_vec());
    }
    assert!(logs.len() >= 20, "only {} distinct logs", logs.len());
}
