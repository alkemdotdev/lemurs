use lemurs_search::{Campaign, Error, Goal, Legality, Model, Plan, Replay, Strategy};
use sha2::{Digest, Sha256};
use std::cell::Cell;

const HILL: Strategy = Strategy::HillClimb;
const BEAM: Strategy = Strategy::Beam { width: 3 };

fn plan(strategy: Strategy) -> Plan<u8> {
    Plan {
        strategy,
        goal: Goal::Maximize,
        actions: vec![0, 1, 2],
        seed: vec![0, 0, 0, 1],
    }
}

#[derive(Clone, Copy, Default)]
struct Course<'a> {
    revision: Option<&'a Cell<u8>>,
    fail: Option<&'a Cell<bool>>,
    shift: Option<&'a Cell<i64>>,
}

impl Model for Course<'_> {
    type Input = u8;
    type State = Vec<u8>;
    type Error = &'static str;

    fn identity(&self) -> &str {
        if self.revision.is_none_or(|value| value.get() == 0) {
            "course-v1"
        } else {
            "course-v2"
        }
    }

    fn start(&self) -> Result<Vec<u8>, Self::Error> {
        Ok(vec![])
    }

    fn step(&self, state: &mut Vec<u8>, a: &u8) -> Result<Legality, Self::Error> {
        if state.len() == 1 && self.fail.is_some_and(Cell::get) {
            return Err("step failed");
        }
        if *a == 2 && state.last() == Some(&2) {
            return Ok(Legality::Illegal);
        }
        state.push(*a);
        Ok(Legality::Legal)
    }

    // Prefix ranks greatly exceed every valid score.
    fn rank(&self, state: &Vec<u8>) -> i64 {
        state.iter().fold(100, |v, &a| 3 * v + i64::from(a)) + self.shift.map_or(0, Cell::get)
    }

    fn score(&self, state: &Vec<u8>) -> Option<i64> {
        assert_eq!(state.len(), 4);
        (state[3] != 0).then(|| self.rank(state) - 8100)
    }
}

#[test]
fn every_split_agrees_with_uninterrupted_cold_search() {
    for strategy in [HILL, BEAM] {
        for goal in [Goal::Maximize, Goal::Minimize] {
            let seed = if goal == Goal::Maximize {
                vec![0, 0, 0, 1]
            } else {
                vec![2, 1, 2, 1]
            };
            let plan = Plan {
                goal,
                seed,
                ..plan(strategy)
            };
            let mut cold = Campaign::new(Course::default(), plan.clone()).unwrap();
            cold.advance(500, Replay::Cold).unwrap();
            assert!(cold.exhausted());
            let expected = cold.checkpoint().unwrap();
            let mut shared = Campaign::new(Course::default(), plan.clone()).unwrap();
            let mut reference = Campaign::new(Course::default(), plan.clone()).unwrap();
            for split in 0..=cold.counts().proposals {
                assert_eq!(shared.counts().proposals, split);
                let bytes = shared.checkpoint().unwrap();
                assert_eq!(bytes, reference.checkpoint().unwrap());
                let mut resumed =
                    Campaign::resume(Course::default(), plan.clone(), &bytes).unwrap();
                resumed.advance(0, Replay::Shared).unwrap();
                assert_eq!(bytes, resumed.checkpoint().unwrap());
                resumed.advance(500, Replay::Shared).unwrap();
                assert_eq!(
                    expected,
                    resumed.checkpoint().unwrap(),
                    "{strategy:?} {goal:?} split {split}"
                );
                shared.advance(1, Replay::Shared).unwrap();
                reference.advance(1, Replay::Cold).unwrap();
            }
            assert_eq!(expected, shared.checkpoint().unwrap());
        }
    }
}

#[test]
fn wide_beam_matches_independent_exhaustion_and_accounts_for_rejections() {
    let mut search = Campaign::new(Course::default(), plan(Strategy::Beam { width: 81 })).unwrap();
    search.advance(3, Replay::Shared).unwrap();
    assert_eq!(search.verify().unwrap().unwrap().score, 1);
    search.advance(200, Replay::Shared).unwrap();
    let legal = (0..81)
        .map(|n| [n / 27, n / 9 % 3, n / 3 % 3, n % 3])
        .filter(|v| !v.windows(2).any(|p| p == [2, 2]) && v[3] != 0);
    let best = search.verify().unwrap().unwrap();
    assert_eq!(best.inputs, legal.max().unwrap());
    assert_eq!(best.score, 70);
    assert!(search.counts().illegal > 0 && search.counts().missed > 0);
}

