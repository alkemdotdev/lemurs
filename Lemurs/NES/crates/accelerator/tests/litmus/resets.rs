//! Soft resets, jams and the scene that the picture groups share.
use crate::asm::Asm;
use crate::cart::{Cart, Scenario, play, same};
use crate::interrupts::{park, prologue, vblank};
use crate::run;
use lemurs_nes_accelerator::{Machine, Options, Startup};

/// Load 32 distinct colors, two different nametables and a zero scroll position.
pub fn scene(a: &mut Asm) {
    a.i(&[0x2c, 2, 0x20]);
    a.poke(0x2006, 0x3f).poke(0x2006, 0);
    // LDX #0, TXA, EOR #$2A, STA $2007, INX, CPX #32, BNE.
    a.raw(&[
        0xa2, 0, 0x8a, 0x49, 0x2a, 0x8d, 7, 0x20, 0xe8, 0xe0, 32, 0xd0, 0xf5,
    ]);
    a.cycle += 2 + 32 * (2 + 2 + 4 + 2 + 2 + 3) - 1;
    a.poke(0x2006, 0x20).poke(0x2006, 0);
    for page in 0..8 {
        // INX counts up in the first nametable, DEX counts down in the second.
        let step = if page < 4 { 0xe8 } else { 0xca };
        a.raw(&[0xa2, 0, 0x8a, 0x8d, 7, 0x20, step, 0xd0, 0xf9]);
        a.cycle += 2 + 256 * (2 + 4 + 2 + 3) - 1;
    }
    a.poke(0x2006, 0).poke(0x2006, 0);
    a.poke(0x2005, 0).poke(0x2005, 0);
}

/// Show one tint for some pictures, press reset and write nothing from then on. A
/// Famicom keeps the tint, and the reset has drawn part of its first line.
fn untouched() -> Scenario {
    let mut cart = Cart::new();
    let mut a = Asm::boot(0x8000);
    a.i(&[0xa5, 0x10]).rel(0xf0, "first").abs(0x4c, "park");
    a.label("first");
    prologue(&mut a, true);
    a.i(&[0xe6, 0x10]);
    a.until(29_800);
    scene(&mut a);
    a.poke(0x2001, 0xea);
    park(&mut a);
    cart.place(a);
    let mut s = Scenario::new("reset-untouched", &cart, 8);
    s.script[4].reset = true;
    s
}

pub fn soft_resets() -> Vec<Scenario> {
    let mut all = vec![untouched()];
    for (name, mask) in [
        ("background", 0x0au8),
        ("grey", 0x0b),
        ("emphasis", 0xea),
        ("off", 0),
    ] {
        let mut cart = Cart::new();
        let mut a = Asm::boot(0x8000);
        prologue(&mut a, true);
        a.until(29_800);
        scene(&mut a);
        a.poke(0x2001, mask);
        park(&mut a);
        cart.place(a);
        let mut s = Scenario::new(format!("reset-{name}"), &cart, 8);
        s.script[4].reset = true;
        all.push(s);
    }
    all
}

fn jams() -> Vec<Scenario> {
    (0..3)
        .map(|slide| {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until(vblank(0) - 114 - 20 + slide);
            a.raw(&[0x02]);
            a.raw(&[0xe6, 0x20, 0xe6, 0x21]);
            park(&mut a);
            cart.place(a);
            Scenario::new(format!("jam-{slide}"), &cart, 4)
        })
        .collect()
}

#[test]
fn a_soft_reset_restarts_the_picture() {
    run("soft-resets", soft_resets());
}

/// No header selects an NTSC Famicom. Without the border of a PAL picture all of its
/// pixels share the tint, and the event-driven engine then leaves that plane alone.
#[test]
fn an_ntsc_famicom_keeps_its_tint_through_a_reset() {
    let s = untouched();
    let [scalar, event_driven] = [false, true].map(|event_driven| {
        let options = Options {
            event_driven,
            startup: Some(Startup::Famicom),
            ..Options::default()
        };
        play(Machine::load_with(&s.rom, &options).unwrap(), &s.script)
    });
    let tint = &scalar[4].as_ref().unwrap().emphasis;
    assert!(tint.iter().all(|&bits| bits == 7));
    same(&s.name, &scalar, &event_driven).unwrap();
}

/// Rendering is off after a reset, so the first row shows one color. The reset
/// itself draws 21 of those dots before the caller selects rows.
#[test]
fn a_soft_reset_draws_its_own_dots() {
    for (s, pictures) in run("soft-resets", soft_resets()) {
        let picture = pictures[4].as_ref().unwrap();
        let row = &picture.colors[..256];
        assert!(row.iter().all(|&color| color == row[255]), "{}", s.name);
    }
}

#[test]
fn a_jam_reports_an_error() {
    for (s, pictures) in run("jams", jams()) {
        let error = pictures[0].as_ref().err().expect("the first picture jams");
        assert!(error.starts_with("CPU jam: opcode $02"), "{}", s.name);
    }
}

/// Lean's `Bus.step` refuses to run a stuck CPU, and so does `Machine::advance`.
#[test]
fn a_jam_lasts_until_a_reset() {
    for (s, pictures) in run("jams", jams()) {
        assert!(pictures.iter().all(Result::is_err), "{}", s.name);
    }
}

/// Show a scene, stop on a given cycle and compare two ways to stop. A program that
/// loops in place and a CPU that jams both leave the other chips alone.
#[test]
fn a_jammed_console_keeps_drawing() {
    // In the middle of a line, at its end and during vertical blank.
    let stops = [vblank(4) - 15_000, vblank(4) - 2_283, vblank(4) + 900];
    for cycle in stops {
        let rom = |last: &[u8]| {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, false);
            a.until(vblank(1) + 20);
            scene(&mut a);
            a.poke(0x2001, 0x1e);
            a.until(cycle);
            a.raw(last);
            cart.place(a);
            cart.rom()
        };
        // JMP to itself needs its own address, so a branch stands in for it.
        let (jams, loops) = (rom(&[0x02]), rom(&[0xb8, 0x50, 0xfe]));
        for event_driven in [false, true] {
            let load = |rom: &[u8]| Machine::load_with_ports(rom, event_driven, true).unwrap();
            let (mut jammed, mut looping) = (load(&jams), load(&loops));
            let refused = jammed.run_jammed().err().unwrap();
            assert_eq!(refused, "the CPU has not jammed");
            let mut stopped = false;
            for picture in 0..12 {
                let expected = looping.run_frame([0; 2]).unwrap();
                let usual = (!stopped).then(|| jammed.run_frame([0; 2]).is_ok());
                let mut colors = jammed.last_video().unwrap().0.to_vec();
                if usual != Some(true) {
                    stopped = true;
                    colors = jammed.run_jammed().unwrap().colors.to_vec();
                }
                let name =
                    format!("stop at {cycle}, event-driven={event_driven}, picture {picture}");
                assert!(colors == expected.colors, "{name}");
            }
            assert!(stopped, "the program reaches its last byte");
            let distinct = jammed.run_jammed().unwrap().colors.to_vec();
            assert!(distinct.iter().any(|&color| color != distinct[0]));
            jammed.soft_reset();
            assert!(jammed.run_jammed().is_err() && jammed.run_frame([0; 2]).is_ok());
        }
    }
}
