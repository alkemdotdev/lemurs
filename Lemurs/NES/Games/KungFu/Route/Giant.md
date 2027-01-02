# Kung Fu · The ordinary floor 3 bonus requires the stairs by frame 7,518 for an 11-frame gain

**TL;DR** After the second hit on frame 7,315, both the jump-kick and ground-attack models rule out stair entry before frame 7,519, one frame past the deadline for an earlier floor 4 load with an ordinary bonus.

The [midair knife hit](EarlyGiant.md) changes the climb. It enters the stairs on
frame 7,551 and loads floor 4 on frame 8,422, outside the ordinary model.

| Frame 7,315 | Frame 7,343 | Frame 7,360 |
| --- | --- | --- |
| ![The Giant’s foot overlaps Thomas as a knife comes in from the right.](../frames/still-7315.webp) | ![Thomas is airborne above the Giant, with a 3,000-point award at the contact.](../frames/still-7343.webp) | ![Thomas is on the ground below a hit spark while the Giant falls backward.](../frames/still-7360.webp) |
| The kick takes 12 health points. | The game registered the knockout 3 frames ago. | Thomas starts walking again. |

In the [3:30.287 run](../README.md), the Giant hits Thomas twice.
The second hit leaves Thomas with 13 health points. A knife later takes
12 more. With just 1 point to count at the stairs, floor 4 loads on frame
8,444. We kept the original inputs through that second hit and tried to
move the load forward by 11 frames.

## Beating the Giant 8 frames sooner costs 11 frames at the next floor

Keep the original inputs through frame 7,315. Release everything for
2 frames, press Right on frame 7,318, then hold Left until the stairs.
Add Up on frame 7,322 and B on frame 7,332 for 1 frame each.
Release everything once Thomas starts climbing.

| Event | Original kick | Earlier kick |
| --- | ---: | ---: |
| Giant falls | frame 7,340 | frame 7,332 |
| Knife hits Thomas | frame 7,356 in the air | frame 7,361 on the ground |
| Stationary time from knockout to stairs | 3 frames | 15 frames |
| Thomas enters the stairs | frame 7,529 | frame 7,534 |
| Floor 4 loads | frame 8,444 | frame 8,455 |

In two fresh QuickNES runs, Thomas had 1 health point and a stair
fraction of 128 at both entries. The earlier kick puts Thomas on the
ground before the knife catches him. He spends 2 frames stationary
at the landing and another 13 frames stationary after the knife hit.
The original jump overlaps both delays. We stopped the comparison at
the floor load.

## All 432 early jumps stay in place

Thomas is at x = 299 px. On frame 7,316 the [input handler](../Decomp/Dispatch.md)
skips its turn because his pose changed. On frame 7,317 the game still
remembers the previous Up press. It takes another release to start a jump.

We tried all 36 legal controller choices on each of the next 3 frames,
from frame 7,316 through frame 7,318. One controller has 3 horizontal
choices, 3 vertical choices and 4 ways to use A and B. Port 2 stays idle.

| First launch after the hit | Input triples | State on frame 7,318 |
| --- | ---: | --- |
| No launch | 46,224 | On the ground |
| Frame 7,318, facing left | 144 | Stationary, x = 299 px |
| Frame 7,318, facing right | 288 | Stationary, x = 299 px |
| Earlier launch or any moving launch | 0 | — |

For example, hold Left on frame 7,316, release everything on frame 7,317
and press Up + Left on frame 7,318. Thomas turns left and jumps in place.
The jump takes its movement from the saved walk request. Pressing Left
on the launch frame cannot supply the missing momentum.

## The earliest moving kick leaves at least 189 frames to the stairs

A moving jump can start no earlier than frame 7,319. The first
[airborne strike](../Physics/Jump.lean) can start 10 updates later.
The counter at `$49` reads 123 just after the second hit. Assuming one
increment per frame, frame 7,329 gives 137. Thomas attacks on even
counter values, so the first possible contact is frame 7,330.
A freeze would require checking this alignment again.

Give Thomas every advantage for the remaining walk.

1. Let the Giant retreat at up to ¾ px per frame from x = 281 px after
   frame 7,326. Even granting the best fractional carry, he can only
   reach x = 278 px by frame 7,330.
2. The [jump kick](../Physics/Boss.lean) needs a gap of at least 12 px.
   That puts Thomas at x = 290 px or farther from the left edge.
3. He must attempt x = 79 px to [trigger the stairs](../Decomp/Pixel.md).
   With ⅞ px saved and a speed of 1⅛ px per frame, the remaining
   210⅛ px need at least 187 moving frames. Even a full fractional
   byte of 255 gives the same minimum.
