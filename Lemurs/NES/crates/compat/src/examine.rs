//! Play one image everywhere and collect the evidence about it.
use crate::{
    align::start_shift,
    calibration::Calibration,
    compare::{Moment, moments},
    console::{self, PhaseName, Power},
    evidence::{Case, Evidence, Witness, steady},
    index::Entry,
    outcome::{Attempt, Outcome, Pair, Run, SelfCheck},
    player::Engine,
    recording::Recording,
    schedule::MOMENTS,
    sweep::Workers,
    verdict::Verdict,
    worker::Failure,
};
use anyhow::Result;
use lemurs_nes_accelerator::Startup;
use std::{collections::BTreeMap, path::Path, time::Instant};

type Played = Result<Recording, Failure>;

/// One reference's run, with the script moved to fit Lemurs.
struct Reference {
    engine: Engine,
    name: String,
    recording: Played,
    shift: i32,
    colors: Calibration,
}

/// A run of Lemurs with other choices at power on.
struct Try {
    power: Power,
    run: Run,
    /// With the script moved to fit the references.
    recording: Played,
}

/// The startup that an engine reports. None if it refused the image.
fn startup_of(played: &Played) -> Option<Startup> {
    let recording = played.as_ref().ok()?;
    recording.meta.startup.as_deref()?.parse().ok()
}

/// An image that Lemurs refuses ends early, without a reference. One that
/// matches a reference ends before the other phases.
pub fn examine(workers: &Workers, entry: &Entry) -> Result<Outcome> {
    let start = Instant::now();
    let image = &entry.path;
    let usual = Power::default();
    let native = workers.record(&Engine::Native, image, 0, usual);
    let event_driven = workers.record(&Engine::EventDriven, image, 0, usual);
    let self_check = match (&native, &event_driven) {
        (Ok(a), Ok(b)) if a.meta.states == b.meta.states && a.meta.stop == b.meta.stop => {
            SelfCheck::Same
        }
        (Ok(_), Ok(_)) => workers.difference(image),
        _ => SelfCheck::Unchecked,
    };
    let startup = startup_of(&native);
    let other = startup.map(|startup| Power::startup(console::other(startup)));
    let second = other.map(|power| workers.record(&Engine::EventDriven, image, 0, power));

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
    let run = Run::of(&native);
    let native = if lead_by_other {
        follow(workers, image, native, usual, &references)
    } else {
        native
    };
    let other = other.zip(second).map(|(power, recording)| {
        let run = Run::of(&recording);
        let recording = if lead_by_other {
            recording
        } else {
            follow(workers, image, recording, power, &references)
        };
        Try {
            power,
            run,
            recording,
        }
    });

    let attempt = |attempt: &Try| Attempt {
        startup: attempt.power.startup.map(|s| console::name(s).into()),
        phase: attempt.power.phase.map(|phase| phase.to_string()),
        pads: attempt.power.pads,
        run: attempt.run.clone(),
        against: against(&attempt.recording, &references),
    };
    let mut outcome = Outcome {
        build: workers.build(),
        sha256: entry.sha256.clone(),
        file: entry.name(),
        header: entry.header.clone(),
        startup: startup.map(|startup| console::name(startup).into()),
        native: run,
        event_driven: Run::of(&event_driven),
        other: other.as_ref().map(attempt),
        phases: Vec::new(),
        pads: None,
        evidence: None,
        self_check,
        against: against(&native, &references),
        among: among(&references),
        start_shift: (references.iter())
            .map(|reference| (reference.name.clone(), reference.shift))
            .collect(),
        references: (references.iter())
            .map(|reference| (reference.name.clone(), Run::of(&reference.recording)))
            .collect(),
        milliseconds: 0,
    };
    if let Ok(native) = &native
        && !outcome.usual_matches()
        && !matches!(
            outcome.verdict(),
            Verdict::Loads | Verdict::ReferenceMissing
        )
    {
        let phases = other_phases(workers, image, &references);
        outcome.phases = phases.iter().map(attempt).collect();
        let bytes = std::fs::read(image)?;
        let pads = console::special_devices(&bytes)
            .map(|_| play_other(workers, image, Power::pads(), &references));
        outcome.pads = pads.as_ref().map(attempt);
        if !outcome.any_matches() {
            let tries: Vec<_> = other.into_iter().chain(phases).chain(pads).collect();
            let evidence = weigh(workers, image, native, &references, &tries)?;
            outcome.evidence = evidence;
        }
    }
    outcome.milliseconds = start.elapsed().as_millis() as u64;
    Ok(outcome)
}