#[test]
fn tied_actions_preserve_the_seed_and_the_first_prefix() {
    // Only the final digit matters. A width-one beam retains the first history.
    struct Tied;
    impl Model for Tied {
        type Input = u8;
        type State = u8;
        type Error = ();
        fn identity(&self) -> &str {
            "ties"
        }
        fn start(&self) -> Result<u8, ()> {
            Ok(0)
        }
        fn step(&self, state: &mut u8, input: &u8) -> Result<Legality, ()> {
            *state = *input;
            Ok(Legality::Legal)
        }
        fn rank(&self, _: &u8) -> i64 {
            0
        }
        fn score(&self, state: &u8) -> Option<i64> {
            Some(if *state == 1 { i64::MAX } else { i64::MIN })
        }
    }
    for (seed, goal, winner) in [
        ([2, 1], Goal::Maximize, [2, 1]),
        ([2, 0], Goal::Maximize, [0, 1]),
        ([2, 1], Goal::Minimize, [0, 0]),
    ] {
        let plan = Plan {
            seed: seed.to_vec(),
            goal,
            ..plan(Strategy::Beam { width: 1 })
        };
        let mut search = Campaign::new(Tied, plan).unwrap();
        search.advance(10, Replay::Shared).unwrap();
        assert_eq!(search.verify().unwrap().unwrap().inputs, winner);
    }
}

#[test]
fn a_miss_can_improve_but_a_partial_route_cannot_win() {
    for strategy in [HILL, BEAM] {
        let plan = Plan {
            seed: vec![0; 4],
            ..plan(strategy)
        };
        let mut search = Campaign::new(Course::default(), plan).unwrap();
        search.advance(3, Replay::Shared).unwrap();
        assert_eq!(search.verify().unwrap(), None);
        search.advance(200, Replay::Shared).unwrap();
        assert!(search.verify().unwrap().is_some());
    }
}

#[test]
fn malformed_plans_and_illegal_seeds_are_errors() {
    for p in [
        plan(Strategy::Beam { width: 0 }),
        Plan {
            actions: vec![0, 1, 1],
            ..plan(HILL)
        },
        Plan {
            seed: vec![],
            ..plan(HILL)
        },
        Plan {
            seed: vec![0, 1, 2, 3],
            ..plan(HILL)
        },
    ] {
        assert!(matches!(
            Campaign::new(Course::default(), p),
            Err(Error::Plan(_))
        ));
    }
    let p = Plan {
        seed: vec![0, 2, 2, 1],
        ..plan(HILL)
    };
    assert!(matches!(
        Campaign::new(Course::default(), p),
        Err(Error::Illegal { index: 2 })
    ));
}

#[test]
fn machine_error_leaves_the_same_proposal_pending() {
    let fail = Cell::new(false);
    let model = Course {
        fail: Some(&fail),
        ..Course::default()
    };
    let mut search = Campaign::new(model, plan(HILL)).unwrap();
    let saved = search.checkpoint().unwrap();
    fail.set(true);
    assert!(matches!(
        search.advance(1, Replay::Shared),
        Err(Error::Step { index: 1, .. })
    ));
    assert_eq!(search.checkpoint().unwrap(), saved);
    fail.set(false);
    search.advance(1, Replay::Shared).unwrap();
    assert_eq!(search.counts().proposals, 1);
}

#[test]
fn changed_model_score_fails_cold_verification_and_restore() {
    let shift = Cell::new(0);
    let model = Course {
        shift: Some(&shift),
        ..Course::default()
    };
    let mut search = Campaign::new(model, plan(BEAM)).unwrap();
    search.advance(7, Replay::Shared).unwrap();
    shift.set(5);
    assert!(matches!(
        search.verify(),
        Err(Error::Replay {
            expected: 1,
            actual: Some(6)
        })
    ));
    assert!(matches!(
        Campaign::resume(model, plan(BEAM), &search.checkpoint().unwrap()),
        Err(Error::Replay { .. })
    ));
}

