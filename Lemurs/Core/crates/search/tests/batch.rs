use lemurs_search::batch::{Engine, Stats};
use std::hash::{Hash, Hasher};
use std::num::NonZeroUsize;

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
struct Runner {
    tile: u8,
    collected: bool,
}

// Force a collision between every pair of runners in the same layer.
impl Hash for Runner {
    fn hash<H: Hasher>(&self, hasher: &mut H) {
        hasher.write_u8(0);
    }
}

fn step(runner: &mut Runner, &tile: &u8) -> Result<(), ()> {
    runner.tile = tile;
    runner.collected |= tile == 9;
    Ok(())
}

fn cold(path: &[u8]) -> Runner {
    Runner {
        tile: path.last().copied().unwrap_or_default(),
        collected: path.contains(&9),
    }
}

#[test]
fn converged_requests_can_split_again_without_losing_score_history() {
    let paths = [
        vec![2, 0, 5, 6],
        vec![1, 0, 5, 7],
        vec![],
        vec![1],
        vec![2, 0, 5, 6], // duplicate outcome still occupies its own slot
        vec![1, 0],       // stop where the first two routes converge
        vec![2, 0, 5, 7],
        vec![9, 0, 5, 6], // same tile as the first route, carrying the prize
    ];
    let expected = paths.each_ref().map(|path| cold(path));
    for workers in [1, 2] {
        let engine = Engine::new(workers).unwrap();
        let tree = engine
            .tree(Runner::default(), &paths, step, |s| Ok(*s))
            .unwrap();
        let dag = engine
            .dag(Runner::default(), &paths, step, |s| Ok(*s))
            .unwrap();
        assert_eq!(tree.outputs, expected);
        assert_eq!(dag.outputs, expected);
        // Distinct tree edges by depth: 3 + 3 + 3 + 4. After the join: 3 + 3 + 2 + 3.
        assert_eq!(tree.stats.steps, 13);
        assert_eq!(tree.stats.forks, 3);
        assert_eq!(tree.stats.merges, 0);
        assert_eq!(
            dag.stats,
            Stats {
                steps: 11,
                forks: 3,
                merges: 1,
                peak_frontier: 3
            }
        );
    }
}

#[test]
fn all_prefixes_through_four_steps_agree_with_cold_replays() {
    let mut paths = vec![Vec::new()];
    // Extend every prefix at depths 0, 1, 2 and 3 in breadth-first order.
    for parent in 0..(1 + 3 + 9 + 27) {
        for tile in [0, 1, 9] {
            let mut path = paths[parent].clone();
            path.push(tile);
            paths.push(path);
        }
    }
    paths.reverse();
    let expected: Vec<_> = paths.iter().map(|path| cold(path)).collect();
    for workers in [1, 2] {
        let engine = Engine::new(workers).unwrap();
        let tree = engine
            .tree(Runner::default(), &paths, step, |s| Ok(*s))
            .unwrap();
        let dag = engine
            .dag(Runner::default(), &paths, step, |s| Ok(*s))
            .unwrap();
        assert_eq!(tree.outputs, expected);
        assert_eq!(dag.outputs, expected);
        assert_eq!(tree.stats.steps, 120);
        // At depths 0, 1, 2 and 3 there are 1, 3, 5 and 5 reachable states.
        assert_eq!(dag.stats.steps, 3 * (1 + 3 + 5 + 5));
    }
}

#[test]
fn less_frequent_joins_preserve_shorter_terminals_and_later_forks() {
    let left = vec![1, 0, 0, 0, 0, 0, 0, 0, 3, 4, 5, 6];
    let right = vec![2, 0, 0, 0, 0, 0, 0, 0, 3, 4, 5, 7];
    let prize = vec![9, 0, 0, 0, 0, 0, 0, 0, 3, 4, 5, 6];
    let paths = [
        left,
        right[..10].to_vec(),
        right,
        prize[..9].to_vec(),
        prize,
    ];
    let expected = paths.each_ref().map(|path| cold(path));

    // Left and right meet at step 2. Backing off to step 3 repeats one step.
    // The short requests must still stop at steps 9 and 10 before the split.
    for (period, steps) in [(1, 27), (8, 28)] {
        let engine = Engine::new(2)
            .unwrap()
            .with_join_backoff(NonZeroUsize::new(period).unwrap());
        let run = engine
            .dag(Runner::default(), &paths, step, |s| Ok(*s))
            .unwrap();
        assert_eq!(run.outputs, expected);
        assert_eq!(run.stats.merges, 1);
        assert_eq!(run.stats.steps, steps);
    }
}

#[test]
fn errors_follow_action_order_even_with_parallel_workers() {
    let paths = [vec![3], vec![1], vec![2]];
    let fail = |_: &mut u8, &action: &u8| Err(action);
    let observe = |s: &u8| Ok(*s);
    for workers in [1, 2] {
        let engine = Engine::new(workers).unwrap();
        assert_eq!(engine.tree(0, &paths, fail, observe).unwrap_err(), 1);
        assert_eq!(engine.dag(0, &paths, fail, observe).unwrap_err(), 1);
        let advance = |s: &mut u8, action: &u8| {
            *s = *action;
            Ok(())
        };
        let reject = |s: &u8| Err::<(), _>(*s);
        let one = [vec![7], vec![7, 8]];
        assert_eq!(engine.tree(0, &one, advance, reject).unwrap_err(), 7);
        assert_eq!(engine.dag(0, &one, advance, reject).unwrap_err(), 7);
    }
}

#[test]
fn no_requests_do_no_work_even_at_the_root() {
    assert!(Engine::new(0).is_err());
    let engine = Engine::new(1).unwrap();
    let observe = |_: &Runner| -> Result<(), ()> { panic!("no terminal") };
    for run in [
        engine.tree(Runner::default(), &[], step, observe).unwrap(),
        engine.dag(Runner::default(), &[], step, observe).unwrap(),
    ] {
        assert!(run.outputs.is_empty());
        assert_eq!(run.stats, Stats::default());
    }
}
