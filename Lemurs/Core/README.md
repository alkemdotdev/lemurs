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
