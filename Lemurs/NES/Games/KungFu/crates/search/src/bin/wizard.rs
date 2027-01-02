//! Replay the delayed fourth-floor approach and check which actor blocks the stairs.
#![forbid(unsafe_code)]

use lemurs_nes_accelerator::{Machine, Output};
use lemurs_nes_kungfu_search::{STARTUP_PICTURES, decode, load};
use sha2::{Digest, Sha256};
use std::{env, path::Path};

const MOVIE: &str = "8224aad34323c336f3ccc9e2d4d5ca8f412293707c43c1ce75d9d2d2d7afc5c8";
const SEED: &str = "24e620e48508a4fecc593b56c6c349ab9aaea666c6c4882f875c48bbfb3b3ac8";
const EDIT: &str = "c615bd7d8edbbac33bd82e836dcd74e315cfd24159d31af8fe0d52e43458187c";

fn check_digest(name: &str, bytes: &[u8], expected: &str) -> Result<(), String> {
    let found = hex::encode(Sha256::digest(bytes));
    if found != expected {
        return Err(format!(
            "{name}: expected P1 SHA-256 {expected}, got {found}"
        ));
    }
    Ok(())
}

fn schedule(seed: &[u8]) -> Result<Vec<u8>, String> {
    let mut pads = seed.get(..9788).ok_or("missing frame 9,788")?.to_vec();
    pads.resize(10023, 0x40); // Left
    pads.resize(11463, 0); // wait
    pads.resize(12193, 0x80); // Right
    // Validate the complete edited stream with the Game A input rules.
    decode("pads", &pads).map(|(_, validated)| validated)
}

fn world(ram: &[u8; 2048], slot: usize) -> u16 {
    u16::from_le_bytes([ram[0xce + slot], ram[0xdf + slot]])
}

#[derive(Debug, PartialEq, Eq)]
struct Scene {
    thomas: u16,
    wizard: u16,
    double: Option<u16>,
    trick: u8,
    health: u8,
}

fn sample(r: &[u8; 2048]) -> Result<Scene, String> {
    let double = if r[0x39b] == 0 {
        None
    } else {
        let slot = usize::from(r[0x39c]);
        if slot >= 5 || r[0x87 + slot] != 8 || r[0x80 + slot] == 0 {
            return Err(format!("expected an active type 8 double in slot {slot}"));
        }
        Some(world(r, slot))
    };
    Ok(Scene {
        thomas: world(r, 6),
        wizard: world(r, 5),
        double,
        trick: r[0x7d],
        health: r[0x4a6],
    })
}

// Check the arithmetic in StairGate.Pair.responds in raw rightward world X.
// The observed tracking offset is 40 px. The Lean model permits any positive offset.
fn pair_step(a: &Scene, b: &Scene) -> Option<usize> {
    let (p, w, d) = (a.thomas, a.wizard, a.double?);
    let (q, u, v) = (b.thomas, b.wizard, b.double?);
    let blocks = |x| p < x && x - p <= 13;
    if p.abs_diff(q) > 2 || (q > p && (blocks(w) || blocks(d))) {
        return None;
    }
    if (u, v) == (d, w) {
        return Some(2);
    }
    if w >= d {
        let step = u == w
            || (u == w + 1 && w < 1680)
            || (u + 1 == w && w > p + 64)
            || u == (q + 28).min(1680);
        return (step && v <= 1680).then_some(0);
    }
    (u <= 1680 && (v == d || v == (q + 40).clamp(1024, 1680))).then_some(1)
}

