use lemurs_replay::{
    Decision, Outcome,
    grade::{ComparisonError, Grade, GradeError, Objective, Region, Rules, agree, read},
};
use sha2::{Digest, Sha256};
use std::convert::Infallible;

// Two ports. Either player can end the game by submitting a nonzero byte.
// A single bit can change the score above the exact range of an f64.
fn rules() -> Rules {
    Rules {
        game: "toy/points",
        game_sha256: Sha256::digest(b"points").into(),
        category: "both ports",
        version: 1,
        profile: "test machine 1, cold boot",
        clock: "post-frame from boot",
        unit: "points",
        objective: Objective::Maximize,
    }
}

fn run(rules: Rules, inputs: &[[u8; 2]]) -> Grade<2> {
    rules
        .grade(
            b"points",
            inputs,
            |_| Ok::<_, Infallible>(0_u64),
            |_, _| Ok::<_, Infallible>(()),
            |score, [a, b]| {
                *score = u64::from(a) + u64::from(b);
                Ok::<_, Infallible>(())
            },
            |&score, _| {
                Ok::<_, Infallible>(if score == 0 {
                    Decision::Continue
                } else {
                    Decision::Finish((1 << 53) + score - 1)
                })
            },
        )
        .unwrap()
}

#[test]
fn compare_exact_scores_only_for_compatible_completed_runs() {
    let rules = rules();
    let baseline = run(rules, &[[1, 0]]);
    let candidate = run(rules, &[[0, 0], [1, 1]]);
    assert_eq!(candidate.require_tie_or_better(&baseline), Ok(1));
    assert_eq!(
        baseline.require_tie_or_better(&candidate),
        Err(ComparisonError::Regression {
            unit: "points",
            baseline: (1 << 53) + 1,
            candidate: 1 << 53,
        })
    );
    let incomplete = run(rules, &[]);
    assert_eq!(incomplete.outcome(), &Outcome::Exhausted { frames: 0 });
    assert_eq!(
        candidate.require_tie_or_better(&incomplete),
        Err(ComparisonError::Incomplete {
            run: "baseline",
            frames: 0
        })
    );
    for changed in [
        Rules {
            version: 2,
            ..rules
        },
        Rules {
            profile: "warm",
            ..rules
        },
        Rules {
            category: "one port",
            ..rules
        },
        Rules {
            unit: "coins",
            ..rules
        },
        Rules {
            clock: "post-frame from first press",
            ..rules
        },
        Rules {
            objective: Objective::Minimize,
            ..rules
        },
    ] {
        assert_eq!(
            run(changed, &[[1, 1]]).require_tie_or_better(&baseline),
            Err(ComparisonError::Incompatible)
        );
    }
}

#[test]
fn fail_before_boot_if_the_recording_image_or_rules_are_wrong() {
    let check = |rules: Rules, image: &[u8], rows: &[[u8; 1]]| {
        rules.grade(
            image,
            rows,
            |_| -> Result<(), Infallible> { panic!("unexpected boot") },
            |&[pad], _| if pad > 1 { Err(pad) } else { Ok(()) },
            |_, _| Ok::<_, Infallible>(()),
            |_, _| Ok::<_, Infallible>(Decision::Finish(0)),
        )
    };
    assert!(matches!(
        check(rules(), b"pointS", &[]),
        Err(GradeError::Image { .. })
    ));
    assert!(matches!(
        check(rules(), b"points", &[[1], [2]]),
        Err(GradeError::Input { frame: 2, error: 2 })
    ));
    assert!(matches!(
        check(
            Rules {
                version: 0,
                ..rules()
            },
            b"points",
            &[]
        ),
        Err(GradeError::Parameter(_))
    ));
    assert!(matches!(
        check(
            Rules {
                clock: "",
                ..rules()
            },
            b"points",
            &[]
        ),
        Err(GradeError::Parameter("clock"))
    ));
}

#[test]
fn never_treat_missing_or_conflicting_evidence_as_a_miss() {
    let bytes = [0, 1, 2, 3, 4, 5];
    assert_eq!(u16::from_le_bytes(read(&bytes, 4).unwrap()), 0x0504);
    assert!(read::<2>(&bytes, 5).is_err());
    assert!(read::<1>(&bytes, usize::MAX).is_err());
    assert!(read::<0>(&bytes, 0).is_err());
    assert!(agree("render", false, true).is_err());
    assert!(agree("render", true, false).is_err());

    let patch = Region {
        x: 1,
        y: 0,
        width: 2,
        height: 2,
    };
    assert!(patch.pixels(&bytes, 3).unwrap().copied().eq([1, 2, 4, 5]));
    assert!(patch.pixels(&bytes, 0).is_err());
    assert!(patch.pixels(&bytes[..5], 3).is_err());
    for invalid in [
        Region { x: 2, ..patch },
        Region { y: 1, ..patch },
        Region { width: 0, ..patch },
        Region { height: 0, ..patch },
        Region {
            x: usize::MAX,
            ..patch
        },
        Region {
            y: usize::MAX,
            ..patch
        },
    ] {
        assert!(invalid.pixels(&bytes, 3).is_err());
    }
    let mut rgba = [[0, 0, 0, 0]; 6];
    rgba[5][0] = 1;
    assert!(!patch.pixels(&rgba, 3).unwrap().all(|&px| px == [0; 4]));
}
