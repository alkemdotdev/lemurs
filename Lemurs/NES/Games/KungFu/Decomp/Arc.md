# Kung Fu · An airborne attack sets the landing 17 updates later

**TL;DR** An uninterrupted jump lands 33 updates after takeoff, but a punch or kick holds Thomas at his current height for 10 updates and sets his landing 17 updates after the attack starts.

Count the launch as offset 0. Each update in these two recordings takes
1 frame. The height is the difference between ground Y (135 px) and the
player coordinate in RAM (`$B6`). The sprite can change shape while that
coordinate stays still.

| In the 3:30.287 run | Giant | Mr. X |
| --- | ---: | ---: |
| Launch | frame 7,252 | frame 12,946 |
| First reach 27 px | frame 7,263 | frame 12,957 |
| Start the kick | frame 7,275 | frame 12,959 |
| Time from launch to kick | 23 frames | 13 frames |
| Last frame at 27 px | frame 7,284 | frame 12,968 |
| Land | frame 7,292 | frame 12,976 |
| Time from launch to landing | 40 frames | 30 frames |

Thomas stays at the peak for **22 frames** against the Giant and
**12 frames** against Mr. X. Both kicks hold his height for the same
10 frames, including the frame the game accepts B. The difference comes
from how long he waits at the peak before he kicks. Against Mr. X the
recording already holds B on frame 12,958. The [input handler](../Physics/Jump.lean)
skips that frame.

## Attack before the peak to stay 4 px lower

Without an attack or damage the [vertical model](../Physics/Arc.lean)
gives this sequence. Each row lasts until the next one begins.

| Offset from launch | Height above the floor | Animation step after the update |
| ---: | ---: | ---: |
| 0 frames | 3 px | 9 |
| 2 frames | 11 px | 8 |
| 4 frames | 15 px | 7 |
| 6 frames | 19 px | 6 |
| 8 frames | 23 px | 5 |
| 11 frames | 27 px | 4 |
| 23 frames | 19 px | 3 |
| 26 frames | 15 px | 2 |
| 29 frames | 11 px | 1 |
| 31 frames | 3 px | 0 |
| 33 frames | 0 px | 2 on the ground |

If the game accepts the attack 10 or 11 frames after launch, Thomas
holds at **23 px**. Even on frame 11 the handler runs before the normal
update would lift him to 27 px. An attack from frame 13 through frame 23
holds at **27 px**. Both paths then drop to 15 px after 10 frames, 11 px
after 13 frames, 3 px after 15 frames and 0 px after 17 frames.

## The animation keeps the old height when an attack ends

These are CPU addresses in the [US NTSC image](../cartridge.json).

- The timer loop at `$8317–$8337` decrements a nonzero `$21` on an
  unfrozen update. The call at `$87DD` can accept input before the
  animation call at `$882E`. Launch clears the timer and seeds step 10
  (`$A4FD–$A518`). An accepted air attack seeds step 5 and clears the
  timer (`$A4CD–$A4DB`, `$A5A0–$A5BF`).
- The jump path at `$A8A9` waits for zero. Normally `$A8C4–$A8D3` uses
  the **old** step in `$68` to select a duration at `$9B82` and Y at
  `$9B9C`, then decrements the step. At step 0 it restores ground Y and
  returns through `$A884` and `$A8D7`, clearing the saved direction.
- During an attack, `$A8B3–$A8C3` sets the timer to 7 and decrements
  the step. The first decrement leaves step 4. The second goes through
  `$A886`, clears the attack and sets both step and timer to 3. Neither
  path writes Y. Those 7 updates plus 3 more explain the hold. A normal
  jump at step 3 has a height of 19 px. The same step after an attack
  can still mean 23 px or 27 px.

## Damage can end a jump early

When Thomas loses health and survives, `$C47B–$C494` checks the airborne
flag and the step. At step 4 or above, it selects a new step from
`$BDB5` and clears the timer. Step 9 becomes step 0, so the next
animation call lands immediately.

In the faster run Thomas launches on frame 7,308. He loses 21 health
points and lands on frame 7,309. He launches again on frame 7,313,
loses 12 health points and lands on frame 7,315. The first floor shows
why update order matters. On frame 1,560 his health drops, the step and
timer are both 0, but he is still 3 px above the floor. He lands on
frame 1,561.

## Check the proofs and replay observations separately

Run `lake build Lemurs.NES.Games.KungFu.Physics.Arc` to check the
[model](../Physics/Arc.lean). The proofs assume one animation call per
update, an accepted launch and no further event except where specified.

- `plain_arc` checks every airborne step and timer against the input
  model, identifies the peak and shows the first landing at offset 33.
- `strike_height` gives the incoming Y for each allowed strike offset.
  `strike_arc` checks the hold and first landing for both heights.
- `hit_order` checks the two possible orders of damage and animation
  immediately after launch.

The [two pinned QuickNES checks](../Physics.md#compare-predicted-movement-with-the-two-recordings)
run `Arc.checkTrace` from the first airborne row through each landing,
inclusive. Row numbers start at 1 after power-on.

| Observation | 3:30.836 run | 3:30.287 run |
| --- | ---: | ---: |
| Complete jumps | 44 jumps | 44 jumps |
| Matched phase, step, timer and Y | 1,321 rows | 1,371 rows |
| Predicted attack starts | 32 starts | 31 starts |
| Observed health drops | 12 drops | 13 drops |
| Earlier landing than without damage | 6 jumps | 5 jumps |
| Wrong Y if damage is ignored | 13 rows | 5 rows |
| Wrong Y if attacks and damage are ignored | 410 rows | 421 rows |

Both controls keep comparing through the recorded landing, holding
ground Y if the model lands first. Ignoring all events first fails on
frame 822 of both runs. The first kick starts on frame 821 and holds
Y at 112 px. The ordinary update would write 108 px. Ignoring damage
alone first misses Y on frame 1,583 in the slower run and frame 1,561
in the faster run.

The checker takes launches from the airborne flag and verifies Up.
It uses the current pad and prior dispatch, latch and blocking fields
to decide attacks. It takes health drops from `$04A6` and treats a
pending hit at `$0496` after a drop as damage after animation, otherwise
before. This ordering is an inference from the frame boundaries.
Neither the proofs nor the trace check derive collision times, prove
instruction equivalence, or measure the rendered sprite.
