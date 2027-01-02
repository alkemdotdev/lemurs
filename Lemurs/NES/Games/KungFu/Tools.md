# Kung Fu · Test three ways past the first knife thrower

**TL;DR** Pressing Right 1 frame later after the staff fight delays stair entry by 1 frame but ties the 12,638-frame finish.

## Try all 36 inputs

From the repository root, set `ROM` to the [NTSC cartridge](cartridge.json)
and `MOVIE` to the private BK2 with the two-frame turn. Its
[SHA-256](runs.json) begins with `409f18d4785b`. Use a fresh directory
under `.local/`. Rows count completed quickerNES frames from 1, including lag.

```sh
cargo build --locked --release -p lemurs-nes-kungfu-search --bin search
mkdir -p .local/turn
target/release/search "$ROM" "$MOVIE" buttons 1799 2900
target/release/search "$ROM" "$MOVIE" buttons 1799 2900 --save 1 .local/turn/one-frame.pads
target/release/search "$ROM" "$MOVIE" staff --save 103 .local/turn/four-frames.pads
for name in one-frame four-frames; do
  cargo lemurs replay nes/kungfu --rom "$ROM" --movie ".local/turn/$name.pads" --engine native
done
```

Change only frame 1,799. Thomas loses a life on frame 2,202 with
25 inputs and on frame 2,224 with 9 more. The other two reach floor 2
together. Changing the timing of the turn gives a third way through.

| Input after the fight | First stairs | Floor 2 loads | Visible exit |
| --- | ---: | ---: | ---: |
| Hold Right on frames 1,799 and 1,800 | frame 1,969 | frame 2,885 | frame 13,125 |
| Release Left on frame 1,799, then press Right on frame 1,800 | frame 1,970 | frame 2,885 | frame 13,125 |
| Hold Left on frames 1,799 and 1,800, then Right on frames 1,842 through 1,845 | frame 1,969 | frame 2,885 | frame 13,125 |

Turning for 1 frame instead of 2 removes a 1-frame wait on the stairs.
The [next stair update](Model.lean) falls on frame 1,970 in both runs.
Two fresh QuickNES replays per edit, Lemurs native with video and Lemurs
event-driven with selected scanlines agreed on both events. The exit on frame
13,125 minus the first blank READY picture on frame 487 gives **3:30.287**.
The rescue follows on frame 13,865.

## Repeat a search

The [searcher](crates/search/src/bin/search.rs) boots the event-driven NTSC
console, advances 2 neutral pictures, then reads a quickerNES BK2 or raw
P1 `.pads` stream. It clones the complete machine before the edit window.
Every branch starts there. It never merges states or ranks a finish.

| Mode | Inputs to test |
| --- | --- |
| `buttons FRAME THROUGH` | Replace one row with each legal D-pad and A/B combination. |
| `pulse FIRST LAST THROUGH COUNT SEED` | Try up to 100,000 seeded edits. Hold one legal input for 1 to 16 frames within the inclusive window. Keep repeats. |
| `staff` | On frames 1,799 and 1,800 try Left twice, Right then Left, or Right twice. Combine each with 64 starts, 5 durations and [13 masks](crates/search/src/bin/search/schedules.rs). Stop at stairs, a recovery counter above 1 (`$23`) or frame 1,990. |
| `knife` | Release Left once after the knife hit on floor 3, then hold Left to the stairs. Release until the next load or frame 8,600. A saved branch rejoins the original input after the corresponding load. |

Trial 0 always keeps the original recording. Use `--trials FIRST_ID LAST_ID`
for a contiguous batch or `--save ID NEW.pads` for one edit. Keep the seed
movie, command and CSV together. A life loss ends a branch. The two general
modes run through `THROUGH` with neutral input after the last movie row.

The CSV gives the first stairs, next load, life loss and last frame.
Zero in an event column means the event was absent. Read health, phase,
actor fraction, leftward X in eighths of a pixel, timer and the thrower
slot at stair entry or, on a miss, at the last frame. After death these
bytes can hold other values.

For the knife test, set `BASELINE` to the private BK2 where a knife hits
Thomas on frame 7,384. Its [SHA-256](runs.json) begins with `b316795c9c8d`.

```sh
target/release/search "$ROM" "$MOVIE" pulse 1799 1800 1990 8 42
target/release/search "$ROM" "$BASELINE" knife --trials 3016 3018
```

The second command repeats waits of 16 frames, 17 frames and 18 frames
starting on frame 7,510. In trial 3,017 the next knife hits just as Thomas
enters the stairs. The health byte reads 255 and floor 4 loads on frame
8,521. We repeated these three waits and the unchanged input from the
[4,009-case study](Search.md) in Lemurs.

## Join two runs at a floor load

Set `REPLAY` to the private 3:30.470 BK2 with a [SHA-256](runs.json)
starting with `100cef6bbd0f`. Keep the two-frame turn through the floor 2
load, then take the rest of the slower run. The searcher replays each
opening to locate the load and copies only the controller input after it.

```sh
target/release/search "$ROM" "$MOVIE" splice 2 "$REPLAY" .local/turn/join.pads
cargo lemurs replay nes/kungfu --rom "$ROM" --movie .local/turn/join.pads
```

Floor 2 loads on frame 2,885 in the faster run and frame 2,896 in the
slower one. Join the first 2,885 rows of the faster run to the slower
run starting at row 2,897. All 13,091 input bytes match the faster run.
For other joins, specify floor 2, 3, 4 or 5. The earlier inputs can change
the state at the join, so replay the new stream from power-on.

## Reproduce the last two-pixel step

Keep the original inputs through frame 13,009. Hold Right from frame
13,010 through frame 13,016 and Left from frame 13,017 through frame 13,103. Press Up on
frame 13,104, then release everything. On frame 13,136 Thomas is at
x = 81 px with a fraction of 224. In one update he reaches x = 80 px
and attempts another pixel. Both the stairs and the crossing occur on
frame 13,137. Requiring x = 80 px on the previous frame rejected this run.

The edited run clears the exit on frame 13,139 and shows the rescue on
frame 13,876. It loses 14 frames at the finish but only 11 frames at the
rescue compared with the original.
The [timing tests](TimingTests.lean) check both ways to cross the boundary.