#[test]
fn resume_checks_plan_rules_checksum_version_cursor_and_retained_prefixes() {
    let model = Course::default();
    let mut search = Campaign::new(model, plan(BEAM)).unwrap();
    search.advance(7, Replay::Shared).unwrap();
    let bytes = search.checkpoint().unwrap();
    let revision = Cell::new(1);
    let other = Course {
        revision: Some(&revision),
        ..model
    };
    assert!(Campaign::resume(other, plan(BEAM), &bytes).is_err());
    for changed in [
        plan(HILL),
        plan(Strategy::Beam { width: 1 }),
        Plan {
            goal: Goal::Minimize,
            ..plan(BEAM)
        },
        Plan {
            seed: vec![1; 4],
            ..plan(BEAM)
        },
        Plan {
            actions: vec![1, 0, 2],
            ..plan(BEAM)
        },
    ] {
        assert!(Campaign::resume(model, changed, &bytes).is_err());
    }
    assert!(Campaign::resume(model, plan(BEAM), &bytes[..10]).is_err());
    assert!(Campaign::resume(model, plan(BEAM), &bytes[..bytes.len() - 1]).is_err());
    for field in [
        "/version",
        "/progress/cursor/Beam/choice",
        "/progress/cursor/Beam/children/0/score",
        "/progress/counts/missed",
    ] {
        let mut json: serde_json::Value = serde_json::from_slice(&bytes[32..]).unwrap();
        *json.pointer_mut(field).unwrap() = if field == "/version" { 1 } else { 999 }.into();
        let payload = serde_json::to_vec(&json).unwrap();
        let mut edited = Sha256::digest(&payload).to_vec();
        edited.extend(payload);
        assert!(
            Campaign::resume(model, plan(BEAM), &edited).is_err(),
            "{field}"
        );
    }
}

struct Nested;
impl Model for Nested {
    type Input = Option<Option<u8>>;
    type State = i64;
    type Error = ();

    fn identity(&self) -> &str {
        "nested-v1"
    }
    fn start(&self) -> Result<i64, ()> {
        Ok(0)
    }
    fn step(&self, score: &mut i64, input: &Self::Input) -> Result<Legality, ()> {
        *score = i64::from(input.is_none());
        Ok(Legality::Legal)
    }
    fn rank(&self, score: &i64) -> i64 {
        *score
    }
}

#[test]
fn nested_options_require_an_exact_round_trip() {
    for strategy in [HILL, BEAM] {
        let mut plan = Plan {
            seed: vec![Some(Some(1))],
            actions: vec![Some(None), Some(Some(1))],
            goal: Goal::Maximize,
            strategy,
        };
        let mut search = Campaign::new(Nested, plan.clone()).unwrap();
        search.advance(1, Replay::Shared).unwrap();
        assert_eq!(search.verify().unwrap().unwrap().score, 0);
        assert!(matches!(
            search.checkpoint(),
            Err(Error::Checkpoint("JSON changed a saved input"))
        ));

        // None is lossless. The same first proposal now earns a point.
        plan.actions[0] = None;
        let mut fresh = Campaign::new(Nested, plan.clone()).unwrap();
        fresh.advance(1, Replay::Shared).unwrap();
        let bytes = fresh.checkpoint().unwrap();
        let resumed = Campaign::resume(Nested, plan, &bytes).unwrap();
        assert_eq!(resumed.verify().unwrap().unwrap().score, 1);
        assert_eq!(resumed.checkpoint().unwrap(), bytes);
    }
}

#[test]
fn changing_identity_cannot_relabel_active_work() {
    let revision = Cell::new(0);
    let model = Course {
        revision: Some(&revision),
        ..Course::default()
    };
    let mut search = Campaign::new(model, plan(BEAM)).unwrap();
    search.advance(1, Replay::Shared).unwrap();
    revision.set(1);
    assert!(matches!(search.checkpoint(), Err(Error::ModelChanged)));
    assert!(matches!(search.verify(), Err(Error::ModelChanged)));
    assert!(matches!(
        search.advance(1, Replay::Shared),
        Err(Error::ModelChanged)
    ));
    assert_eq!(search.counts().proposals, 1);
}
