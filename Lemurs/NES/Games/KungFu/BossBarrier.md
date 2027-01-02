# Kung Fu · A live boss keeps Thomas at least 38 px from the stairs in the single-boss model

**TL;DR** Lean proves that Thomas cannot reach the stairs on any of the five floors while the live boss keeps its slot and follows the movement rules below.

## Mr. X steps back while Thomas still has to wait

Hold Left from frame 12,909 through frame 12,922 of the [3:30.287 run](README.md)
whose controller input has SHA-256 prefix `24e620e4`.
On frame 12,915 Mr. X steps back 9 px. Thomas waits until the next frame to
move. The game [checks Thomas first](Decomp/Source/kungfu.s#L1522), then
updates the boss. The table shows world coordinates **after** each movie frame.

| Frame | Thomas | Mr. X | Gap | Thomas’s walking fraction |
| --- | ---: | ---: | ---: | ---: |
| 12,910 | 282 px | 263 px | 19 px | 192/256 px |
| 12,911 | 281 px | 263 px | 18 px | 224/256 px |
| 12,912 through 12,914 | 281 px | 263 px | 18 px | 224/256 px |
| 12,915 | 281 px | 254 px | 27 px | 224/256 px |
| 12,916 | 279 px | 254 px | 25 px | 0/256 px |

At a gap of 18 px, Mr. X blocks all four attempts from frame 12,912
through frame 12,915. Each refusal preserves the fraction. The next
[permitted step](Decomp/Source/kungfu.s#L3529) adds 32/256 px and carries,
giving Thomas a 2 px step.

## The distance test also applies in the air

The [six-slot scan](Decomp/Source/kungfu.s#L3493) reads the saved direction,
object types, sides and horizontal distances. It never asks how high
Thomas jumped. A jump can [carry a direction](Decomp/Source/kungfu.s#L3254)
into this check. It cannot turn off the check.

Put both sets of stairs at X = 80 px by replacing X with 1,792 px − X
on floors 2 and 4. Thomas starts play at X = 1,663 px. The boss starts
at X = 224 px. A gap is Thomas’s coordinate minus the boss’s.
While the boss is ahead, the last gap that blocks Thomas comes from
`$9BA7`. The [approach test](Decomp/Source/kungfu.s#L9929) reads a
second table at `$CDEC`. Both tests use the measurements saved
[after the last movement pass](Decomp/Source/kungfu.s#L2435).
For gaps from 1 px to 255 px the [stored value](Physics/Geometry.lean)
is one less than the gap.

| Boss | Blocks through | Can walk toward Thomas from | Boss X at least | Gap at least | Thomas X at least |
| --- | ---: | ---: | ---: | ---: | ---: |
| Staff fighter | 8 px | 33 px | 111 px | 6 px | 118 px |
| Boomerang thrower | 8 px | 81 px | 112 px | 7 px | 119 px |
| Giant | 10 px | 33 px | 111 px | 9 px | 120 px |
| Wizard without a double | 13 px | 65 px | 112 px | 12 px | 124 px |
| Mr. X | 18 px | 33 px | 103 px | 13 px | 120 px |

The last three columns are separate lower bounds. A single state need
not attain them all. The boss can [walk 1 px](Decomp/Source/kungfu.s#L9903)
and Thomas can move at most 2 px. Even at the closest ordinary approach,
that leaves at least 30 px. Closer in, Thomas must start beyond the
blocking distance to move toward the boss. The
[retreat check](Decomp/Source/kungfu.s#L9993) lets a leftward retreat
start at X = 112 px. On a reflected floor it stops before taking that step.

## Four displacements need separate rules

- [Staff fighter](Decomp/Source/kungfu.s#L9109). A hit on step 3 pushes
  him 14 px toward the stairs, then clamps him to at least 112 px.
  Starting from 111 px, this can move him 1 px **toward Thomas**.
  The previous 7 px separation can shrink to 6 px.
- [Boomerang thrower](Decomp/Source/kungfu.s#L9210). A repeat hit can push
  him 16 px toward the stairs. He can take a step in the same update.
  The retreat check uses his new position. The approach test uses the old gap.
- [Wizard](Decomp/Source/kungfu.s#L10508). On an ordinary vanish he can
  stay on world page 4 or reappear 28 px ahead of Thomas, capped at
  raw X = 1,680 px. The placement uses Thomas’s position **after** walking.
  [Swapping with a double](Decomp/Source/kungfu.s#L10632) breaks the
  assumption that the same slot stays in front. The [summon timer](Wizard.md)
  limits when the Wizard can try this.
- [Mr. X](Decomp/Source/kungfu.s#L9665). His 7 px lunge needs at least
  22 px of separation. Even if Thomas moves 2 px, 13 px remain.
  His [9 px backstep](Decomp/Source/kungfu.s#L9790) checks X before
  subtracting. From 112 px he can reach 103 px in the model.

In [StairGate.lean](Physics/StairGate.lean), `live_bounds` proves by
induction that every allowed response preserves the last three columns.
It allows every saved direction, fraction and arrangement of the other
five slots on every update. `no_live_entry` excludes an attempt past
80 px. For a [legal camera](Physics/Camera.lean), `camera_iff` and
`edge_iff` require a start at 80 px or a 2 px request from 81 px.

## Check 57,975 updates against nine recordings

Run `python3 -B -m doctest Lemurs/NES/Games/KungFu/StairTrace/barrier.py`
to check shove, teleport and lunge boundaries without a cartridge.

Use the [US Game A QuickNES traces](splits.json), one 2,048-byte RAM
snapshot per movie frame. Set `PRIVATE` to their directory. These file
names identify the local examples. The [checker](StairTrace/barrier.py)
selects each recording by SHA-256 and rejects duplicates.

```sh
python3 -B Lemurs/NES/Games/KungFu/StairTrace/barrier.py \
  "$PRIVATE/skim.ram" "$PRIVATE/lapis.ram" "$PRIVATE/ember.ram" \
  "$PRIVATE/ghost.ram" "$PRIVATE/jade.ram" "$PRIVATE/joeref.ram" \
  "$PRIVATE/onyx.ram" "$PRIVATE/sable.ram" "$PRIVATE/spruce.ram"
```

Each check starts with the row before READY disappears and compares
consecutive rows through the boss knockout. Across the 45 fights,
all 57,975 updates matched the six cached distances and sides, camera,
player step, fraction and allowed boss response. Mr. X moved 7 px
forward 9 times and 9 px back 18 times. The sample contains no Wizard
double and no staff or boomerang displacement larger than 1 px.

The [cartridge proof](Decomp/Pixel.md) covers the walk and stair test
under its stated assumptions. The new induction assumes those measurements
stay current, the camera remains legal and the fighters follow the listed
transitions. A [lethal hit](Decomp/Source/kungfu.s#L7742) can move Thomas
4 px outside this walk rule. Post-frame RAM alone cannot exclude another
write inside the frame. A proof from power-on still needs to account for
those writes, slot changes and the Wizard’s double.
