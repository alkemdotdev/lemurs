# Kung Fu · The fastest one-cast Wizard exit loads floor 5 on frame 13,239

**TL;DR** The rightward Wizard pass reaches the earliest floor 5 load in our movement and timer model, giving a 3:59.206 clear with the two-knife opening and the recorded last floor.

The [input](../Book/Inputs/fast-wizard.csv) starts timing on frame 487.
Thomas still has 1 health point at the fourth stairs. The Wizard has
all 48. Floor 5 loads on frame 13,239 and READY clears 159 frames later.
The last floor takes 1,465 frames through the visible exit.

**13,239 + 159 + 1,465 − 487 = 14,376 frames.**

[Lean checks the lower bound](SkipTime.lean#L156) and
[the measured example](SkipTime.lean#L578). A one-cast pass here means
at most 33 walk checks between the saved 64 px range measurement and
the first dismissal comparison. Earlier spells are allowed. A different
opening or last fight, a longer stale range flag, an unusual stair
transition or a forced displacement can change this answer. We have not
proved that all cartridge executions obey these rules.

## The two counters share one clock

The [two knife jumps](../articles/air-stairs.astro) put floor 4 READY on
frame 8,570. Count from there. Starting at x = 129 px with 64/256 px in
reserve, Thomas needs at least 1,124 updates to reach x = 1,393 px.
Only then can the camera bring the stationary Wizard into activation
range. Each permitted walk adds 288/256 px, including fractional carry.

The game loads 156 ticks at activation and another 32 when the double
appears. Both writes follow the timer pass. A tick is due every 11
updates. The phase is zero on updates 1,120
and 1,131. The first is too early for activation. The earliest decrement
comes one update after the second. The 156th comes on update
**1,131 + 1 + 155 × 11 = 2,837**. The second countdown shares that grid,
so it cannot take a free tick in the same update. The first possible
dismissal is update **2,837 + 32 × 11 = 3,189**, or movie frame 11,759.
The [clock proof](SkipTime.lean#L64) also permits delayed triggers.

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

| Event | Earliest in this model | Measured pass |
| --- | ---: | ---: |
| Double appears | Frame 11,407 | Frame 11,412 |
| First dismissal comparison | Frame 11,759 | Frame 11,760 |
| Last position sample | Frame 11,788 | Frame 11,789 |
| Stairs take control | Frame 11,884 | Frame 11,890 |
| Floor 5 loads | Frame 13,239 | Frame 13,239 |

At least 96 walks remain to attempt x = 1,713 px. Two other inputs
actually reached the stairs on frame 11,884 from x = 1,605 px on frame
11,788. The [arithmetic checks](SkipTime.lean#L595) cover both fractions.

## Six earlier frames still tie

In the measured pass the rear figure is at x = 1,470 px. With the camera
at x = 1,472 px, the two figures project to −2 px and 182 px. The game
compares **254 against 182** and keeps the rear figure. From x = 1,602 px
with 32/256 px saved, Thomas walks 35 times, stops for 2 updates and
walks another 64 times. The last step starts the automatic climb.

The [ordinary bonus](../Route/Loss.lean) rounds twice on the same grid.
An entry on frame 11,884 waits 6 frames. Frame 11,890 waits none. Both
lead to frame 13,239 at 1 HP. The proof allows later entries to spend
less time paying out the timer. None can improve this load within the
model. Catching the first window requires at most 4 HP and rules out
even 7 stopped walks after the [final sample](SkipTime.lean#L421).

To check the proof from the repository root, run
`lake build Lemurs.NES.Games.KungFu.Physics.SkipTime` followed by
`lake env leanchecker --fresh Lemurs.NES.Games.KungFu.Physics.SkipTime`.
