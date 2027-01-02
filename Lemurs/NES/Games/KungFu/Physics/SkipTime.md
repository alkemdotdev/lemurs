# Kung Fu · An earlier opening brings the live Wizard pass to 3:58.840

**TL;DR** With a 22-frame lead entering floor 4, the same Wizard pass reaches the earliest load in our one-cast model and cuts the clear from 3:59.206 to 3:58.840.

The [earlier opening](../Book/Inputs/swift-wizard.csv) loads floor 4 on
frame 8,389. From the next frame through rescue, the controller sequence
matches the [3:59.206 pass](../Book/Inputs/fast-wizard.csv) starting on
frame 8,412. Thomas reaches the fourth stairs with 1 health point. The
Wizard still has all 48.

| Checkpoint | Previous opening | Earlier opening |
| --- | ---: | ---: |
| Floor 4 loads | Frame 8,411 | Frame 8,389 |
| READY disappears | Frame 8,570 | Frame 8,548 |
| Floor 5 loads | Frame 13,239 | Frame 13,217 |
| READY disappears | Frame 13,398 | Frame 13,376 |
| Final enemies vanish | Frame 14,863 | Frame 14,841 |
| Elapsed from frame 487 | 14,376 frames | 14,354 frames |

[Lean checks the same floor 4 minimum](SkipTime.lean#L609) for the new
opening. From the first picture without READY, floor 4 takes at least
4,669 frames to load floor 5. Adding the 159-frame READY delay and the
1,465-frame last floor gives **13,217 + 159 + 1,465 − 487 = 14,354 frames**.

The [original lower bound](SkipTime.lean#L157) and
[measured example](SkipTime.lean#L579) count from the start of floor 4.
A one-cast pass here allows at most 33 walk checks from the saved
64 px range measurement to the first dismissal comparison. Earlier
spells are allowed. A different opening or last fight, a longer stale
range flag, an unusual stair transition or a forced displacement can
change this answer. We have not
proved that all cartridge executions obey these rules.

## The two counters share one clock

Count updates from frame 8,548. Starting at x = 129 px with 64/256 px in
reserve, Thomas needs at least 1,124 updates to reach x = 1,393 px.
Only then can the camera bring the stationary Wizard into activation
range. Each permitted walk adds 288/256 px, including fractional carry.

The game loads 156 ticks at activation and another 32 when the double
appears. Both writes follow the timer pass. A tick is due every 11
updates. The phase is zero on updates 1,120 and 1,131. The first is
too early for activation. The earliest decrement comes one update
after the second. The 156th comes on update
**1,131 + 1 + 155 × 11 = 2,837**. The second countdown shares that grid,
so it cannot take a free tick in the same update. The first possible
dismissal is update **2,837 + 32 × 11 = 3,189**, or movie frame 11,737.
The [clock proof](SkipTime.lean#L65) also permits delayed triggers.

## The last comparison gives Thomas 29 steps

The [low-byte decision](DoubleExit.lean) reads the previous picture’s
positions. The 31st comparison therefore uses the position after 29
more walks. The leading figure must pass screen x = 255 px or the rear
figure must go off screen left. The first option leaves Thomas at most
at x = 1,552 px because the leader stops at 1,680 px.

For the second option, the camera stops at x = 1,472 px, so the rear
Wizard must be at x = 1,471 px or less. Thomas could be at most 64 px
ahead of him at the saved range check. Even granting 33 walk checks
through the cast and 29 more through dismissal, Thomas gains at most
**⌊(255 + 62 × 288) / 256⌋ = 70 px**. His last sampled x is therefore
at most **1,471 + 64 + 70 = 1,605 px**.

| Event | Earliest in this model | Measured pass | Earlier stairs |
| --- | ---: | ---: | ---: |
| Double appears | Frame 11,385 | Frame 11,390 | Frame 11,386 |
| First dismissal comparison | Frame 11,737 | Frame 11,738 | Frame 11,737 |
| Last position sample | Frame 11,766 | Frame 11,767 | Frame 11,766 |
| Stairs take control | Frame 11,862 | Frame 11,868 | Frame 11,862 |
| Floor 5 loads | Frame 13,217 | Frame 13,217 | Frame 13,217 |

At least 96 walks remain to attempt x = 1,713 px. The
[earlier stairs input](../Book/Inputs/swift-early.csv) reaches
x = 1,605 px with 128/256 px saved on frame 11,766. It uses exactly
those 96 walks. [Lean checks both stair times](SkipTime.lean#L620).

## Six earlier frames still tie

In the measured pass the rear figure is at x = 1,470 px. With the camera
at x = 1,472 px, the two figures project to −2 px and 182 px. The game
compares **254 against 182** and keeps the rear figure. From x = 1,602 px
with 32/256 px saved, Thomas walks 35 times, stops for 2 updates and
walks another 64 times. The last step starts the automatic climb.

The [ordinary bonus](../Route/Loss.lean) rounds twice on the same grid.
An entry on frame 11,862 waits 6 frames. Frame 11,868 waits none. Both
lead to frame 13,217 at 1 HP. The proof allows later entries to spend
less time paying out the timer. None can improve this load within the
model. Catching the first window requires at most 4 HP and rules out
even 7 stopped walks after the [final sample](SkipTime.lean#L422).

To check the proof from the repository root, run
`lake build Lemurs.NES.Games.KungFu.Physics.SkipTime` followed by
`lake env leanchecker --fresh Lemurs.NES.Games.KungFu.Physics.SkipTime`.
