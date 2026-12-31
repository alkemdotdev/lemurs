# Find the first matching observation and the lowest valid score

**TL;DR** Lean proves that stopping at the first match agrees with checking the full trace, and that splitting a finite search into batches preserves its lowest valid score.

## Which input reached the target?

A [machine](Machine.lean) emits a row after each input. The first input
produces row 0. The starting state has no row.

In the toy Dash game, hold Right twice and look for position 2px.
The first move lights a pixel that can block the second move.

| Interrupts | Positions after the two inputs | Check 1 row | Check 2 rows |
| --- | --- | --- | --- |
| Off | 1px, 2px | No hit | Row 1 |
| On | 1px, 1px | No hit | No hit |

Run these examples with `lake env lean` from the repository root.

```lean
import Lemurs.Core.FirstHit
import Lemurs.Core.Search
import Lemurs.Toy.Games.Dash.TraceExample
open Lemurs

def reachTwo (irq : Bool) (limit : Nat) :=
  FirstHit.runUntil (DashExample.full irq) (· >= 2) ⟨0, []⟩ [true, true] limit

#guard reachTwo false 1 == none
#guard reachTwo false 2 == some 1
#guard reachTwo true 2 == none

-- A saved score of 9 frames competes with two batches of attempts.
def firstBatch := Search.bestOf (some 9) [none, some 12]
#guard Search.bestOf firstBatch [some 9, some 8] == some 8
#guard Search.bestOf none [none, some 0] == some 0
```

- Use [`firstHit`](FirstHit.lean) on recorded rows or `runUntil` on a machine.
  `runUntil_eq_firstHit` proves they return the same index for any input
  list and bound. A miss covers only the supplied prefix.
- `runUntil_congr` transfers that result between machines when their
  post-step traces agree for every input list from the given start states.

## Which score won?

In [`bestOf`](Search.lean), use `none` for an absent or invalid attempt
and `some n` for a valid score. The caller checks validity and picks one
unit for all scores. A tie keeps the same score. The result carries no run ID.

| Theorem | Guarantee |
| --- | --- |
| `bestOf_eq_some_iff` | The winning value occurs in the initial score or attempts and is at most every valid score. |
| `bestOf_none` | Without an initial score, the result is absent exactly when every attempt is absent. |
| `bestOf_append` | Carrying the first batch’s result into the next gives the same score as a single pass. |

An untested route can still win. Global optimality needs a separate
argument that the search covered every eligible route.

## Match source rows, frames and polls

[ReplayClock](ReplayClock.lean) expands each source row into the frames
that hold its input. Each entry in `pollsPerFrame` gives the number of
controller polls in one frame. The caller supplies this schedule.

| Source index | Input | Schedule | Frame indices | Poll indices |
| ---: | --- | --- | --- | --- |
| 0 | A | `[]` | Skipped | None |
| 1 | Neutral | `[1]` | 0 | 0 |
| 2 | Neutral | `[]` | Skipped | None |
| 3 | A | `[0, 4]` | 1, 2 | 1 through 4, all in frame 2 |
| 4 | Neutral | `[1]` | 3 | 5 |

Frame 1 advances without a poll. For a capture numbering polls from 1,
`lookup recording ⟨5⟩ (-1)` finds A in frame 2. Using offset 0 finds
neutral in frame 3. Underflow and past-the-end labels return `none`.
`lookup_source` proves every returned input came from its indexed
source row and a frame with at least one poll.

Use `Ratio.convert` only for a known fixed ratio. At an example rate of
60 ticks/s, 3 ticks give 50ms. A single tick has no whole millisecond
equivalent, so conversion returns `none`. Exact conversions preserve order.

## Check a route certificate

[Route](Route.lean) takes a machine, start, input rule and finish test.
`replay` verifies every post-frame observation and the first finish.
`optimal` also checks membership and compares the legal finishes in the
supplied list. A tie qualifies. The verifier chooses this list and the rules.

The [synthetic example](ReplayTests.lean) checks the held button each
frame, independently of the poll schedule. Start neutral, then hold A for
2 consecutive frames. The table above supplies 4 frames and finishes after
3 frames. Waiting 1 more frame finishes after 4 frames. Releasing A between
presses misses the finish. These claims concern the synthetic machine only.

Run `lake build Lemurs.Core.ReplayTests` and
`lake env leanchecker --fresh Lemurs.Core.ReplayTests` to check the examples,
the `optimal_iff` theorem and their dependencies.
