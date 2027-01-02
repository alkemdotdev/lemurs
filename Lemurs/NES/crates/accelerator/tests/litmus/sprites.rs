//! Sprite flags found by polling, sprite memory hazards and the short-frame pixel.
use crate::asm::Asm;
use crate::cart::{Cart, Scenario, Seen};
use crate::interrupts::{park, prologue, vblank};
use crate::resets::scene;
use crate::run;
use lemurs_nes_accelerator::Output;
use std::collections::BTreeSet;

struct Poll {
    name: &'static str,
    ctrl: u8,
    mask: u8,
    y: u8,
    tile: u8,
    attr: u8,
    /// Extra sprites on the same line, spaced `stride` sprites apart, and the
    /// flag that ends the wait.
    crowd: usize,
    stride: usize,
    flag: u8,
}

/// Each picture moves sprite zero three pixels right, waits for a flag and records
/// how many polls that took. Any one-dot error changes the count somewhere.
fn moving_sprite(p: &Poll, state_only: bool) -> Scenario {
    let mut cart = Cart::new();
    for tile in cart.chr[..4096].chunks_mut(16) {
        tile.fill(0xff); // opaque background, so only the sprite decides
    }
    for (i, b) in cart.chr[4096..].iter_mut().enumerate() {
        *b = [0x18, 0x80, 0x01, 0xff][i / 16 % 4];
    }
    let mut a = Asm::boot(0x8000);
    prologue(&mut a, true);
    a.until(29_800);
    scene(&mut a);
    a.raw(&[0xa2, 0, 0xa9, 0xff, 0x9d, 0, 2, 0xe8, 0xd0, 0xfa]);
    for (i, v) in [p.y, p.tile, p.attr, 0].into_iter().enumerate() {
        a.poke(0x0200 + i as u16, v);
    }
    for n in 1..=p.crowd {
        for (i, v) in [p.y, p.tile, 0, 200].into_iter().enumerate() {
            a.poke(0x0200 + (n * 4 * p.stride + i) as u16, v);
        }
    }
    a.poke(0x2000, p.ctrl);
    a.label("picture");
    a.label("vblank").i(&[0x2c, 2, 0x20]).rel(0x10, "vblank");
    a.poke(0x2003, 0).poke(0x4014, 2);
    a.poke(0x2005, 0).poke(0x2005, 0).poke(0x2001, p.mask);
    a.label("old")
        .i(&[0xad, 2, 0x20])
        .i(&[0x29, p.flag])
        .rel(0xd0, "old");
    a.i(&[0xa2, 0]).i(&[0xa0, 0]);
    a.label("new")
        .i(&[0xe8])
        .rel(0xd0, "test")
        .i(&[0xc8])
        .i(&[0xc0, 12])
        .rel(0xf0, "late");
    a.label("test")
        .i(&[0xad, 2, 0x20])
        .i(&[0x29, p.flag])
        .rel(0xf0, "new");
    a.label("late");
    // Table index in $40. X and Y hold the poll count.
    a.i(&[0x8a])
        .i(&[0xa6, 0x40])
        .i(&[0x9d, 0, 5])
        .i(&[0x98])
        .i(&[0x9d, 0, 6]);
    a.i(&[0xe6, 0x40]);
    a.i(&[0xad, 3, 2])
        .i(&[0x18])
        .i(&[0x69, 3])
        .i(&[0x8d, 3, 2])
        .abs(0x4c, "picture");
    cart.place(a);
    let mut s = Scenario::new(
        format!("poll-{}-{}", p.name, u8::from(state_only)),
        &cart,
        130,
    );
    if state_only {
        for (i, picture) in s.script.iter_mut().enumerate() {
            picture.output = match i % 5 {
                0 => Output::Rows { first: 30, end: 60 },
                _ => Output::State,
            };
        }
    }
    s
}

fn polls() -> Vec<Scenario> {
    let hit = |name, y| Poll {
        name,
        ctrl: 8,
        mask: 0x1e,
        y,
        tile: 1,
        attr: 0,
        crowd: 0,
        stride: 1,
        flag: 0x40,
    };
    let cases = [
        hit("top", 0),
        hit("middle", 100),
        hit("bottom", 238),
        hit("last", 239),
        hit("offscreen", 240),
        Poll {
            attr: 0x40,
            ..hit("flipped", 50)
        },
        Poll {
            attr: 0xa0,
            ..hit("behind", 51)
        },
        Poll {
            mask: 0x18,
            ..hit("clipped", 52)
        },
        Poll {
            mask: 0x1a,
            ..hit("sprite-clipped", 53)
        },
        Poll {
            mask: 0x1c,
            ..hit("background-clipped", 54)
        },
        Poll {
            mask: 0x16,
            ..hit("no-background", 55)
        },
        Poll {
            mask: 0x0e,
            ..hit("no-sprites", 56)
        },
        Poll {
            ctrl: 0x28,
            tile: 3,
            ..hit("tall", 57)
        },
        Poll {
            crowd: 8,
            flag: 0x20,
            ..hit("overflow", 58)
        },
        // The ninth sprite follows a gap, so the chip compares its tile number.
        Poll {
            crowd: 8,
            stride: 2,
            flag: 0x20,
            ..hit("diagonal-miss", 61)
        },
        Poll {
            crowd: 8,
            stride: 2,
            tile: 62,
            flag: 0x20,
            ..hit("diagonal-false", 62)
        },
        Poll {
            crowd: 7,
            flag: 0x20,
            ..hit("eight", 59)
        },
        Poll {
            crowd: 9,
            ..hit("crowded-hit", 60)
        },
    ];
    cases
        .iter()
        .flat_map(|p| [moving_sprite(p, false), moving_sprite(p, true)])
        .collect()
}

