# Kung Fu · Jumping narrows the target for a high knife

**TL;DR** On frame 1,559 of the 3:30.287 run, pressing Up with Left moves the edge of Thomas’s target 5 px inward and delays the knife hit by 1 frame.

The high knife comes from the left. Thomas is at screen x = 128 px.
On the ground his target starts at 123 px. When he jumps, it starts
at 128 px. The knife reaches 125 px on the first test and 128 px on
the next. A tie hits. Thomas loses 12 health points on frame 1,560.

## Read the gap before the knife moves

Each row uses the screen coordinates at the collision test in the
[US NTSC game](../cartridge.json). The game has already moved Thomas and
updated his animation. It has yet to move the knife. For a knife already
in flight, read its X from the **previous** post-frame RAM row.

| Run and frame | Thomas X | Knife X | Closest knife probe | Target edge | Result |
| --- | ---: | ---: | ---: | ---: | --- |
| Skim, frame 1,559 | 128 px | 120 px | 125 px | 128 px left | Miss by 3 px |
| Skim, frame 1,560 | 128 px | 123 px | 128 px | 128 px left | Hit |
| Skim, frame 7,355 | 128 px | 130 px | 133 px | 132 px right | Miss by 1 px |
| Skim, frame 7,356 | 128 px | 129 px | 132 px | 132 px right | Hit |
| Ghost, frame 7,567 | 17 px | 20 px | 23 px | 22 px right | Miss by 1 px |
| Ghost, frame 7,568 | 16 px | 18 px | 21 px | 21 px right | Hit and stair entry |

The [model](../Physics/Knife.lean) takes the knife’s stored X minus
Thomas’s screen X. The following ranges include both endpoints. They
assume the coordinates and probes fit in a byte without wrapping.

| Thomas’s pose | Horizontal range for a hit | High knife | Low knife |
| --- | --- | --- | --- |
| Standing | −10 px to +2 px | Hits | Hits |
| Crouching | −10 px to +2 px | Misses | Hits |
| Jumping, direction bit 0 | −5 px to +1 px | Hits | Hits on steps 9, 8, 1 and 0 |
| Jumping, direction bit 1 | −5 px to −3 px | Hits | Hits on steps 9, 8, 1 and 0 |

The knife tests X + 3 px first, then X + 5 px if the first point falls
short of the left edge. In a jump, the second target endpoint is 4 px
to one side of Thomas. With bit 1 set it is **left** of the first endpoint.
The comparison still accepts equality at the first endpoint. Sorting
the endpoints would change which knives hit.

The vertical test tries Y + 7 px first. It tries Y + 4 px only if the
first point is above the target. That second point is even higher.
So only the first point matters, at 151 px for a high knife and 175 px
for a low knife. The [jump steps](Arc.md) count down from 9. On steps
7 through 2 the bottom of the jumping target is at most 172 px.
A low knife passes underneath if every horizontal overlap falls there.

## The thrower can hit on the release frame

On floors 1 and 3 a visible thrower away from a wall normally starts
winding up when the gap is 12 px to 80 px, the cooldown has expired
and the slot has no knife in flight. The rule uses the low byte of
the [stored distance](README.md). Those gaps assume ordinary nearby
positions. Closer than 12 px the thrower tries to retreat. While the
cooldown runs, the thrower can wait or move according to the gap,
direction and previous throws.

A strike can override the cooldown. In Onyx and Lapis, frame 1,361
leaves the thrower with the strike flag set and 15 cooldown ticks left.
On frame 1,362 he starts winding up anyway. After 14 uninterrupted
updates he releases a high knife 8 px to his right, at screen x = 125 px.
It hits on frame 1,376. Health falls from 28 points to 16 points.
The active flag is clear both before and after that frame. Counting
transitions of the flag alone would miss the release.

The thrower chooses the height at the start of the wind-up. In Skim,
the random byte on frame 7,296 is 219, above the floor 3 threshold of
86. The high knife leaves on frame 7,310 and hits on frame 7,356.
The byte on frame 7,465 is 65, below the threshold. That low knife
leaves on frame 7,479. Thomas enters the stairs on frame 7,529 with
1 health point. The knife ends that frame at 53 px, still 37 px
to his right.

## The stairs leave time for one last hit

