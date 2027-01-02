//! Play a case on two engines and describe the first difference.
use super::{Machine, case::Script, reader::Reader};
use lemurs_nes_accelerator::{Frame, Output};
use std::{
    any::Any,
    panic::{AssertUnwindSafe, catch_unwind},
};

/// The first picture that differs and what differs in it.
#[derive(Clone, Debug)]
pub struct Mismatch {
    pub picture: usize,
    pub detail: String,
}

/// Compare the scalar and event-driven engines. A stuck CPU must report the same
/// error on both. The case then resets both machines and plays on.
pub fn compare(case: &Script) -> Option<Mismatch> {
    let [mut scalar, mut event_driven] =
        [false, true].map(|event_driven| case.load(event_driven).expect("a supported board"));
    let names = ["scalar", "event-driven"];
    let mut readers = [Reader::default(), Reader::default()];
    let mut stuck = false;
    // The beam has drawn lines of the next picture, which no state holds.
    let mut begun = false;
    for (picture, step) in case.steps.iter().enumerate() {
        let run = || {
            if picture % 8 == 5 && !begun {
                // Nobody notices that another machine goes on from a saved state.
                let state = event_driven.save_state();
                event_driven = case.load(true).expect("a supported board");
                event_driven.load_state(&state).expect("a state that fits");
            }
            if step.reset || stuck {
                scalar.soft_reset();
                event_driven.soft_reset();
            }
            if picture % 4 == 3 {
                // A copy forgets its shortcuts but no state.
                event_driven = event_driven.clone();
            }
            let output = match step.output {
                Output::Full if picture % 4 != 3 => Output::Changes,
                other => other,
            };
            let expected = scalar.advance(step.pads, output);
            let actual = event_driven.advance(step.pads, output);
            let failed = expected.is_err();
            begun = expected.as_ref().is_ok_and(|frame| frame.scanline < 240);
            let detail = match (&expected, &actual) {
                (Ok(a), Ok(b)) => difference(a, b, names).or_else(|| {
                    let [one, other] = &mut readers;
                    follow(one, a).or_else(|| follow(other, b))
                }),
                (Err(a), Err(b)) if a == b => None,
                (a, b) => Some(format!(
                    "result: scalar {}, event-driven {}",
                    verdict(a),
                    verdict(b)
                )),
            };
            let detail = detail
                .or_else(|| {
                    let [a, b] = [&scalar, &event_driven].map(Machine::cartridge_ram);
                    bytes("cartridge RAM", a, b, names)
                })
                .or_else(|| {
                    let [a, b] = [&scalar, &event_driven].map(view);
                    bytes("cartridge view", &a, &b, names)
                });
            (failed, detail)
        };
        // An engine that panics is as wrong as one that answers wrongly.
        let (failed, detail) = catch_unwind(AssertUnwindSafe(run))
            .unwrap_or_else(|cause| (true, Some(format!("panic: {}", message(&*cause)))));
        if let Some(detail) = detail {
            return Some(Mismatch { picture, detail });
        }
        stuck = failed;
    }
    None
}

/// Whether a reader that copies only the reported changes gets the same picture.
fn follow(reader: &mut Reader, frame: &Frame) -> Option<String> {
    let changes = frame.changes;
    let numbers = [changes.last, changes.picture];
    reader.follow([frame.colors, frame.emphasis], numbers, changes.rows)
}

/// A few bytes of each bank through the CPU's current map. Without RAM at
/// $6000 those reads return the byte that the CPU last left on its bus.
/// Reference.lean reads the same addresses.
pub fn view(machine: &Machine) -> Vec<u8> {
    (0x6000..=0xffff)
        .step_by(0x3fd)
        .map(|address| {
            machine
                .peek_cartridge(address)
                .expect("a cartridge address")
        })
        .collect()
}

fn verdict(result: &Result<Frame, String>) -> String {
    match result {
        Ok(frame) => format!("a picture at cycle {}", frame.cycles),
        Err(error) => error.clone(),
    }
}

fn message(cause: &(dyn Any + Send)) -> &str {
    let text = cause.downcast_ref::<String>().map(String::as_str);
    text.or_else(|| cause.downcast_ref::<&str>().copied())
        .unwrap_or("unknown cause")
}

/// Compare every field of two pictures, cheapest and most telling first.
pub fn difference(a: &Frame, b: &Frame, names: [&str; 2]) -> Option<String> {
    let [left, right] = names;
    for (name, x, y) in [
        ("CPU cycles", a.cycles, b.cycles),
        ("scanline", a.scanline.into(), b.scanline.into()),
        ("dot", a.dot.into(), b.dot.into()),
    ] {
        if x != y {
            return Some(format!("{name}: {left} {x}, {right} {y}"));
        }
    }
    if a.pc != b.pc {
        return Some(format!("PC: {left} ${:04X}, {right} ${:04X}", a.pc, b.pc));
    }
    for (i, name) in ["A", "X", "Y", "SP", "P"].into_iter().enumerate() {
        let [x, y] = [a.registers[i], b.registers[i]];
        if x != y {
            return Some(format!("{name}: {left} ${x:02X}, {right} ${y:02X}"));
        }
    }
    bytes("RAM", a.ram, b.ram, names)
        .or_else(|| pixels("color", a.colors, b.colors, names))
        .or_else(|| pixels("emphasis", a.emphasis, b.emphasis, names))
        .or_else(|| {
            let at = |i| format!("PCM sample {i}");
            first(a.audio, b.audio, "PCM", at, names)
        })
}

pub fn bytes(name: &str, a: &[u8], b: &[u8], names: [&str; 2]) -> Option<String> {
    first(a, b, name, |i| format!("{name} byte ${i:04X}"), names)
}

fn pixels(name: &str, a: &[u8], b: &[u8], names: [&str; 2]) -> Option<String> {
    let at = |i| format!("{name} at x {}, kept row {}", i % 256, i / 256);
    first(a, b, name, at, names)
}

/// Both values at the first position that differs, or both lengths.
fn first<T: PartialEq + std::fmt::Display>(
    a: &[T],
    b: &[T],
    name: &str,
    at: impl Fn(usize) -> String,
    [left, right]: [&str; 2],
) -> Option<String> {
    if a == b {
        return None;
    }
    Some(match a.iter().zip(b).position(|(x, y)| x != y) {
        Some(i) => format!("{}: {left} {}, {right} {}", at(i), a[i], b[i]),
        None => format!("{name} length: {left} {}, {right} {}", a.len(), b.len()),
    })
}