4. Allow two stationary frames for landing. The original run stands
   still for 3 frames after contact with the knife. We charge only
   2 frames in total even when recovery and landing overlap.

That gives frame 7,519. A later kick might reach farther left.
[`contact_floor`](Giant.lean) checks all later contacts as well.
It also covers the early stationary jump if Thomas stays at x = 299 px
until the hit. No input is known to attain the bound.

## Three punches also miss the earlier update

The Giant has 24 health points left on frame 7,315. A grounded punch
takes 9 points and a grounded kick takes 7 points. Even two punches
leave him with 6 points. Repeated contact during a single attack
cannot charge him again while the [spent flag](../Decomp/Boss.md) stays set.

In the original run, the punch on frame 7,294 enters animation step 2
with 2 ticks left. At the end of frame 7,296 it enters step 1 with 7
ticks left. The collision check at `$C208` runs before the animation
update at `$A86D`. That gives it seven chances to check step 1, from
frame 7,297 through frame 7,303. Thomas takes only the turns when
`$49` is even. Frame 7,304 clears the spent flag.

The [ground model](GiantGround.lean) lets Thomas attack immediately
on frame 7,316 and treats every frame as his turn. The first swing
gets its first chance to hit on frame 7,319. A full window needs
7 frames in step 1 and at least 1 frame outside it to reset.
We let each follow-up skip all other delays.

| Earliest check in the model | Move | Giant’s health after contact |
| --- | --- | ---: |
| Frame 7,319 | Punch | 15 points |
| Frame 7,327 | Punch | 6 points |
| Frame 7,335 | Punch | Below zero |

By frame 7,335 the Giant can have retreated at most 7 px. Even a
punch needs a gap of 10 px, so Thomas is at x = 284 px or farther
right. From there he needs at least 182 moving frames and, **if
two frames are stationary after the blow**, at least 184 frames
in total. That puts him at the stairs on frame 7,519 at the earliest.

`Ground.knockout` proves the time bound for uninterrupted windows.
`Ground.no_earlier_load` also requires the final left-facing overlap,
retreat cap, two stationary frames and ordinary movement and bonus rules.
A canceled swing that resets the hit flag early, another damage
source or a mixed sequence ending on the ground needs a separate check.

## The next update costs 11 frames

Floor 3 starts on frame 6,057. The [bonus clock](../Model.lean) groups
stair entries into windows of 11 frames. The following two model entries give Thomas
zero health points and an automatic stair fraction of 128.

| Stair entry | Floor 4 load |
| --- | --- |
| Frame 7,518 | Frame 8,433 |
| Frame 7,519 | Frame 8,444 |

A later arrival can leave less time to count. [`load_floor`](Giant.lean)
checks the entire timer and health calculation for every entry from
frame 7,519 onward. The original run reaches the stairs on frame 7,529,
the last frame that can use the same update as frame 7,519.

The airborne proof assumes the [ordinary movement and bonus rules](README.md),
the measured takeoff restriction, an uninterrupted jump to the final
left-facing kick, the counter and retreat limits above, and at least
two stationary frames between the knockout and stair entry. The
`Crosses` path in [`no_earlier_load`](Giant.lean) omits those two frames.
An earlier change to the [spent punch](../Decomp/Boss.md), a mixed
attack sequence, a different landing or an unusual stair transition
remains worth testing.

## Repeat the search and check the proof

Use the [US cartridge and two-frame turn recording](../Tools.md).
The [fast Lemurs engine](https://github.com/alkemdotdev/lemurs/pull/96)
and a separate [QuickNES](../README.md) pass agreed
on all launch counts and launch positions. Each started once and
branched 47,988 times, stepping through 55,303 movie rows including
the shared opening. The QuickNES opening matched all 2,048 RAM bytes
on every one of its 7,315 rows against the original QuickNES replay.

```sh
cargo build --locked --release -p lemurs-nes-kungfu-search --bin search
target/release/search "$ROM" "$MOVIE" grid 7318 7316:all 7317:all 7318:all |
  awk -F, 'NR > 1 {
    if ($13 == 0) count["grounded"]++
    else count[$13, $14, $15, $16, $8, $9, $17]++
  } END {
    for (key in count) {
      label = key
      gsub(SUBSEP, " ", label)
      print label, count[key]
    }
  }'
lake build Lemurs.NES.Games.KungFu.Route.GiantGround
```

Each launch row gives the first launch frame, action, walk request,
pose, world X, walking fraction, turn counter and number of triples.
Both launch groups have walk request 0, pose 9, fraction 224 and
turn counter 126. Action 4 faces left. Action 5 faces right.
