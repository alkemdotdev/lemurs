# Kung Fu · The Wizard and Mr. X add at least 50 frames on this route

**TL;DR** Four low punches against the Wizard and a specific sequence of stops against Mr. X raise the ordinary route minimum from 12,418 frames to 12,468 frames.

| Frame 9,860 · Second punch | Frame 9,871 · Jump cut short | Frame 9,893 · Wizard falling |
| --- | --- | --- |
| ![Thomas crouches and punches the Wizard](../frames/still-9860.webp) | ![Thomas is still airborne beside the Wizard on the landing update](../frames/still-9871.webp) | ![The Wizard falls away from Thomas](../frames/still-9893.webp) |

Watch the red window frame above the Wizard. From frame 9,840 through frame
9,901 Thomas’s world position stays at **x = 1,506 px**. His walking fraction
stays at 64. Thomas lands four punches, jumps and takes a hit without advancing
for 62 frames. The pictures can lag the [collision checks](../Decomp/Boss.md).
Frame numbers refer to completed input rows in the [3:30.287 run](../README.md).

[Lean proves at least 42 stopped walks](Wizard.lean#L156) under the punch rules
below. The bonus clock turns those stops and the opening stall into
**33 extra frames** on floor 4. On floor 5 a separate argument accounts
for **17 extra frames**.

| From READY disappearing to the next READY disappearing or the exit | Free passage | With the specified fights | Recorded |
| --- | ---: | ---: | ---: |
| Floors 1 through 3 combined | 8,006 frames | 8,006 frames | 8,116 frames |
| Floor 4 · Wizard | 3,002 frames | 3,035 frames | 3,057 frames |
| Floor 5 · Mr. X | 1,410 frames | 1,427 frames | 1,465 frames |
| First clear | 12,418 frames | 12,468 frames | 12,638 frames |

[Read the theorem and its assumptions](Fights.lean#L81). The model grants
free passage through the first three floors. It assumes normal speed,
five crossings, ordinary bonuses and the usual exit pictures. Skipping a
boss, avoiding a hit or changing the order of events can take a run outside
the fight assumptions. The **170 frames** between this bound and the
recording are an open question.

## The Wizard needs four separate punches

At each hit Thomas stands at screen x = 128 px and the Wizard at
x = 144 px. The Wizard only takes
damage from the low punch. Each one removes 13 health points. A repeated
contact with a spent punch cannot remove another 13 points.

| Update | Wizard’s health after the update |
| --- | ---: |
| Before the first punch | 48 points |
| Frame 9,844 · First punch | 35 points |
| Frame 9,845 · Regeneration | 36 points |
| Frame 9,860 · Second punch | 23 points |
| Frame 9,878 · Third punch | 10 points |
| Frame 9,888 · Fourth punch | −3 points |

Zero health survives. If he had regained 4 points instead of 1 point,
four punches would leave him standing.

The [attack model](Wizard.lean) assumes the usual attack timers, no
unrelated writes to the Wizard’s health and a return to walking after
the fight. Start with the fastest schedule the model allows. Spend 4 updates setting up the punch. Count 7 active
updates per punch, 2 updates between each pair and 4 updates to finish
and request movement. That makes 42 stopped walks. We even allow a jump
that lands on the launch update. Exclude that and the minimum becomes
[43 stopped walks](Wizard.lean#L208).

A hit can cancel an attack early. To cover those paths, the proof assigns
each animation state a credit for time already spent. A successful punch
uses 9 credits. An early hit can put Thomas in debt, but the hit timer
keeps him still while he pays it back. [Every transition](Wizard.lean#L129)
preserves the inequality. Four hits and the last 6 credits therefore
require at least `4 × 9 + 6 = 42` stopped walks. The proof permits extra
movement between sequences and ignores enemy timing. A [second witness](Wizard.lean#L232)
follows the 62 stopped updates in the recording.

### Two punches can land 8 frames apart

In a second replay Thomas hits the Wizard on frames 9,880 and 9,888.
The two punches become active on frames 9,879 and 9,888. The first
connects on its second active update and the second connects immediately.
The hits are one frame closer together than the starts. Multiplying a
minimum time *between hits* by the number of punches would hide this
distinction. [Lean checks this sequence](Wizard.lean#L256) with hits on stops 41
and 49. The replay spends 71 frames standing still, reaches the
stairs on frame 10,094 and loads floor 5 on frame 11,512.

To repeat the test on the same input, replace these rows and leave the
other rows unchanged until frame 9,876. Hold Right from frame 9,877
through frame 10,094. Use a neutral second controller.

| Frame | Replacement |
| --- | --- |
| 9,784 | Right + Up |
| 9,789 and 9,812 | Right |
| 9,871 through 9,876 | Release all, Down + A, release all, Down, release all, Down + A |

### The first stopped walk changes the bonus

The floor starts with an empty saved direction. The walk check runs
before the first new direction can take effect. Add that one distinct
stop to the fight minimum. At full speed Thomas needs 1,408 frames,
so the earliest stairs are 1,451 frames after READY. The previous
11-frame update falls on frame 1,450 of that interval. Without the opening stop the minimum would be 3,024 frames.
With it the minimum becomes 3,035 frames. This is why
the first stop matters even with no enemies in sight.

## Mr. X can stop Thomas after the first hit

The fifth floor has no health bonus. Each forced stop costs a full frame.
[The proof](Fights.lean) uses four disjoint intervals.

| Interval in the 3:30.287 run | Required condition | Minimum lost progress |
| --- | --- | ---: |
| Frame 11,661 | Empty walk and the initial READY redraw | 1 step |
| Frames 12,908 through 12,915 | Mr. X holds his ground for 8 walk checks after the first hit | 4 steps |
| Frames 12,933 through 12,942 | A grounded counter clears the walk and locks input | 10 steps |
| Frames 12,977 and 12,978 | Thomas lands after the knockout with an empty walk and a changed action | 2 steps |

On frame 12,907 Thomas stands at x = 285 px with a fraction of 96.
Mr. X stands at x = 263 px. He blocks leftward movement from 18 px
away. That leaves `(22 − 18) × 256 − 96 = 928` units of room, where
256 units equal 1 px.

Thomas can cross the stop line by at most 287 units on his last legal
step. Even with turns to set up another carry, over 8 updates his
progress must have the form `288 × moving steps − 512 × backward pixels`.
The largest possible value at or below 1,215 units is 1,152 units.
That is exactly 4 full steps. [The proof permits reversals](MrX.lean#L111).
Change the fraction from 96 to 64 and a [control sequence](MrX.lean#L148)
can advance 1,216 units in this relaxed movement model.

### The counter is already forced by frame 12,929 in this replay

Keep the original inputs through frame 12,929. On each of the next
3 frames choose any of 9 D-pad positions and any combination of A
and B. [The search](../crates/search/src/bin/mrx_counter.rs) checks
all 46,656 triples, including the original 3 frames of Left.

All triples match on the 13 checked fields on frame 12,932. Thomas is
at x = 274 px with a fraction of 160. He loses 12 health points and the
hit timer reads 10. His next walk request is empty. A different field
could still vary across branches, so the search keeps them separate.

A clear below 3:30.000 needs a visible exit by frame 13,107 on this
clock. At full speed Thomas needs 173 more walking updates and 2 pictures
to clear the exit. That lands on the deadline exactly. The [10 locked
updates](MrX.lean#L202) push the earliest exit to frame 13,117, assuming
the recovery runs normally. A search that keeps this opening should
change a row on or before frame 12,929.

One of the 23 runs avoids the grounded counter entirely. It loses
8 steps during the first reaction and finishes floor 5 in 1,468 frames.
That run illustrates why the counter is a hypothesis.

### The last landing leaves no room to improve

On frame 12,976 Thomas lands at x = 242 px with a fraction of 32.
After the two forced stops, he needs 145 moving updates. The [earliest
stairs](Freeze.lean#L114) are on frame 13,123. The replay gets there
exactly. The exit clears on frame 13,125.

To go below 3:30.000 with the same start and landing position, land by
frame 12,958. To keep the landing on frame 12,976, get to x = 222 px
with a fraction of at least 32, or farther left. At x = 222 px a
fraction of 31 [misses by one update](Freeze.lean#L180).

Thomas jumps again and lands **on the stairs** on frame 13,123.
Charging two more stops would count walking updates he never needs.

## Recover at least 4,768 units to break 3:30.000

This test works without either fight assumption. Measure each update
before the final stair clamp. A stopped update costs 288 units. Walking
backward by 1 px costs 512 units, because the fraction keeps advancing
in either direction. A forward step that carries into a second pixel
still gains exactly 288 units. [Lean derives those costs](Loss.lean#L15)
from the walk routine.

| Floor | Stopped updates | Backward travel | Total lost | Best possible split at that loss |
| --- | ---: | ---: | ---: | ---: |
| 1 | 60 frames | 8 px | 21,376 units | 2,557 frames |
| 2 | 29 frames | 0 px | 8,352 units | 3,013 frames |
| 3 | 50 frames | 8 px | 18,496 units | 2,546 frames |
| 4 | 74 frames | 0 px | 21,312 units | 3,057 frames |
| 5 | 55 frames | 0 px | 15,840 units | 1,465 frames |

On each floor, add the loss to the 405,440 units to the exit, divide by
288 and round up. Every route that respects the [movement bound](Loss.lean#L50)
needs at least that many frames. On the first four floors, give Thomas
the cheapest health tally and the favorable stair fraction. Waiting
within one update group can shorten the bonus. [Use the last frame in
the earliest group](Loss.lean#L77) to cover that case.

All five minima match the recorded splits. Keeping those movement costs
leaves no bonus time to save. A clear below 3:30.000 needs 18 fewer frames.
Reducing the floor 4 loss by 2,816 units buys the first 11 frames in the
relaxed calculation. Another 1,952 units on floor 5 buys 7 more frames.
[Lean proves no cheaper allocation works](Recovery.lean#L53), counting
only reductions on each floor. A delay added elsewhere might disappear
in the rounding. We have no input that realizes this allocation.

Try it from the repository root. Change 18,496 to 18,497 in the fourth
argument to miss the faster floor 4 update by one unit.

```sh
lake build Lemurs.NES.Games.KungFu.Route.CheckLoss
test_file=Lemurs/NES/Games/KungFu/Route/CheckLoss.lean
lake env lean --run "$test_file" --units 21376 8352 18496 18496 13888
```

The first result is 12,620 frames. The one-unit change gives 12,631 frames.

## Check the measurements

We compared 22 archived QuickNES RAM traces against their pinned digests
and replayed the 1358M recording with Lemurs. Across 115 crossings the
[observer](../crates/search/src/bin/fight_cost.rs) classified 168,820 updates
before the clamp. All 115 starts and 1,047 landings with room for two
more walk checks met the stop conditions. All 114 ordinary splits met
the bound and 98 matched it exactly. The [lethal hit at the stairs](../Search.md)
left the health byte at 255. We excluded that bonus.

For a new comparison, set `ROM` and `MOVIES` as in the
[route check](README.md#test-the-assumptions-before-scoring-a-run).
Use the original recordings with the same filenames.

```sh
cargo build --release --locked -p lemurs-nes-kungfu-search --bin fight_cost
mkdir -p .local
out=$(mktemp -d .local/fights.XXXXXX)
for movie in "$MOVIES"/*; do
  name=$(basename "$movie")
  target/release/fight_cost "$ROM" "$movie" > "$out/${name%.*}.json" || exit 1
done
lake env lean --run Lemurs/NES/Games/KungFu/Route/CheckLoss.lean "$out"
```

To repeat the counter search, set `MOVIE` to the [3:30.287 recording](../splits.json)
whose controller bytes have SHA-256 starting with `24e620e4`. Use the
same US cartridge and two neutral startup pictures.

```sh
cargo run --release --locked -p lemurs-nes-kungfu-search --bin mrx_counter -- "$ROM" "$MOVIE"
```

For a pinned post-frame trace, use `fight_cost --trace FILE.ram` in place
of the replay command. Keep all traces and recordings local. The checker
reviews the recorded splits. Only a new graded replay can establish a gain.
