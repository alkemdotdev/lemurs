# Kung Fu · An ordinary Game A route needs at least 12,418 frames in the movement model

**TL;DR** Allowing Thomas to move freely through every fight gives a lower bound of 3:26.626, 220 frames below the earlier 3:30.287 clear.

Count from the first picture without READY to the first picture without
enemies at the exit after Mr. X. The [earlier three-way tie](../README.md)
took 12,638 frames. The [3:29.372 clear](../Search.md#turn-right-in-the-floor-3-jump)
takes knife hits at both the first and third stairs. Those entries fall
outside the ordinary bonus model.
The [rules and recording identities](../Baseline.md)
cover NTSC Game A from power-on, one player and the first rescue.
The bound does not show that Thomas can survive at that speed.

[The Wizard and Mr. X add at least 50 frames on one class of routes](Fights.md).
The same analysis shows how to rule out movement schedules that cannot
reach 3:30.000 under the ordinary bonus rules.

## Follow the player, enemies and clocks separately

| State | Transition | Evidence and limit |
| --- | --- | --- |
| Thomas’s position | Each permitted step moves 1 px and adds 32 to the fraction. A carry adds another pixel. | [NES addition and the six actor slots](../Physics/Walk.lean). The limit also allows stops and reversals. |
| Jump and attack | The pose and button latch decide whether a held button starts a new attack. | [Jump model](../Physics/Jump.lean). A hit, grab or freeze can interrupt it. |
| Boss | A health change from at most 48 to at least 240 during play marks a knockout in these traces. | The [observer](../crates/search/src/bin/route.rs) records stairs even when it sees no knockout. The [exit test](../Physics/Progress.lean) does not check boss health. |
| Timer | Start at 2,000 with 4 units of credit. Add 4 per frame. Each 13 units of credit consume 1 timer unit. | [Clock.tick](../Route.lean) predicts the displayed digits. The credit is a model variable. |
| Stairs | Start with 9 frames to the next update. Count down to 0, then restart at 10. | The [bonus](../Model.lean) uses the health, timer and **stair** fraction at entry. The walking fraction belongs to Thomas. |
| Next floor | On floors 1 through 4, finish the bonus, load the next floor and wait 159 frames for READY to disappear. | On floor 5 the exit clears 2 frames after the stairs. [Timing](../Timing.lean) grades the pictures. The rescue confirms the finish. |

[Route.lean](../Route.lean) mirrors rightward floors with `1792 − x`.
Thomas starts at x = 1,663 px in these coordinates and attempts to move
past x = 80 px. His remaining distance in 256ths of a pixel is
`256 × (x − 79) − walking fraction`. One step reduces it by at most 288.
The initial fraction of 64 leaves 405,440 units, which need 1,408 frames.

`speed_limit` derives that inequality from the processor model.
`Crosses` allows **any** step within the limit. At the final step Thomas
only has to be within reach of the exit. `admissible` proves the rounded-up
distance bound by induction. `load_minimum` combines both clocks with the
bonus. It bounds the sum because a later arrival can shorten the bonus.
`five_floors` assumes five such crossings and the ordinary transitions.

| READY to next READY or visible finish | Model minimum | 3:30.287 run | Difference |
| --- | ---: | ---: | ---: |
| Floor 1 | 2,502 frames | 2,557 frames | 55 frames |
| Floor 2 | 3,002 frames | 3,013 frames | 11 frames |
| Floor 3 | 2,502 frames | 2,546 frames | 44 frames |
| Floor 4 | 3,002 frames | 3,057 frames | 55 frames |
| Floor 5 | 1,410 frames | 1,465 frames | 55 frames |

[Survey.lean](Survey.lean) takes the minimum of each column of floor times
across the eligible [runs](../runs.json) and [splits](../splits.json).
Of 26 eligible runs, only the 3:29.372 clear matches every measured
minimum. Against the table above, it saves 11 frames on floor 1 and
44 frames on floor 3. The latter takes 2,502 frames, equal to the
ordinary model minimum despite the unusual hit.
Splicing inputs can change those durations.

## Test the assumptions before scoring a run

Run these checks from the repository root without a cartridge.

```sh
cargo lemurs check nes/kungfu
echo '{"version":1,"check":"route"}' | lake exe kungfu-model
lake env lean --run infra/ProofAudit.lean
```

For the private test, set `ROM` to the [cartridge](../cartridge.json) and
`MOVIES` to a directory containing one original BK2, FM2 or P1 stream per
eligible run. Use the IDs from `runs.json` as file stems. Give each run
a fresh process. Keep reports under an unused local directory.

```sh
cargo build --release --locked -p lemurs-nes-kungfu-search --bin route
mkdir -p .local
out=$(mktemp -d .local/routes.XXXXXX)
for movie in "$MOVIES"/*; do
  name=$(basename "$movie")
  target/release/route "$ROM" "$movie" > "$out/${name%.*}.json" || exit 1
done
lake env lean --run Lemurs/NES/Games/KungFu/Route/Check.lean "$out"
```

The Rust observer samples every completed movie frame from Start through
1,200 neutral frames after the input ends. BK2 and P1 streams start after
2 neutral pictures. FM2 starts on picture 1. The observer keeps unusual
transitions and reports the first failed check of each kind through the
first rescue. [Check.lean](Check.lean) then compares the input digest,
clock, event order, health and predictions with each graded run.

Across 26 recordings both clocks matched on 191,168 frames.
All 191,038 steps met the distance test. The model predicted all 98
ordinary loads. Six other entries left a health byte of 255. The
[grounded hit](../Search.md) delayed the next load, while the five
airborne hits brought it forward. The rescue mode preceded the
visible message by 6 frames on every run.

## Use the right deadline for the search

The earlier 3:30.287 opening puts floor 3 READY on frame 6,057. A finish below
3:30.000 allows at most 12,620 elapsed frames. On the clock starting at
frame 487 that means a visible exit by frame 13,107.

| Time from floor 4 load to finish | Latest floor 3 stairs in the model |
| --- | ---: |
| 4,681 frames · shortest measured, 22 runs | frame 7,507 |
| 4,674 frames · assume a 7-frame gain | frame 7,518 |
| 4,571 frames · movement bound for floors 4 and 5 | frame 7,617 |

`third_floor_cut` proves the first cutoff under the stated assumptions.
`last_window` requires at most 1 health point and a stair fraction of at
least 128 on frames 7,497 through 7,507. `third_stairs_free_tail` gives
the looser deadline when searching floors 4 and 5 as well.
[Repeat the targeted search](../Tools.md#test-the-giant-approach).

The next proof needs to connect the reachable NES states to these rules.
First check the writes that change the floor number and the events that
allow a stair attempt while the boss is present. A post-frame sample can
miss two changes in the same frame. Requiring the usual floor order in
the grader cannot establish that the game enforces it.
