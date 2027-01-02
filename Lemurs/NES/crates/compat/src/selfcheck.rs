//! Play one image on both Lemurs engines in step and name the first field
//! that differs. The sweep compares digests and calls this for the detail.
use crate::{
    console::{self, Power},
    player::panicked,
    schedule,
};
use lemurs_nes_accelerator::Frame;
use serde::{Deserialize, Serialize};
use std::panic::{AssertUnwindSafe, catch_unwind};

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Difference {
    /// Step since power on. Step 0 is the first picture.
    pub step: u32,
    pub detail: String,
}

/// Compare every field of every step. Both engines may refuse the image or
/// stop with the same message. That still counts as agreement.
pub fn check(image: &[u8], steps: u32, lead: u32) -> Option<Difference> {
    let load = |event_driven| {
        catch_unwind(|| console::load(image, event_driven, Power::default()))
            .unwrap_or_else(|cause| Err(panicked(&*cause)))
    };
    let (mut native, mut event_driven) = match (load(false), load(true)) {
        (Ok(native), Ok(event_driven)) => (native, event_driven),
        (Err(a), Err(b)) if a == b => return None,
        (a, b) => return Some(results(0, a.err(), b.err())),
    };
    let mut jammed = false;
    for step in 0..steps {
        let pads = [step.checked_sub(lead).map_or(0, schedule::pad), 0];
        let run = AssertUnwindSafe(|| {
            let (a, b) = if jammed {
                (native.run_jammed(), event_driven.run_jammed())
            } else {
                (native.run_frame(pads), event_driven.run_frame(pads))
            };
            let stopped = a.is_err();
            let detail = match (a, b) {
                (Ok(a), Ok(b)) => fields(&a, &b),
                (Err(a), Err(b)) if a == b => None,
                (a, b) => Some(results(step, a.err(), b.err()).detail),
            };
            (stopped, detail)
        });
        let (stopped, detail) =
            catch_unwind(run).unwrap_or_else(|cause| (true, Some(panicked(&*cause))));
        let cartridge = || {
            let ram = [native.cartridge_ram(), event_driven.cartridge_ram()];
            first("cartridge RAM byte", ram[0], ram[1])
        };
        if let Some(detail) = detail.or_else(cartridge) {
            return Some(Difference { step, detail });
        }
        // After a jam the other chips go on. Any other error is the end.
        if stopped && jammed {
            break;
        }
        jammed |= stopped;
    }
    None
}

fn results(step: u32, native: Option<String>, event_driven: Option<String>) -> Difference {
    let say = |error: Option<String>| error.unwrap_or_else(|| "runs".into());
    Difference {
        step,
        detail: format!(
            "native: {}, event-driven: {}",
            say(native),
            say(event_driven)
        ),
    }
}

/// The first difference between two boundaries, clocks first.
fn fields(a: &Frame, b: &Frame) -> Option<String> {
    first("CPU cycle count", &[a.cycles], &[b.cycles])
        .or_else(|| first("scanline", &[a.scanline], &[b.scanline]))
        .or_else(|| first("dot", &[a.dot], &[b.dot]))
        .or_else(|| first("PC", &[a.pc], &[b.pc]))
        .or_else(|| first("register (A, X, Y, SP, P)", &a.registers, &b.registers))
        .or_else(|| first("work RAM byte", a.ram, b.ram))
        .or_else(|| first("color of pixel", a.colors, b.colors))
        .or_else(|| first("emphasis of pixel", a.emphasis, b.emphasis))
        .or_else(|| first("sound sample", a.audio, b.audio))
}

fn first<T: PartialEq + std::fmt::Display>(name: &str, a: &[T], b: &[T]) -> Option<String> {
    if a.len() != b.len() {
        let (x, y) = (a.len(), b.len());
        return Some(format!("{name} count: native {x}, event-driven {y}"));
    }
    let at = a.iter().zip(b).position(|(x, y)| x != y)?;
    Some(format!(
        "{name} {at}: native {}, event-driven {}",
        a[at], b[at]
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cart;

    #[test]
    fn both_engines_agree_on_the_marker_cartridge_and_on_a_refusal() {
        assert_eq!(check(&cart::markers(), 200, 3), None);
        let mut image = cart::markers();
        image[16 + 0x100] = 0x12;
        assert_eq!(check(&image, 200, 3), None);
        assert_eq!(check(&image[..100], 200, 3), None);
    }

    #[test]
    fn a_difference_names_the_field_and_both_values() {
        let text = first("work RAM byte", &[1, 2, 3], &[1, 2, 4]).unwrap();
        assert_eq!(text, "work RAM byte 2: native 3, event-driven 4");
        assert!(
            first("sound sample", &[1], &[1, 2])
                .unwrap()
                .contains("count")
        );
        let jam = results(4, Some("jam".into()), None);
        assert_eq!(
            (jam.step, &*jam.detail),
            (4, "native: jam, event-driven: runs")
        );
    }
}
