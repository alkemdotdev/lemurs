use lemurs_replay::{Decision, Outcome, ReplayError, replay, replay_with_input_check};
use std::{convert::Infallible, error::Error, io};

// A toy machine scores exactly 3 points. Overshooting the target is a miss.
fn start() -> Result<u8, Infallible> {
    Ok(0)
}

fn apply(points: &mut u8, input: u8) -> Result<(), Infallible> {
    *points += input;
    Ok(())
}

fn judge(points: &u8, _: u64) -> Result<Decision<u8>, Infallible> {
    Ok(if *points == 3 {
        Decision::Finish(*points)
    } else {
        Decision::Continue
    })
}

#[test]
fn stops_on_the_first_finish_and_leaves_the_tail_unread() {
    let mut inputs = [1, 2, 0, 255].into_iter();
    let mut observations = Vec::new();
    let outcome = replay(start, &mut inputs, apply, |points, frame| {
        observations.push((frame, *points));
        judge(points, frame)
    });
    assert_eq!(
        outcome,
        Ok(Outcome::Finished {
            frames: 2,
            score: 3
        })
    );
    assert_eq!(observations, [(1, 1), (2, 3)]);
    assert_eq!(inputs.as_slice(), [0, 255]);
}

#[test]
fn checks_every_recording_up_to_six_frames_over_three_inputs() {
    // Compute the expected result from prefix sums independently of the callbacks.
    for length in 0..=6 {
        for code in 0..3_usize.pow(length) {
            let inputs: Vec<_> = (0..length)
                .map(|i| ((code / 3_usize.pow(i)) % 3) as u8)
                .collect();
            let first = (1..=inputs.len()).find(|&i| inputs[..i].iter().sum::<u8>() == 3);
            let expected = match first {
                Some(i) => Outcome::Finished {
                    frames: i as u64,
                    score: 3,
                },
                None => Outcome::Exhausted {
                    frames: u64::from(length),
                },
            };
            assert_eq!(
                replay(start, inputs.iter().copied(), apply, judge),
                Ok(expected),
                "{inputs:?}"
            );
        }
    }
}

#[test]
fn invalid_input_cannot_be_normalized_into_a_finish() {
    let recording = [1, 255, 0];
    let clamped = replay(
        start,
        recording,
        |points, raw: u8| apply(points, raw.min(2)),
        judge,
    );
    assert_eq!(
        clamped,
        Ok(Outcome::Finished {
            frames: 2,
            score: 3
        })
    );

    let mut inputs = recording.into_iter();
    let mut checks = Vec::new();
    let mut steps = Vec::new();
    let mut observations = Vec::new();
    let error = replay_with_input_check(
        start,
        &mut inputs,
        |points, &raw, frame| {
            checks.push((frame, *points, raw));
            if raw > 2 {
                Err("expected 0..=2, got 255")
            } else {
                Ok(())
            }
        },
        |points, raw| {
            steps.push(raw);
            apply(points, raw.min(2))
        },
        |points, frame| {
            observations.push((frame, *points));
            judge(points, frame)
        },
    )
    .unwrap_err();
    assert_eq!(
        error,
        ReplayError::InvalidInput {
            frame: 2,
            error: "expected 0..=2, got 255"
        }
    );
    assert_eq!(
        error.to_string(),
        "frame 2: invalid input: expected 0..=2, got 255"
    );
    assert_eq!(checks, [(1, 0, 1), (2, 1, 255)]);
    assert_eq!(steps, [1]);
    assert_eq!(observations, [(1, 1)]);
    assert_eq!(inputs.as_slice(), [0]);
}

#[test]
fn initialization_fails_before_reading_input() {
    let mut inputs = [1].into_iter();
    let error = replay(
        || Err(io::Error::other("bad image")),
        &mut inputs,
        apply,
        judge,
    )
    .unwrap_err();
    assert!(matches!(error, ReplayError::Init(_)));
    assert_eq!(error.source().unwrap().to_string(), "bad image");
    assert_eq!(inputs.as_slice(), [1]);
}

#[test]
fn failed_step_cannot_score_a_partially_updated_frame() {
    let mut inputs = [1, 2, 0].into_iter();
    let mut observations = Vec::new();
    let error = replay(
        start,
        &mut inputs,
        |points, input| {
            *points += input;
            if *points == 3 {
                Err("frame incomplete")
            } else {
                Ok(())
            }
        },
        |points, frame| {
            observations.push((frame, *points));
            judge(points, frame)
        },
    )
    .unwrap_err();
    assert_eq!(
        error,
        ReplayError::Step {
            frame: 2,
            error: "frame incomplete"
        }
    );
    assert_eq!(observations, [(1, 1)]);
    assert_eq!(inputs.as_slice(), [0]);
}

#[test]
fn ambiguous_finish_stops_even_if_the_next_frame_might_resolve_it() {
    let mut inputs = [1, 2, 0].into_iter();
    let error = replay(start, &mut inputs, apply, |points, _| {
        if *points == 3 {
            Err("ambiguous finish")
        } else {
            Ok(Decision::<()>::Continue)
        }
    })
    .unwrap_err();
    assert_eq!(
        error,
        ReplayError::Validate {
            frame: 2,
            error: "ambiguous finish"
        }
    );
    assert_eq!(inputs.as_slice(), [0]);
}
