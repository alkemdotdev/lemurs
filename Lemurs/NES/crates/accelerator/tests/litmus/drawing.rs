//! Register writes that take effect while the chip draws.
use crate::asm::Asm;
use crate::cart::{Board, Cart, Run, Scenario};
use crate::interrupts::{park, prologue};
use crate::resets::scene;
use crate::run;
use lemurs_nes_accelerator::Output;
use std::collections::BTreeSet;

/// The cycle on which a line of picture `picture` begins.
fn line(picture: u64, n: u64) -> u64 {
    (89_342 * picture + n * 341) / 3
}

/// Wait for a picture with the usual scene and start to draw at its top.
fn draw(a: &mut Asm) {
    prologue(a, true);
    a.until(29_800);
    scene(a);
    a.until(line(3, 0) + 300);
    a.poke(0x2001, 0x0a);
}

/// Point `v` somewhere and store a byte there on many lines of one picture. The next
/// write to $2000 repeats its value, which an event-driven bus may not show the chip at
/// once. It must not replace the byte that is still on its way.
fn stores() -> Vec<Scenario> {
    let mut all = vec![];
    for (place, board) in [
        (0x3f00u16, Board::Nrom256),
        (0x2140, Board::Nrom256),
        (0x0140, Board::ChrRam),
    ] {
        for delay in 0..8 {
            let mut cart = Cart::new();
            cart.board = board;
            let mut a = Asm::boot(if board == Board::ChrRam {
                0xc000
            } else {
                0x8000
            });
            draw(&mut a);
            let [low, high] = place.to_le_bytes();
            for n in 0..24 {
                a.until(line(3, 20 + 8 * n) + delay + 3 * (n % 4));
                a.poke(0x2006, high).poke(0x2006, low);
                // LDA #$15, STA $2007, STX $2000. X holds the value that $2000 has.
                a.i(&[0xa2, 0]).i(&[0xa9, 0x15]);
                a.i(&[0x8d, 7, 0x20]).i(&[0x8e, 0, 0x20]);
            }
            // Show the damage in a picture without any writes.
            a.until(line(3, 245));
            a.poke(0x2006, 0).poke(0x2006, 0);
            a.poke(0x2005, 0).poke(0x2005, 0);
            park(&mut a);
            cart.place(a);
            all.push(Scenario::new(
                format!("store-{place:04x}-{delay}"),
                &cart,
                6,
            ));
        }
    }
    all
}

/// Move the scroll address within a line, on every dot around a step of coarse X or Y.
fn moves() -> Vec<Scenario> {
    let mut all = vec![];
    for (name, at) in [("tile", 30), ("edge", 84), ("next-line", 107)] {
        for delay in 0..4 {
            let mut cart = Cart::new();
            let mut a = Asm::boot(0x8000);
            draw(&mut a);
            for n in 0..24 {
                a.until(line(3, 20 + 8 * n) + at - 12 + delay);
                a.poke(0x2006, 0x25).poke(0x2006, 0x53);
            }
            park(&mut a);
            cart.place(a);
            all.push(Scenario::new(format!("move-{name}-{delay}"), &cart, 5));
        }
    }
    all
}

/// Split the screen as Street Fighter 2010 does. The address can meet a step of the
/// renderer and lose the bit of its nametable. Then $2000 gets the value that it holds
/// already, and that brings the bit back.
fn splits() -> Vec<Scenario> {
    let split = |delay| {
        let mut cart = Cart::new();
        let mut a = Asm::boot(0x8000);
        draw(&mut a);
        a.poke(0x2000, 1);
        for n in 0..8 {
            // Show the first nametable, and then the second one.
            a.until(line(3, 12 + 24 * n));
            a.poke(0x2006, 0).poke(0x2006, 0);
            a.until(line(3, 20 + 24 * n) + 20 + delay);
            a.poke(0x2006, 4).poke(0x2006, 0).poke(0x2000, 1);
            a.poke(0x2005, 0).poke(0x2005, 0);
        }
        park(&mut a);
        cart.place(a);
        Scenario::new(format!("split-{delay}"), &cart, 5)
    };
    (0..8).map(split).collect()
}

