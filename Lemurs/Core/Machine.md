# Compare machine traces in Lean

**TL;DR** Prove that two machines give the same answer after each input, even when they store different state.

## What counts as a step?

Choose the input and observation for the question you want to answer. For
example, a controller test can use one bus read as a step. A replay can use
a completed frame when the observations between frames do not matter.

| [Machine](Machine.lean) operation | What the caller gets |
| --- | --- |
| `run` | Final state, or the starting state for empty input |
| `trace` | One observation after each input, in order |
| `trace_append` | The same trace when you resume from the state reached by a prefix |

Trace index 0 follows input 1. The starting state has no entry.

## Prove a shortcut

1. Relate the two starting states. The compact state can omit fields.
2. Prove that related states give equal observations.
3. Prove that both machines stay related after every shared input.

`Simulation.equivalent` gives equality of the observed traces for every
finite input list. The theorem concerns the two models and the observations
you picked. Connecting either model to hardware needs separate evidence.

## Try two Right inputs in Dash

[The Dash example](../Toy/Games/Dash/TraceExample.lean) compares a machine
that draws a screen with one that stores only the position. Start at
position 0 with a blank screen.

| Interrupts | Full positions | Compact positions |
| --- | --- | --- |
| Off | 1 → 2 | 1 → 2 |
| On | 1 → 1 | 1 → 2 |

With interrupts off, the proof covers every finite input list. With
interrupts on, pixel 1 can block the second move. Keep that case as a
test whenever the shortcut changes.