/// The dot that stops rendering selects a row of sprite memory. Stop on each of
/// the rows 1 to 31, start again before line 261 and read sprite memory back.
pub fn row_corruption() -> Vec<Scenario> {
    let mut all = vec![];
    for k in [3u64, 4] {
        for cycle in 0..20u64 {
            for oam_addr in [0u8, 0x28] {
                let mut cart = Cart::new();
                let mut a = Asm::boot(0x8000);
                prologue(&mut a, true);
                a.until(29_800);
                scene(&mut a);
                a.raw(&[
                    0xa2, 0, 0x8a, 0x0a, 0x49, 0x5a, 0x69, 7, 0x8d, 4, 0x20, 0xe8, 0xd0, 0xf4,
                ]);
                a.cycle += 2 + 256 * (2 + 2 + 2 + 2 + 4 + 2 + 3) - 1;
                a.poke(0x2003, 0);
                let line = |n: u64| (89_342 * k + n * 341) / 3;
                a.until(line(0) + 300);
                a.poke(0x2001, 0x18);
                a.until(line(150) + cycle - 4);
                a.poke(0x2001, 0);
                a.until(line(258));
                a.poke(0x2003, oam_addr);
                a.poke(0x2001, 0x18);
                a.until(line(262 + 241) + 40);
                a.poke(0x2001, 0).poke(0x2003, 0);
                // Copy sprite memory to $0500. Reads during blanking do not advance it.
                a.raw(&[
                    0xa0, 0, 0x8c, 3, 0x20, 0xad, 4, 0x20, 0x99, 0, 5, 0xc8, 0xd0, 0xf4,
                ]);
                park(&mut a);
                cart.place(a);
                let name = format!("rows-k{k}-{cycle:02}-oam{oam_addr:02x}");
                all.push(Scenario::new(name, &cart, k as usize + 4));
            }
        }
    }
    all
}

/// Line zero shows a sprite chosen by stale secondary memory, which holds the
/// last Y and $FF. After a picture without the short-frame skip its first dot
/// also ignores the X counters, so a sprite at x 255 shows there.
pub fn first_line() -> Vec<Scenario> {
    let mut all = vec![];
    for y in [0u8, 1, 4, 5, 250, 253, 254] {
        for stop in [0u64, 120, 239] {
            let mut cart = Cart::new();
            // That sprite is opaque and behind a clear background.
            cart.chr[0xff0..0x1000].fill(0xff);
            cart.chr[..16].fill(0);
            let mut a = Asm::boot(0x8000);
            prologue(&mut a, true);
            a.until(29_800);
            scene(&mut a);
            a.poke(0x2003, 0);
            for n in 0..64u8 {
                for v in [y, n, n & 3, n.wrapping_mul(5)] {
                    a.poke(0x2004, v);
                }
            }
            a.until(vblank(4) + 2000);
            a.poke(0x2003, 0).poke(0x2001, 0x1e);
            if stop != 0 {
                let line = |n: u64| (89_342 * 5 + n * 341) / 3;
                a.until(line(stop));
                a.poke(0x2001, 0);
                a.until(line(245));
                a.poke(0x2001, 0x1e);
            }
            park(&mut a);
            cart.place(a);
            all.push(Scenario::new(format!("line0-y{y}-{stop}"), &cart, 10));
        }
    }
    all
}

#[test]
fn polled_sprite_flags_arrive_on_the_exact_dot() {
    for (s, pictures) in run("sprite-polls", polls()) {
        let last = pictures.last().unwrap().as_ref().unwrap();
        let counts: BTreeSet<(u8, u8)> = (0..usize::from(last.ram[0x40]))
            .map(|i| (last.ram[0x500 + i], last.ram[0x600 + i]))
            .collect();
        let quiet = ["offscreen", "last", "no-", "eight", "miss"]
            .iter()
            .any(|k| s.name.contains(k));
        assert_eq!(
            counts.iter().any(|c| c.1 < 11),
            !quiet,
            "{}: {counts:?}",
            s.name
        );
    }
}

#[test]
fn stopping_mid_line_corrupts_the_selected_row() {
    let mut images = BTreeSet::new();
    for (_, pictures) in run("row-corruption", row_corruption()) {
        images.insert(pictures.last().unwrap().as_ref().unwrap().ram[0x500..0x600].to_vec());
    }
    assert!(
        images.len() >= 60,
        "only {} distinct sprite memories",
        images.len()
    );
}

#[test]
fn line_zero_uses_stale_sprites() {
    for (s, pictures) in run("first-line", first_line()) {
        // Only the stale sprite uses the last color of the scene.
        let stale = |p: &Result<Seen, String>| p.as_ref().unwrap().colors[0] == 31 ^ 0x2a;
        let in_range = !s.name.contains("-y25");
        assert_eq!(pictures.iter().any(stale), in_range, "{}", s.name);
    }
}
