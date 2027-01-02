//! Play one image everywhere and collect the evidence about it.
use crate::{
    align::start_shift,
    calibration::Calibration,
    compare::{Moment, moments},
    console,
    index::Entry,
    outcome::{OtherStartup, Outcome, Pair, Run, SelfCheck},
    player::Engine,
    recording::Recording,
    schedule::MOMENTS,
    sweep::Workers,
    worker::Failure,
};
use anyhow::Result;
use lemurs_nes_accelerator::Startup;
use std::{collections::BTreeMap, path::Path, time::Instant};

type Played = Result<Recording, Failure>;

/// One reference's run, with the script moved to fit Lemurs.
struct Reference {
    name: String,
    recording: Played,
    shift: i32,
    colors: Calibration,
}

/// The startup that an engine reports. None if it refused the image.
fn startup_of(played: &Played) -> Option<Startup> {
    let recording = played.as_ref().ok()?;
    recording.meta.startup.as_deref()?.parse().ok()
}

/// An image that Lemurs refuses ends early, without a reference.
pub fn examine(workers: &Workers, entry: &Entry) -> Result<Outcome> {
    let start = Instant::now();
    let image = &entry.path;
    let native = workers.record(&Engine::Native, image, 0, None);
    let event_driven = workers.record(&Engine::EventDriven, image, 0, None);
    let self_check = match (&native, &event_driven) {
        (Ok(a), Ok(b)) if a.meta.states == b.meta.states && a.meta.stop == b.meta.stop => {
            SelfCheck::Same
        }
        (Ok(_), Ok(_)) => workers.difference(image),
        _ => SelfCheck::Unchecked,
    };
    let startup = startup_of(&native);
    let other = startup.map(console::other);
    let second = other.map(|other| workers.record(&Engine::EventDriven, image, 0, Some(other)));

    // Line the references up with a run that shows something, if there is one.
    let healthy = |played: &Played| played.as_ref().is_ok_and(Recording::healthy);
    let lead_by_other = !healthy(&native) && second.as_ref().is_some_and(healthy);
    let anchor = if lead_by_other {
        second.as_ref()
    } else {
        Some(&native)
    };
    let refused = native.is_ok() && startup.is_none();
    let references = match anchor {
        Some(Ok(anchor)) if !refused => play_references(workers, image, anchor)?,
        _ => Vec::new(),
    };
    let (run, other_run) = (Run::of(&native), second.as_ref().map(Run::of));
    let (native, second) = if lead_by_other {
        (follow(workers, image, native, startup, &references), second)
    } else {
        let follow = |second| follow(workers, image, second, other, &references);
        (native, second.map(follow))
    };

    let other = other.zip(second).zip(other_run);
    Ok(Outcome {
        sha256: entry.sha256.clone(),
        file: entry.name(),
        header: entry.header.clone(),
        startup: startup.map(|startup| console::name(startup).into()),
        native: run,
        event_driven: Run::of(&event_driven),
        other: other.map(|((startup, played), run)| OtherStartup {
            startup: console::name(startup).into(),
            run,
            against: against(&played, &references),
        }),
        self_check,
        against: against(&native, &references),
        among: among(&references),
        start_shift: (references.iter())
            .map(|reference| (reference.name.clone(), reference.shift))
            .collect(),
        references: (references.iter())
            .map(|reference| (reference.name.clone(), Run::of(&reference.recording)))
            .collect(),
        milliseconds: start.elapsed().as_millis() as u64,
    })
}

fn play_references(workers: &Workers, image: &Path, anchor: &Recording) -> Result<Vec<Reference>> {
    let play = |engine: &Engine| {
        let (recording, shift) = workers.record_aligned(engine, image, anchor);
        Ok(Reference {
            name: engine.label(),
            recording,
            shift,
            colors: workers.calibration(engine)?,
        })
    };
    workers.references().iter().map(play).collect()
}

/// Move the script of the other Lemurs run to fit the references too. The
/// event-driven engine gives the same pictures in a tenth of the time.
fn follow(
    workers: &Workers,
    image: &Path,
    played: Played,
    startup: Option<Startup>,
    references: &[Reference],
) -> Played {
    let mut others = references.iter().flat_map(|other| &other.recording);
    let shift = (played.as_ref().ok().zip(others.next()))
        .map_or(0, |(recording, other)| start_shift(recording, other));
    if shift == 0 {
        return played;
    }
    workers.record(&Engine::EventDriven, image, shift, startup)
}

fn against(played: &Played, references: &[Reference]) -> BTreeMap<String, Vec<Moment>> {
    let Ok(ours) = played else {
        return BTreeMap::new();
    };
    let raw = Calibration::default();
    let compare = |reference: &Reference| {
        let theirs = reference.recording.as_ref().ok()?;
        let found = moments((ours, &raw), (theirs, &reference.colors), &MOMENTS);
        Some((reference.name.clone(), found))
    };
    references.iter().filter_map(compare).collect()
}

/// Every two references that gave a recording.
fn among(references: &[Reference]) -> Vec<Pair> {
    let mut pairs = Vec::new();
    for (i, a) in references.iter().enumerate() {
        for b in &references[i + 1..] {
            if let (Ok(first), Ok(second)) = (&a.recording, &b.recording) {
                pairs.push(Pair {
                    names: [a.name.clone(), b.name.clone()],
                    moments: moments((first, &a.colors), (second, &b.colors), &MOMENTS),
                });
            }
        }
    }
    pairs
}