/// Stop in the middle of a line and go on a few lines later, in every picture. Sprite
/// memory must be whole again in the next one.
fn pauses() -> Vec<Scenario> {
    let mut all = vec![];
    for cycle in (0..112).step_by(3) {
        let mut cart = Cart::new();
        let mut a = Asm::boot(0x8000);
        draw(&mut a);
        a.until(line(3, 242));
        // A page of sprites in a diagonal, sent once.
        a.raw(&[0xa2, 0, 0x8a, 0x0a, 0x9d, 0, 2, 0xe8, 0xd0, 0xf8]);
        a.cycle += 2 + 256 * (2 + 2 + 5 + 2 + 3) - 1;
        a.until(line(4, 241) + 40);
        a.poke(0x2003, 0).poke(0x4014, 2);
        a.cycle = line(4, 241) + 40 + 6 + 6 + 514;
        a.poke(0x2001, 0x1e);
        a.until(line(5, 150) + cycle);
        a.poke(0x2001, 0);
        a.until(line(5, 170) + 20);
        a.poke(0x2001, 0x1e);
        // Read sprite memory back after the next picture has begun and ended.
        a.until(line(6, 241) + 40);
        a.poke(0x2001, 0).poke(0x2003, 0);
        a.raw(&[
            0xa0, 0, 0x8c, 3, 0x20, 0xad, 4, 0x20, 0x99, 0, 5, 0xc8, 0xd0, 0xf4,
        ]);
        park(&mut a);
        cart.place(a);
        all.push(Scenario::new(format!("pause-{cycle:03}"), &cart, 9));
    }
    all
}

fn pictures(runs: &[(Scenario, Run)], name: &str, n: usize) -> BTreeSet<Vec<u8>> {
    let wanted = runs.iter().filter(|(s, _)| s.name.starts_with(name));
    let colors = wanted.map(|(s, run)| {
        assert!(matches!(s.script[n].output, Output::Full));
        run[n].as_ref().unwrap().colors.clone()
    });
    colors.collect()
}

#[test]
fn a_byte_stored_while_drawing_lands_in_the_fetch_and_not_in_the_palette() {
    let runs = run("stores", stores());
    // No color of the scene is $15.
    for (s, run) in &runs {
        let colors = &run.last().unwrap().as_ref().unwrap().colors;
        assert!(!colors.contains(&0x15), "{}", s.name);
    }
    // The dot decides which fetch takes the byte, so the lasting damage varies.
    let damage = pictures(&runs, "store-3f00", 5).len();
    assert!(damage >= 2, "every dot did the same damage");
}

#[test]
fn a_scroll_address_meets_the_step_of_the_renderer() {
    let runs = run("moves", moves());
    // A clean move gives every line below it the same left edge, whatever the dot was. A move
    // that meets a step of the renderer leaves another coarse X behind, also for later lines.
    let edges = pictures(&runs, "move-tile", 3).into_iter().map(|colors| {
        let line = |n: usize| colors[(22 + 8 * n) * 256..][..8].to_vec();
        (0..24).map(line).collect::<Vec<_>>()
    });
    assert!(edges.collect::<BTreeSet<_>>().len() >= 2, "no step was met");
}

#[test]
fn a_repeated_control_write_counts_after_an_address() {
    let runs = run("splits", splits());
    // All lines below a split show the second nametable, whatever the dot was.
    let below = pictures(&runs, "split", 3).into_iter().map(|colors| {
        let lines = (0..8).flat_map(|n| colors[(24 + 24 * n) * 256..][..256 * 16].to_vec());
        lines.collect::<Vec<_>>()
    });
    assert_eq!(below.collect::<BTreeSet<_>>().len(), 1);
}

#[test]
fn sprites_survive_a_pause_within_a_picture() {
    let runs = run("pauses", pauses());
    let memories: BTreeSet<_> = (runs.iter())
        .map(|(_, run)| run.last().unwrap().as_ref().unwrap().ram[0x500..0x600].to_vec())
        .collect();
    assert_eq!(memories.len(), 1, "a pause changed sprite memory");
}
