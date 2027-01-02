# Kung Fu · Saving 11 frames on floor 2 requires a change by frame 3,604

**TL;DR** With the first 3,604 input rows fixed, all 46,656 three-frame combinations leave Thomas too far from the stairs for an earlier floor 3 load under the ordinary movement and bonus rules.

| Frame 4,258 | Frame 4,289 | Frame 4,312 |
| --- | --- | --- |
| ![Thomas meets the boomerang thrower on floor 2.](../frames/still-4258.webp) | ![Thomas attacks the boomerang thrower in the air.](../frames/still-4289.webp) | ![The boomerang thrower falls.](../frames/still-4312.webp) |
| Thomas has 0 health points. | The first hit has landed. | The knockout was 3 frames ago. |

The captions give the game state after each frame. The health bar
on frame 4,258 still shows the previous value.

In the [3:30.287 run](../README.md), Thomas hits the boomerang thrower
twice and enters the stairs with no health points to spare. A faster
fight looks promising. But even if the boss vanished before the first
kick, the next floor would still load too late to save time.

## The last useful stair entry is on frame 4,461

READY disappears on frame 3,044. The game checks the stairs every 11 frames.
It also counts out the remaining time. The second effect can favor a later
arrival. Here are four [model evaluations](Second.lean), each with 0 health
points. On this rightward floor, the stair actor’s fraction makes no difference.

| Enter stairs | Load floor 3 | Compared with the recorded load |
| --- | --- | --- |
| Frame 4,461 | Frame 5,887 | Saved 11 frames |
| Frame 4,473 | Frame 5,909 | Lost 11 frames |
| Frame 4,477 | Frame 5,898 | Tied |
| Frame 4,481 | Frame 5,898 | Tied |

A 4-frame delay from frame 4,473 to frame 4,477 actually brings the load
forward by 11 frames. The [Lean theorem `second_deadline`](Second.lean)
accounts for both clocks. It checks the whole range of later arrivals,
including every health and fraction value in the ordinary bonus model.

## The second hit leaves 855 movement updates

This floor runs to the right. After frame 3,607, Thomas stands at
x = 751 px with a walking fraction of 96/256 px. The exit needs a step
past x = 1,712 px. Give him open passage and credit the entire fraction.

1. The remaining distance is (1,713 − 751) × 256 − 96 = 246,176 units.
   One unit is 1/256 px.
2. The [movement limit](../Route.lean) is 288 units per frame.
   In 854 frames Thomas can cover at most 245,952 units. He needs 855 frames.
3. Frame 3,607 plus 855 frames gives frame 4,462, one frame too late.
   [`second_prefix`](Second.lean) proves the resulting floor load cannot
   beat frame 5,898 under these assumptions.

To check whether a different input can avoid this state, keep the recording
through frame 3,604. Test all 36 legal button masks independently on frames
3,605, 3,606 and 3,607. All 46,656 leaves had x = 751 px, fraction 96 and
12 health points. The actions differed. Only position and fraction enter
the proof. These are measurements from the emulator.

## Start the next search before the lost movement

We also tried four earlier windows independently. Each row starts again
from the same recording. The last column gives the smallest remaining-time
bound among all 46,656 choices at the end of that window. The game can
still block a step or miss an attack.

| Three edited frames | Movie rows advanced | Earliest stairs allowed by movement |
| --- | ---: | --- |
| Frame 3,086 through frame 3,088 | 51,073 rows | Frame 4,453 |
| Frame 3,210 through frame 3,212 | 51,197 rows | Frame 4,456 |
| Frame 3,481 through frame 3,483 | 51,468 rows | Frame 4,458 |
| Frame 3,571 through frame 3,573 | 51,558 rows | Frame 4,459 |
| Frame 3,605 through frame 3,607 | 51,592 rows | Frame 4,462 |

The experiment leaves routes that change earlier inputs open. It also
leaves unusual displacements, transitions outside the ordinary bonus rules
and gains on later floors open. A tied floor 3 load can carry different
state into the next fight.

## Reproduce the measurements

Use the [two-frame turn recording and US image](../Tools.md).
The [grid search](../Tools.md#combine-button-changes-on-several-frames)
shares the common input prefix. Each command below runs without a deadline.
We used the [fast NES engine](https://github.com/alkemdotdev/lemurs/pull/96)
for these five grids. The checked-in command uses this branch’s NES engine.
Both engines returned identical observations on the separate deadline
and eight-trial control grids in the [search guide](../Tools.md).

```sh
cargo build --release --locked -p lemurs-nes-kungfu-search --bin search
for first in 3086 3210 3481 3571 3605; do
  target/release/search "$ROM" "$MOVIE" grid "$((first+2))" \
    "${first}:all" "$((first+1)):all" "$((first+2)):all" |
    awk -F, 'NR > 1 {n[$12]++} END {for (f in n) print f, n[f]}' | sort -n
done
lake build Lemurs.NES.Games.KungFu.Route.Second
```

Column 12 gives the earliest stair frame. The last command in the loop
prints a single pair, frame 4,462 for all 46,656 trials.
