# Search fixed-length input sequences

**TL;DR** Pause a hill climb or beam search after any proposal and replay the best complete input from a fresh start.

Use a legal sequence as the seed. In this example each input adds its value
to a counter. Three inputs of 1 earn 3 points, starting from a score of 0.

```rust
use lemurs_search::{Campaign, Goal, Legality, Model, Plan, Replay, Strategy};
use std::convert::Infallible;

struct Counter;

impl Model for Counter {
    type Input = u8;
    type State = i64;
    type Error = Infallible;

    fn identity(&self) -> &str { "counter-v1/start-0" }
    fn start(&self) -> Result<i64, Infallible> { Ok(0) }
    fn step(&self, state: &mut i64, action: &u8) -> Result<Legality, Infallible> {
        *state += i64::from(*action);
        Ok(Legality::Legal)
    }
    fn rank(&self, state: &i64) -> i64 { *state }
}

let plan = Plan {
    seed: vec![0; 3],
    actions: vec![0, 1],
    goal: Goal::Maximize,
    strategy: Strategy::Beam { width: 2 },
};
let mut search = Campaign::new(Counter, plan.clone())?;
search.advance(3, Replay::Shared)?;
let saved = search.checkpoint()?;

let mut resumed = Campaign::resume(Counter, plan, &saved)?;
resumed.advance(7, Replay::Shared)?;
assert!(resumed.exhausted());
assert_eq!(resumed.counts().proposals, 10);
let winner = resumed.verify()?.unwrap();
assert_eq!(winner.inputs, [1, 1, 1]);
assert_eq!(winner.score, 3);
# Ok::<(), lemurs_search::Error<Infallible>>(())
```

## Choose a strategy

| Strategy | One proposal | Stops when |
| --- | --- | --- |
| `HillClimb` | Replace one input, then score the full route. | No single substitution improves the result. |
| `Beam { width }` | Append one action to a retained prefix. | The search reaches the seed length or runs out of legal prefixes. |

Hill climbing visits indices from zero and actions in the supplied order.
It skips the current action and restarts at zero on each improvement.
Beam search visits parents by rank and actions in the supplied order.
It keeps up to `width` prefixes per depth. Equal ranks keep arrival order.
Neither strategy guarantees a global optimum.

Both strategies keep the first complete route on a tie. The seed competes
even if its prefixes leave the beam. Only `score` at the full horizon can win.
Override it to return `None` for a missed finish. For a time trial, record
the first qualifying tick in state and use `Goal::Minimize`. Define the
allowed inputs after finishing. Keep prefix ranks in the same direction
as the objective. The search compares signed 64-bit integers directly.

## Budget and verify a campaign

Call `advance` with an additional proposal budget. Illegal actions and
missed finishes consume one proposal each. Initialization, restore and
verification consume none. A machine error leaves the failing proposal
pending. The index in an error starts at zero.

`Replay::Shared` keeps one machine at the fork point. The next proposal
can extend that prefix or replay a different one from scratch. Clone all
mutable state, including controller latches and scoring history. Check the
same workload with `Replay::Cold`, which starts each proposal from scratch.
`verify` always starts a fresh machine and checks the winning score.
It does not launch a process or verify an independent emulator.

Use a stable model identity covering the image digest, emulator and model
versions, start, ports, timing, rules and objective. Change it whenever
the contract changes and start a new campaign. Keep the identity and all
behavior it describes fixed throughout a run. The library checks the
identity during search, verification, save and restore. Discard the campaign
if it reports `ModelChanged`. The library cannot detect all behavior changes
under the same identity.

Checkpoint inputs must round-trip through JSON with their typed values
intact. Saving rejects a change such as `Some(None)` decoding as `None`.
Version 2 rejects older checkpoints because they lack this check.

A checkpoint holds the plan, counters, winner and cursor, including both
beam layers. It contains inputs and no machine snapshots. Keep the bytes
private. Resume checks the version, model and
plan and replays retained routes. The SHA-256 checksum detects accidental
damage. Only load trusted local checkpoints.

Try the [NES controller example](../../../NES/crates/lemurs-tetanes/README.md#search-for-three-taps)
to compare the number of emulated frames and resume across processes.
