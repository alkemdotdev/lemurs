# Kung Fu · Walk left to leave the undefeated Wizard behind

**TL;DR** Hold Left on frame 11,798 to move the Wizard one pixel past the right edge of the screen during a swap, then walk right to enter the stairs on frame 12,337 with the Wizard still at 48 health points.

Keeping Down for one extra frame leaves the Wizard **on** the right edge.
The difference between screen x = 255 px and screen x = 256 px decides
which of the two bodies disappears. Both recordings use ordinary player
1 controls on the US NTSC game. Neither edits memory.

This is a floor 4 bypass. The [3:30.287 recording](../README.md) reaches
the same stairs on frame 10,085, **2,252 frames earlier**. Waiting for
the [summon timer](../Wizard.md) costs more time than beating the Wizard.

## Make the double appear

Start with the [two-frame turn](../Tools.md). Count completed input rows
from 1, including lag. Keep the first 9,788 rows. Hold only the listed
button throughout each range, including both ends.

| First row | Last row | Button | Duration |
| ---: | ---: | --- | ---: |
| 9,789 | 10,023 | Left | 235 frames |
| 10,024 | 11,396 | None | 1,373 frames |
| 11,397 | 11,422 | Right | 26 frames |
| 11,423 | 11,454 | Left | 32 frames |
| 11,455 | 11,495 | Right | 41 frames |
| 11,496 | 11,797 | Down | 302 frames |
| 11,798 | 11,833 | Left | 36 frames |
| 11,834 | 12,338 | Right | 505 frames |

At the [range check](../Decomp/Source/kungfu.s#L10674) on frame 11,422,
the previous measurement puts the Wizard 64 px ahead. The game remembers
that he is close enough to summon a double. During a 32-update spell,
Thomas moves away. When the game [uses the flag](../Decomp/Source/kungfu.s#L9423)
on frame 11,454, the measured gap has grown to 96 px. The stored distance
is one less. The double gets a tracking distance of **95 px** in `$039F`.

The double starts on the left and trades places with the Wizard on
frame 11,495. Now the Wizard trails Thomas and the double walks ahead.
Thomas still cannot go right through the double. He needs the game to
remove the **front** figure.

## Turn the right edge into zero

The [dismissal routine](../Decomp/Source/kungfu.s#L10654) compares
the two screen x values as unsigned bytes. If the double's byte is
at least the Wizard's, the two slots exchange world coordinates and
facing directions. Slot 5 stays the real Wizard. The game discards
the double's slot after the last comparison.

For the first comparison on frame 11,803, the Wizard is still behind.
He takes the forward position. For 30 more updates the game repeats
the comparison. The two world positions stay fixed, but Thomas keeps
walking left and the camera follows him. The last comparison on frame
11,833 uses the screen positions **saved on frame 11,832**.

| What changed | Left on frame 11,798 | Down on frame 11,798 |
| --- | ---: | ---: |
| Thomas on frame 11,803 | 1,182 px | 1,183 px |
| Walking fraction on frame 11,803 | 96/256 px | 64/256 px |
| Front figure in world coordinates | 1,277 px | 1,278 px |
| Distance covered in the next 29 walks | 33 px | 32 px |
| Thomas on frame 11,832 | 1,149 px | 1,151 px |
| Scroll saved on frame 11,832 | 1,021 px | 1,023 px |
| Front figure minus scroll | **256 px** | **255 px** |
| Wizard byte vs. double byte | **0 vs. 100** | **255 vs. 98** |
| Wizard after dismissal | 1,121 px, behind | 1,278 px, ahead |

In the passing run the last comparison swaps the Wizard back to the
left. The game frees the body at x = 1,277 px. In the other run the
Wizard keeps the forward position. Recomputing screen x from the
**current** scroll would give 257 px in that run, or a low byte of 1.
That would falsely predict a second bypass. Thomas instead takes lethal
damage on frame 12,231. The life counter still reads 4 at the cutoff.

## Reach the stairs

Frame 11,834 still executes the saved Left. Thomas reaches x = 1,147 px
with 64/256 px of walking credit. The next 502 walks take him to
x = 1,712 px. The next step tries to pass that edge.

At [the stair instruction](../Decomp/Source/kungfu.s#L3560) on frame
12,337, Thomas has 37 health points and 4 lives. The Wizard still has
all 48 health points at x = 1,471 px. He moves to x = 1,472 px before
the frame ends. The earlier observation at the control-flow decision
distinguishes entering the stairs with a live Wizard from a later update.

## Check the proof and the game separately

- [Tracking](../Physics/DoubleTrack.lean#L120) models the two NES
  additions and the page-6 clamp. Page 7 would escape the clamp, but
  the [one-cast bound](../Physics/DoubleExit.lean#L210) limits the
  offset to 99 px under its distance and duration assumptions.
- [The comparison](../Physics/DoubleExit.lean#L33) can leave the rear
  body alive when the front is at least 128 px ahead of Thomas, or
  when the rear is at least 129 px behind him and left of x = 1,472 px.
  This assumes a legal camera, the player between the figures, a front
  position no greater than 1,680 px and less than 256 px between bodies.
- [The movement bound](../Physics/DoubleExit.lean#L150) assumes the
  pair stays in place, each initial gap is at least 12 px, and the
  usual walk and collision rules apply. With 29 updates to the sampled
  frame, a forward tracking offset of at least 95 px is necessary for
  the right-edge wrap. At exactly 95 px the initial fraction must be at
  least 96/256 px. The passing run meets both thresholds exactly.
- [The two recorded branches](../Physics/DoubleExit.lean#L263) differ
  in the resulting low bytes. The [final walk](../Physics/DoubleExit.lean#L283)
  is as fast as the ordinary movement rule permits from frame 11,834.
  The replay supplies the entry states. The Lean theorems do not derive
  those states from power-on.

Run these checks from the Lemurs root. The Lean modules need no image.
For the CPU probe, set `ROM` to the pinned US image and `PADS` to the
raw one-byte-per-row P1 stream of the two-frame turn.

```sh
lake --wfail build Lemurs.NES.Games.KungFu.Physics.DoubleExit
lake env leanchecker --fresh -v Lemurs.NES.Games.KungFu.Physics.DoubleExit
python3 -B Lemurs/NES/Games/KungFu/DoubleProbe/check.py "$ROM" "$PADS"
```

The [driver](check.py) verifies all four edited input digests. The
[CPU probe](Trace.rs) checks 327,680 isolated comparisons across all
five possible copy slots and every pair of screen bytes. It also runs
the passing input, the one-frame change and two [40 px tracking
controls](../Wizard.md) from power-on. After a common checkpoint
on frame 11,400 the probe compares each complete 2,048-byte RAM image
between scalar execution and a separate fast run. All 3,199 snapshots
matched. Across 124 comparisons, just one reversed the world order.
Replacing the comparison with a strict inequality failed at the first
equal pair. Supplying current screen coordinates failed on frame 11,869
in the 40 px control that turns left.