In Lapis the high knife hits on frame 7,384, leaving 1 health point.
Another high knife leaves on frame 7,500. Holding Left reaches the stairs
on frame 7,551. In Ghost, releasing Left for 17 frames from frame 7,510
lets that knife catch Thomas on frame 7,568. The game has already set the
stair mode. It still runs the knife check. The damage routine subtracts
12 points, sees a negative result, shifts world X from 80 px to 84 px
and explicitly writes 255 to the health byte. That value marks lethal
damage. See the [16-, 17- and 18-frame comparison](../Search.md#floor-3--taking-the-knife-at-the-stairs-costs-55-frames)
for the later floor load and life loss.

## Check the US routines

| CPU addresses | What to check |
| --- | --- |
| `$8317–$8359` | The pose timer at `$2B + slot` ticks each unfrozen update. The cooldown at `$3F + slot` ticks when `$20` rolls over, every 11 updates. The random shift runs before the thrower. |
| `$87D2–$8837` | The movement, actor, input, animation and knife calls occur in that order. Stair entry at `$A700–$A706` disables actor slot 0 before the actor call. |
| `$BDEB–$BFB1` | Kind 2 walks, waits or starts the wind-up. Poses 3 and 5 lead to release poses 4 and 6. The height threshold comes from `$0383`. |
| `$BFB2–$C01E` | Check four projectile slots in descending order. Read activity at `$03EC`, X at `$03D4`, Y at `$03D0` and fraction at `$03AD`, each plus the slot index. |
| `$C05E–$C093` | On a miss the first speed tier moves 2⅛ px per update, carrying the fraction and adding the signed camera correction in `$66`. Remove the shot at an unsigned X of 248 px or more. |
| `$C094–$C124` | Compare both axes using screen X at `$94`, the pose at `$69` and jump step at `$68`. |
| `$C462–$C52E` | Subtract damage. A result of zero survives. A negative result takes the lethal path in these encounters. |

## Reproduce the comparisons

These are one-step predictions from private QuickNES traces. Each has
14,256 controller bytes and 14,256 post-frame rows of 2,048 bytes each.
Frame numbering starts at 1. Check the controller and RAM digests against
the same route in [splits.json](../splits.json) before running the checker.

| Run | Thrower updates | Releases | Knife tests | Hits | Hits on release | False hits if moved first |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Skim | 1,047 updates | 5 throws | 150 tests | 4 hits | 0 hits | 5 tests |
| Onyx | 459 updates | 3 throws | 34 tests | 3 hits | 1 hit | 3 tests |
| Lapis | 669 updates | 5 throws | 135 tests | 4 hits | 1 hit | 4 tests |
| Ghost | 686 updates | 5 throws | 152 tests | 5 hits | 1 hit | 6 tests |

The last column substitutes the moved knife X on each recorded miss.
It counts individual tests. More than one test can fail for the same
knife. Removing Up from the checker’s input on frame 1,559 while keeping
the original trace made it predict a hit on that row. The recorded flag
still showed a flying knife.

From the repository root, export `PADS` and `RAM` for one route.

```sh
shasum -a 256 "$PADS" "$RAM"
lake build Lemurs.NES.Games.KungFu.Physics.Knife
lake env lean --stdin <<'LEAN'
import Lemurs.NES.Games.KungFu.Physics.Knife
open Lemurs.NES.Games.KungFu.Physics.Knife
#eval show IO Unit from do
  let some p ← IO.getEnv "PADS" | throw <| IO.userError "set PADS"
  let some r ← IO.getEnv "RAM" | throw <| IO.userError "set RAM"
  IO.println (← checkTrace (← IO.FS.readBinFile p) (← IO.FS.readBinFile r))
LEAN
```

Lean proves the three contact rules, the horizontal bound and the
wind-up release condition in the model. The checker predicts each live
thrower’s motion and timers, knife release, flight and impact from the
previous row and current pad. It reconstructs animation near contact
for the unarmed leftward walks and jumps in these traces. It takes
the prior strike flag, cooldown and slot allocation as inputs.
Enemy spawning, other damage sources, later towers and simultaneous
knife collisions remain outside the check. The instruction ranges
explain the model. Equivalence to the US CPU code remains unproved.
