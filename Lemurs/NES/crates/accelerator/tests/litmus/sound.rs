//! $4015 and $4017 on every cycle, and sample instants for each channel.
use crate::asm::Asm;
use crate::cart::{Cart, Scenario};
use crate::interrupts::{park, prologue, vblank};
use crate::run;
use std::collections::BTreeSet;

/// Read $4015 around the four-step frame interrupt, once or on two adjacent cycles.
pub fn status_pulse() -> Vec<Scenario> {
    let mut all = vec![];
    for mask in [false, true] {
        for offset in -4i64..=6 {
            for (form, code, last) in [
                ("lda", &[0xadu8, 0x15, 0x40][..], 3u64),
                // SLO $4000,X reads $4015 twice, then writes it twice.
                ("double", &[0x1f, 0, 0x40], 3),
                // LDA $3FF6,X reads $3F15 first, which the chip does not take for $4015.
                ("cross", &[0xbd, 0xf6, 0x3f], 4),
            ] {
                let mut cart = Cart::new();
                let mut a = Asm::boot(0x8000);
                prologue(&mut a, mask);
                // Write $4017 early, so both variants use the same later phase.
                a.until(501);
                a.poke(0x4017, if mask { 0x40 } else { 0 });
                let w = a.cycle - 1;
                // The write on cycle w restarts the sequence 3 or 4 cycles later.
                let pulse = w + if w % 2 == 1 { 4 } else { 3 } + 29_827;
                let x = if form == "cross" { 0x1f } else { 0x15 };
                a.until((pulse as i64 + offset) as u64 - last - 4);
                a.i(&[0xa2, x]).i(&[0xa9, 0]);
                a.raw(code);
                a.i(&[0x8d, 0, 3]);
                for slot in 1..4 {
                    a.i(&[0xad, 0x15, 0x40]).i(&[0x8d, slot, 3]);
                }
                park(&mut a);
                cart.place(a);
                let name = format!("pulse-{form}-mask{}-{offset:+}", u8::from(mask));
                all.push(Scenario::new(name, &cart, 3));
            }
        }
    }
    all
}

/// Restart the sequencer on both CPU phases and watch a length counter expire.
pub fn sequencer_resets() -> Vec<Scenario> {
    let mut all = vec![];
    for mode in [0u8, 0x40, 0x80, 0xc0] {
        for phase in 0..2u64 {
            for offset in -4i64..=5 {
                // Length 2 expires on the second half-frame clock. The five-step
                // write supplies the first one after 3 or 4 cycles.
                let mut cart = Cart::new();
                let mut a = Asm::boot(0x8000);
                prologue(&mut a, true);
                a.until(600 + phase);
                a.poke(0x4015, 0x0f);
                for reg in [0x4003, 0x4007, 0x400b, 0x400f] {
                    a.poke(reg, 0x18);
                }
                a.until(3000 + phase);
                a.poke(0x4017, mode);
                let start = a.cycle - 1 + if (a.cycle - 1) % 2 == 1 { 4 } else { 3 };
                a.i(&[0xad, 0x15, 0x40]).i(&[0x8d, 0, 3]);
                let half = start + 14_912;
                a.until((half as i64 + offset) as u64 - 3);
                a.i(&[0xad, 0x15, 0x40]).i(&[0x8d, 1, 3]);
                // Reload on the clock itself, where the old count decides.
                a.until((start as i64 + 29_828 + offset) as u64 - 5);
                a.poke(0x4003, 0x18);
                a.i(&[0xad, 0x15, 0x40]).i(&[0x8d, 2, 3]);
                // Restart once more while the old sequence reaches its last steps.
                a.until((start as i64 + 2 * 29_830 - 6 + offset) as u64);
                a.poke(0x4017, mode);
                for slot in 3..6 {
                    a.i(&[0xad, 0x15, 0x40]).i(&[0x8d, slot, 3]);
                }
                a.i(&[0x58]);
                park(&mut a);
                cart.place(a);
                let name = format!("sequence-{mode:02x}-{phase}-{offset:+}");
                all.push(Scenario::new(name, &cart, 5));
            }
        }
    }
    all
}

