//! The body of one worker process: one image on one engine.
use crate::{
    calibration::Calibration,
    console::{self, Power},
    player::{Engine, Shown, start},
    recording::{Meta, Recording, Stop, digest, hide_unshared},
    schedule,
};
use std::collections::HashMap;

/// Which pictures to keep, besides the digest of every one.
#[derive(Clone, Debug)]
pub struct Plan {
    pub frames: u32,
    pub moments: Vec<u32>,
    /// Keep this many frames before and after each moment.
    pub window: u32,
    /// Steps before script frame 0.
    pub lead: u32,
    pub power: Power,
}

impl Plan {
    fn keeps(&self, frame: u32) -> bool {
        (self.moments.iter()).any(|&at| at.abs_diff(frame) <= self.window)
    }
}

/// Play the input script. A refused image or a fault still gives a recording.
///
/// # Safety
/// The caller must trust the library behind [Engine::Core].
pub unsafe fn play(
    engine: &Engine,
    image: &[u8],
    calibration: &Calibration,
    plan: &Plan,
) -> Recording {
    // SAFETY: forwarded from the caller.
    let mut player = match unsafe { start(engine, image, calibration, plan.power) } {
        Ok(player) => player,
        Err(error) => return Recording::rejected(engine.label(), error.to_string()),
    };
    let mut meta = Meta {
        engine: player.name(),
        ntsc: player.ntsc(),
        startup: player
            .startup()
            .map(|startup| console::name(startup).into()),
        lead: plan.lead,
        ..Meta::default()
    };
    let mut pictures = HashMap::new();
    let mut shown = Shown::default();
    for step in 0..meta.lead + plan.frames {
        let frame = step.checked_sub(meta.lead);
        let pad = frame.map_or(0, schedule::pad);
        if let Err(fault) = player.step(pad, &mut shown) {
            let goes_on = fault.jam && meta.stop.is_none();
            meta.stop = meta.stop.or(Some(Stop::Fault {
                frame: frame.unwrap_or(0),
                pc: fault.pc,
                reason: fault.reason,
            }));
            // References freeze on a picture after a jam. Show ours as well.
            if !goes_on || player.step(pad, &mut shown).is_err() {
                break;
            }
        }
        hide_unshared(&mut shown.colors, meta.ntsc);
        let key = digest(&[&shown.colors]);
        meta.colors.push(key);
        meta.emphasis.push(digest(&[&shown.emphasis]));
        meta.states.extend(shown.state);
        if let Ok(ram) = player.ram() {
            meta.ram.push(digest(&[&ram[..0x100], &ram[0x200..]]));
        }
        if frame.is_some_and(|frame| plan.keeps(frame)) {
            pictures.entry(key).or_insert_with(|| {
                meta.kept.push(key);
                shown.colors.clone()
            });
        }
    }
    Recording { meta, pictures }
}

/// The work RAM after every step of the same script, until the end or a fault.
///
/// # Safety
/// As for [play].
pub unsafe fn ram(
    engine: &Engine,
    image: &[u8],
    calibration: &Calibration,
    plan: &Plan,
) -> anyhow::Result<Vec<u8>> {
    // SAFETY: forwarded from the caller.
    let mut player = unsafe { start(engine, image, calibration, plan.power)? };
    let mut shown = Shown::default();
    let mut bytes = Vec::new();
    for step in 0..plan.lead + plan.frames {
        let pad = (step.checked_sub(plan.lead)).map_or(0, schedule::pad);
        let step = player.step(pad, &mut shown);
        if step.is_err_and(|fault| !fault.jam || player.step(pad, &mut shown).is_err()) {
            break;
        }
        bytes.extend(player.ram()?);
    }
    Ok(bytes)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cart;

    fn run(image: &[u8]) -> Recording {
        // SAFETY: this engine loads no library.
        unsafe {
            let calibration = Calibration::measure(&Engine::Native).unwrap();
            let plan = Plan {
                frames: 100,
                moments: vec![20, 80],
                window: 2,
                lead: calibration.lead,
                power: Power::default(),
            };
            play(&Engine::Native, image, &calibration, &plan)
        }
    }

    #[test]
    fn script_frame_zero_shows_the_first_color() {
        let recording = run(&cart::markers());
        assert_eq!(recording.meta.stop, None);
        assert_eq!(recording.frames(), 100);
        // Frames 18 to 22 and 78 to 82. Both ranges show color 18 once.
        assert_eq!(recording.meta.kept.len(), 9);
        assert_eq!(recording.picture(20).unwrap()[0], 20);
        assert_eq!(recording.picture(78).unwrap()[0], 78 & 63);
        assert!(recording.picture(23).is_none());
        assert_eq!(recording.meta.states.len(), recording.meta.colors.len());
        assert_eq!(recording.meta.ram.len(), recording.meta.colors.len());
    }

    #[test]
    fn a_refused_image_and_a_jam_stay_apart() {
        let mut image = cart::markers();
        // The interrupt handler jams on its first instruction.
        image[16 + 0x100] = 0x12;
        let Some(Stop::Fault { frame, pc, .. }) = run(&image).meta.stop else {
            panic!("expected a fault");
        };
        assert_eq!((frame, pc), (0, Some(0x8100)));
        assert_eq!(run(&image).frames(), 100);
        image.truncate(1000);
        let refused = run(&image);
        assert!(matches!(refused.meta.stop, Some(Stop::Rejected { .. })));
        assert!(refused.meta.colors.is_empty());
    }
}