fn main() -> Result<(), String> {
    let args = env::args_os().skip(1).collect::<Vec<_>>();
    let [rom, movie] = args.as_slice() else {
        return Err("usage: wizard ROM MOVIE".into());
    };
    let (image, seed) = load(Path::new(rom), Path::new(movie))?;
    // The coverage trace adds 1,165 neutral rows to the decoded movie.
    check_digest(
        "source",
        &seed,
        if seed.len() == 13091 { MOVIE } else { SEED },
    )?;
    let pads = schedule(&seed)?;
    check_digest("edited", &pads, EDIT)?;

    let mut machine = Machine::load_with_ports(&image, true, true)?;
    for _ in 0..STARTUP_PICTURES {
        machine.advance([0, 0], Output::State)?;
    }
    let mut previous = None;
    let mut counts = [0; 3];
    for (i, p) in pads.into_iter().enumerate() {
        let row = i + 1;
        let r = machine
            .advance([p, 0], Output::State)
            .map_err(|e| format!("frame {row}: {e}"))?
            .ram;
        if row < 9732 {
            continue;
        }
        // Both the edited and unchanged inputs start this encounter with four lives.
        let active = [r[0x5f], r[0x51], r[0x5c], r[0x8c], r[0x4a5]];
        if active != [3, 2, 4, 6, 48] || r[0x4a6] >= 128 {
            return Err(format!(
                "frame {row}: expected floor index, mode, lives, boss type and HP [3, 2, 4, 6, 48] with Thomas alive, saw {active:?} and health byte {}",
                r[0x4a6]
            ));
        }
        let timer = match row {
            9732 => Some([2, 0, 2]),
            9733 => Some([1, 156, 1]),
            9734 => Some([1, 156, 0]),
            9735 => Some([1, 155, 10]),
            11439 => Some([1, 1, 0]),
            11440 => Some([1, 0, 10]),
            _ => None,
        };
        if let Some(expected) = timer {
            let observed = [r[0x7e], r[0x3c], r[0x20]];
            if observed != expected {
                return Err(format!(
                    "frame {row}: expected activation, wait and phase {expected:?}, saw {observed:?}"
                ));
            }
        }
        let scene = sample(r).map_err(|e| format!("frame {row}: {e}"))?;
        if scene.double.is_some() != (11521..=12163).contains(&row) {
            return Err(format!(
                "frame {row}: expected a double exactly on frames 11521–12163, saw {scene:?}"
            ));
        }
        if let Some(d) = scene.double {
            if r[0x39f] != 40
                || d.max(scene.wizard) > 1680
                || d.max(scene.wizard) <= scene.thomas
                || scene.thomas > 1668
            {
                return Err(format!(
                    "frame {row}: expected 40 px offset and a leading actor before the stairs, saw offset {} and {scene:?}",
                    r[0x39f]
                ));
            }
            if let Some(a) = &previous {
                let category = pair_step(a, &scene).ok_or_else(|| {
                    format!("frame {row}: expected a swap, permitted move or hold, saw {a:?} then {scene:?}")
                })?;
                counts[category] += 1;
            }
        }
        if matches!(row, 11920 | 12133) {
            let slot = usize::from(r[0x39c]);
            let screen = [
                r[0x38],
                r[0x39d],
                r[0xa4],
                r[0x93],
                r[0x9f + slot],
                r[0x8e + slot],
            ];
            let expected = if row == 11920 {
                [0, 0, 0, 228, 1, 208]
            } else {
                [0, 1, 1, 131, 1, 208]
            };
            if screen != expected {
                return Err(format!(
                    "frame {row}: expected delay, range, Wizard and double screen bytes {expected:?}, saw {screen:?}"
                ));
            }
        }
        if let Some(expected) = reference(row) {
            if scene != expected {
                return Err(format!("frame {row}: expected {expected:?}, saw {scene:?}"));
            }
            println!("frame {row}: {scene:?}");
        }
        previous = scene.double.is_some().then_some(scene);
    }
    if counts != [69, 571, 2] {
        return Err(format!(
            "expected 69 Wizard-led, 571 double-led and 2 swap steps, saw {counts:?}"
        ));
    }
    println!("69 Wizard-led steps, 571 double-led steps, 2 swaps.");
    println!("Verified first approach, double and return on the {EDIT} input.");
    Ok(())
}

// One-based movie frames, post-frame RAM. A picture can lag a swap.
fn reference(row: usize) -> Option<Scene> {
    let (thomas, wizard, double, trick, health) = match row {
        11521 => (1239, 1279, Some(1199), 7, 19),
        11562 => (1239, 1199, Some(1279), 0, 19),
        11566 => (1243, 1199, Some(1283), 0, 19),
        11800 => (1507, 1354, Some(1547), 0, 19),
        11920 => (1642, 1444, Some(1680), 0, 19),
        12000 => (1667, 1504, Some(1680), 0, 19),
        12120 => (1667, 1594, Some(1680), 0, 19),
        12133 => (1667, 1603, Some(1680), 0, 19),
        12134 | 12138 => (1667, 1680, Some(1603), 8, 19),
        12164 | 12168 => (1667, 1680, None, 0, 19),
        12193 => (1667, 1680, None, 0, 1),
        _ => return None,
    };
    Some(Scene {
        thomas,
        wizard,
        double,
        trick,
        health,
    })
}

#[test]
fn only_the_suffix_changes() {
    let mut seed = vec![0; 9788];
    seed[1] = 8;
    let pads = schedule(&seed).unwrap();
    assert_eq!(&pads[..9788], &seed);
    assert_eq!(&pads[9788..10023], &[64; 235]);
    assert_eq!(&pads[10023..11463], &[0; 1440]);
    assert_eq!(&pads[11463..], &[128; 730]);
    seed[2] = 192;
    assert!(schedule(&seed).is_err());
    assert!(check_digest("wrong seed", &pads, SEED).is_err());
}

#[test]
fn hidden_double_counts_until_its_slot_is_freed() {
    let mut r = [0; 2048];
    r[0x39b] = 1;
    r[0x39c] = 3;
    assert!(sample(&r).is_err());
    r[0x87 + 3] = 8;
    r[0x80 + 3] = 9;
    r[0xdf + 3] = 6;
    r[0xce + 3] = 144;
    assert_eq!(sample(&r).unwrap().double, Some(1680));
    r[0x39b] = 0;
    assert_eq!(sample(&r).unwrap().double, None);
}

#[test]
fn rightmost_figure_blocks_even_when_wizard_is_behind() {
    let before = reference(12000).unwrap();
    let after = reference(12120).unwrap();
    assert_eq!(pair_step(&before, &after), Some(1));
    let walked = Scene {
        thomas: 1668,
        ..after
    };
    assert_eq!(pair_step(&before, &walked), None);
    let a = reference(12133).unwrap();
    let b = reference(12134).unwrap();
    assert_eq!(pair_step(&a, &b), Some(2));
}