/// Every channel plays while the program changes each register in turn.
pub fn voices() -> Vec<Scenario> {
    let mut all = vec![];
    for (name, divider) in [("fast", 1u8), ("medium", 29), ("slow", 253)] {
        for five_step in [false, true] {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.poke(0x4017, if five_step { 0xc0 } else { 0x40 });
            for (reg, v) in [
                (0x4010, 0x4f),
                (0x4012, 0),
                (0x4013, 4),
                (0x4015, 0x1f),
                (0x4000, 0x81),
                (0x4001, 0x9a),
                (0x4002, divider),
                (0x4003, 0x11),
                (0x4004, 0x5f),
                (0x4005, 0xa1),
                (0x4006, divider ^ 0x55),
                (0x4007, 0x22),
                (0x4008, 0x1f),
                (0x400a, divider),
                (0x400b, 0x08),
                (0x400c, 0x02),
                (0x400e, 0x83),
                (0x400f, 0x30),
            ] {
                a.poke(reg, v);
            }
            // Walk $4000-$4013 with changing bytes. A step takes 1,093 cycles, a
            // prime, and drifts against the sequencer and the dividers.
            a.i(&[0xa2, 0]).i(&[0xa0, 7]);
            a.label("walk");
            a.i(&[0x98]).i(&[0x9d, 0, 0x40]);
            a.i(&[0x69, 0x3b]).i(&[0xa8]).i(&[0xe8]).i(&[0xe0, 0x14]);
            a.rel(0x90, "pause");
            a.i(&[0xa2, 0]);
            a.poke(0x4015, 0x1f);
            a.label("pause");
            a.i(&[0x86, 0x41]);
            a.i(&[0xa2, 213]);
            a.label("spin").i(&[0xca]).rel(0xd0, "spin");
            a.i(&[0xa6, 0x41]);
            a.abs(0x4c, "walk");
            cart.place(a);
            let mut s = Scenario::new(format!("voices-{name}-{}", u8::from(five_step)), &cart, 90);
            s.script[40].reset = true;
            s.script[41].reset = true;
            all.push(s);
        }
    }
    // Silence after activity: the wait loop can be skipped while levels decay.
    for envelope in [0x00u8, 0x0f, 0x3f] {
        let mut cart = Cart::new();
        let mut a = Asm::boot(0x8000);
        prologue(&mut a, true);
        for (reg, v) in [
            (0x4015, 0x0f),
            (0x4000, envelope),
            (0x4002, 0x80),
            (0x4003, 0x08),
            (0x400c, envelope),
            (0x400e, 4),
            (0x400f, 0x08),
            (0x4011, 77),
            (0x4008, 0x05),
            (0x400a, 0x40),
            (0x400b, 0x08),
        ] {
            a.poke(reg, v);
        }
        a.until(vblank(1) + 99);
        a.poke(0x4015, 0);
        park(&mut a);
        cart.place(a);
        all.push(Scenario::new(format!("decay-{envelope:02x}"), &cart, 30));
    }
    all
}

#[test]
fn frame_status_survives_one_extra_read() {
    let mut answers = BTreeSet::new();
    for (_, pictures) in run("status-pulse", status_pulse()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        answers.insert(
            last.ram[0x300..0x304]
                .iter()
                .map(|b| b & 0x40 != 0)
                .collect::<Vec<_>>(),
        );
    }
    assert!(answers.len() >= 4, "{answers:?}");
}

#[test]
fn sequencer_resets_land_on_their_parity() {
    run("sequencer-resets", sequencer_resets());
}

#[test]
fn samples_keep_their_instants() {
    for (s, pictures) in run("voices", voices()) {
        assert!(pictures.iter().all(|p| p.is_ok()), "{}", s.name);
    }
}