fn play_references(workers: &Workers, image: &Path, anchor: &Recording) -> Result<Vec<Reference>> {
    let play = |engine: &Engine| {
        let (recording, shift) = workers.record_aligned(engine, image, anchor);
        Ok(Reference {
            engine: engine.clone(),
            name: engine.label(),
            recording,
            shift,
            colors: workers.calibration(engine)?,
        })
    };
    workers.references().iter().map(play).collect()
}

/// The event-driven engine gives the same pictures in a tenth of the time.
fn other_phases(workers: &Workers, image: &Path, references: &[Reference]) -> Vec<Try> {
    (PhaseName::others())
        .map(|phase| play_other(workers, image, Power::phase(phase), references))
        .collect()
}

fn play_other(workers: &Workers, image: &Path, power: Power, references: &[Reference]) -> Try {
    let recording = workers.record(&Engine::EventDriven, image, 0, power);
    Try {
        power,
        run: Run::of(&recording),
        recording: follow(workers, image, recording, power, references),
    }
}

/// Move the script of another Lemurs run to fit the references too.
fn follow(
    workers: &Workers,
    image: &Path,
    played: Played,
    power: Power,
    references: &[Reference],
) -> Played {
    let mut others = references.iter().flat_map(|other| &other.recording);
    let shift = (played.as_ref().ok().zip(others.next()))
        .map_or(0, |(recording, other)| start_shift(recording, other));
    if shift == 0 {
        return played;
    }
    workers.record(&Engine::EventDriven, image, shift, power)
}

/// Play each reference with other work RAM and with a later script, then
/// weigh what they say. None if no reference runs at the same video rate.
fn weigh(
    workers: &Workers,
    image: &Path,
    native: &Recording,
    references: &[Reference],
    tries: &[Try],
) -> Result<Option<Evidence>> {
    let same_rate = |recording: &Recording| recording.meta.ntsc == native.meta.ntsc;
    let usable = references.iter().filter_map(|reference| {
        let recording = reference.recording.as_ref().ok()?;
        (recording.meta.stop.is_none() && same_rate(recording)).then_some((reference, recording))
    });
    let witness = |(reference, recording): (&'_ Reference, &'_ Recording)| {
        let colors = &reference.colors;
        let settings = [
            (Power::ram(0xff), -reference.shift),
            (Power::default(), 1 - reference.shift),
        ];
        let compare = |(power, shift)| {
            let again = workers
                .record(&reference.engine, image, shift, power)
                .ok()?;
            Some(moments((recording, colors), (&again, colors), &MOMENTS))
        };
        // A setting that fails proves nothing steady.
        let found: Option<Vec<_>> = settings.into_iter().map(compare).collect();
        found.map_or_else(|| vec![false; MOMENTS.len()], |found| steady(&found))
    };
    let usable: Vec<_> = usable.collect();
    let witnesses: Vec<_> = (usable.iter())
        .map(|&(reference, recording)| Witness {
            name: &reference.name,
            recording,
            colors: &reference.colors,
            steady: witness((reference, recording)),
        })
        .collect();
    if witnesses.is_empty() {
        return Ok(None);
    }
    let raw = Calibration::default();
    let runs = std::iter::once(native).chain(tries.iter().flat_map(|attempt| &attempt.recording));
    let tries: Vec<Vec<Vec<Moment>>> = runs
        .map(|ours| {
            (witnesses.iter())
                .map(|w| moments((ours, &raw), (w.recording, w.colors), &MOMENTS))
                .collect()
        })
        .collect();
    let mut pairs = Vec::new();
    for (i, a) in witnesses.iter().enumerate() {
        for (j, b) in witnesses.iter().enumerate().skip(i + 1) {
            let found = moments((a.recording, a.colors), (b.recording, b.colors), &MOMENTS);
            pairs.push((i, j, found));
        }
    }
    let case = Case {
        native,
        witnesses: &witnesses,
        tries: &tries,
        pairs: &pairs,
    };
    Ok(Some(case.weigh()))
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
