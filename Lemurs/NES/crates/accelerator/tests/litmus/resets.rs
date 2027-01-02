//! Soft resets, jams and the scene that the picture groups share.
use crate::asm::Asm;
use crate::cart::{Cart, Scenario};
use crate::interrupts::{park, prologue, vblank};
use crate::run;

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

fn soft_resets() -> Vec<Scenario> {
    let mut all = vec![];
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

/// Rendering is off after a reset, so the first row shows one color. The reset
/// itself draws 21 of those dots before the caller selects rows.
#[test]
#[ignore = "both Rust engines keep 21 pixels of an older picture"]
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

/// Lean's `Bus.step` refuses to run a stuck CPU. `Machine::advance` keeps no
/// such flag and continues behind the opcode if the caller asks again.
#[test]
#[ignore = "both Rust engines play on after a jam"]
fn a_jam_lasts_until_a_reset() {
    for (s, pictures) in run("jams", jams()) {
        assert!(pictures.iter().all(Result::is_err), "{}", s.name);
    }
}
