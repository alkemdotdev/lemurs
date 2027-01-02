# Kung Fu · Predict the next floor without playing the bonus

**TL;DR** Calculating ordinary stair times reduced 180 trials from 129,268 emulated branch frames to 26,414 frames while keeping all 91 load times and all 89 life losses.

On floor 2, change the input on frame 4,479. All 36 legal choices in
our test led to ordinary stairs. Running each branch to the next load
took 51,120 frames. The [search](crates/search/src/bin/stairs.rs)
now plays the original through the load and ends the other branches at
the stairs. That takes 1,525 frames plus the same shared start.

## Choose the result you need

Each run starts on the US NTSC cartridge, supplies two neutral pictures
and counts completed controller rows from 1. Change one row during play
on floors 1 through 4. Keep the recorded controls afterward. After the
last row the pad is neutral. The unchanged recording is always trial 0.

| Mode | What the search does | What to read |
| --- | --- | --- |
| `replay` | Run each branch until the next load, a life loss or the requested limit. | `load` and `loss` are observations. |
| `verify` | Predict ordinary loads, then keep running. Fail on a disagreement or a missing predicted load. | A `verified` row matched the replay. |
| `forecast` | Replay the control for calibration. Stop other eligible branches at the stairs. | `forecast` is a prediction. The observed `load` stays empty until measured. |

All modes keep trial order. Blank fields mean missing evidence. A row
marked `unresolved` ran out of time. The `through` column names the
last emulated row. An unexpected floor change is an error.

The forecast returns a time **only**. It cannot resume the NES, predict
the next floor’s random state or award a finish. A lost life ends the
trial. For any promising input, replay from power-on with the [visible
finish check](README.md). Use `replay` when investigating unusual exits.

## The bonus rounds twice on the same clock

The [Rust rule](crates/search/src/bin/stairs/clock.rs) implements
[Bonus.events](Model.lean). On the transition from play to the stairs,
keep the floor, phase, health, timer and stair actor’s fraction at
`$049D`. Thomas’s walking fraction at `$049E` can differ.

1. Start from the update due at entry or the next one after it.
2. Count half-pixel steps until the actor reaches the edge. A fraction of
   128 or more advances the first carry by 1 frame.
3. Round the bonus start up to the next 11-frame update. Count two
   frames per health point, with one pair even at zero. Count the timer.
4. Round again on the **same** 11-frame grid. Add the load delay and,
   on even floors, the 500-frame intermission.

These equations skip the intervening CPU and display work. They assume
ordinary uninterrupted transitions. The guard checks the play mode, floor,
exit coordinate, defeated boss byte, update phase, health and decimal
digits. An unusual state or a forecast beyond the requested limit keeps
running in the emulator. Passing these checks cannot prove future behavior.

The knife on frame 7,568 knocks Thomas to x = 84 px and leaves a health
byte of 255. The guard rejects it. The emulator observes floor 4 loading
on frame 8,521. This is a useful control against accepting a routine
forecast for a [lethal contact](Decomp/Knife.md).

## Repeat all 180 trials

Use the [pinned inputs](splits.json) for the 3:30.287 run (`MOVIE`,
`Skim`) and lethal hit (`KNIFE`, `Ghost`). Keep the image and input
files local. Run from the Lemurs root.

```sh
cargo nextest run --locked -p lemurs-nes-kungfu-search --bin stairs
cargo build --release --locked -p lemurs-nes-kungfu-search --bin stairs
for mode in verify forecast replay; do
  target/release/stairs "$ROM" "$MOVIE" 1967 3200 "$mode"
  target/release/stairs "$ROM" "$MOVIE" 4479 6200 "$mode"
  target/release/stairs "$ROM" "$MOVIE" 7527 9000 "$mode"
  target/release/stairs "$ROM" "$MOVIE" 10083 11700 "$mode"
  target/release/stairs "$ROM" "$KNIFE" 7567 9200 "$mode"
done
```

| Edit row | Verified loads | Other loads | Life losses | Replay | Forecast |
| --- | ---: | ---: | ---: | ---: | ---: |
| Frame 1,967 | 14 | 0 | 22 | 18,058 frames | 6,151 frames |
| Frame 4,479 | 36 | 0 | 0 | 51,120 frames | 1,525 frames |
| Frame 7,527 | 14 | 0 | 22 | 17,791 frames | 5,886 frames |
| Frame 10,083 | 14 | 0 | 22 | 25,542 frames | 7,135 frames |
| Frame 7,567 | 12 | 1 | 23 | 16,757 frames | 5,717 frames |

The counts exclude 31,628 shared prefix frames per five-command pass,
including the neutral pictures. Adding those frames gives 160,896 frames
for replay and 58,042 frames for forecast. One worker ran the three modes
on the fast engine at `6ef81cb`. Two passes in opposite order produced
identical rows for each mode. The previous engine at `4cc5f50` reproduced
all forecast rows. The test suite also checks the 116 distinct ordinary
observations in [bonus.csv](bonus.csv), which cover 598 entries.
