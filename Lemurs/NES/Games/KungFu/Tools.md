# Kung Fu · Search the turn after the staff fight

**TL;DR** Pressing Right 1 frame later in Skim delays the first stairs by 1 frame and still ties the 12,638-frame finish.

## Try all 36 inputs

From the repository root, set `ROM` to the [NTSC cartridge](cartridge.json)
and `SKIM` to the private Skim BK2. Use a fresh directory under `.local/`.
Rows count completed quickerNES frames from 1, including lag.

```sh
cargo build --locked --release -p lemurs-nes-kungfu-search --bin search
mkdir -p .local/turn
target/release/search "$ROM" "$SKIM" buttons 1799 2900
target/release/search "$ROM" "$SKIM" buttons 1799 2900 --save 1 .local/turn/Tap.pads
target/release/search "$ROM" "$SKIM" staff --save 103 .local/turn/LateTurn.pads
for name in Tap LateTurn; do
  cargo lemurs replay nes/kungfu --rom "$ROM" --movie ".local/turn/$name.pads" --engine native
done
```

Try changing just frame 1,799. Thomas loses a life on frame 2,202 with
25 inputs and on frame 2,224 with 9 more. The other two reach floor 2
together. Changing the timing of the turn gives a third way through.

| Input after the fight | First stairs | Floor 2 loads | Visible exit |
| --- | ---: | ---: | ---: |
| Skim · Right on frames 1,799 and 1,800 | frame 1,969 | frame 2,885 | frame 13,125 |
| Tap · Release Left on frame 1,799, press Right on frame 1,800 | frame 1,970 | frame 2,885 | frame 13,125 |
| LateTurn · Hold Left on frames 1,799 and 1,800, then Right on frames 1,842 through 1,845 | frame 1,969 | frame 2,885 | frame 13,125 |

The neutral edit enters the stairs at phase 0 instead of phase 1.
[Adding phase to entry](Model.lean) gives frame 1,970 in both cases.
Two fresh QuickNES replays per edit, Lemurs native with video and Lemurs
batched with selected scanlines agreed on both events. The exit on frame
13,125 minus the first blank READY picture on frame 487 gives **3:30.287**.
The rescue follows on frame 13,865.

## Repeat a search

The [searcher](crates/search/src/bin/search.rs) boots the batched NTSC
console, advances 2 neutral pictures, then reads a quickerNES BK2 or raw
P1 `.pads` stream. It clones the complete machine before the edit window.
Every branch starts there. It never merges states or ranks a finish.

| Mode | Inputs to test |
| --- | --- |
| `buttons FRAME THROUGH` | Replace one row with each legal D-pad and A/B combination. |
| `pulse FIRST LAST THROUGH COUNT SEED` | Try up to 100,000 seeded edits. Hold one legal input for 1 to 16 frames within the inclusive window. Keep repeats. |
| `staff` | On frames 1,799 and 1,800 try Left twice, Right then Left, or Right twice. Combine each with 64 starts, 5 durations and [13 masks](crates/search/src/bin/search/schedules.rs). Stop at stairs, a recovery counter above 1 (`$23`) or frame 1,990. |
| `knife` | Release Left once in Lapis, then hold Left to the stairs. Release until the next load or frame 8,600. A saved branch rejoins the original input after the corresponding load. |

Trial 0 always keeps the original recording. Use `--trials FIRST_ID LAST_ID`
for a contiguous batch or `--save ID NEW.pads` for one edit. Keep the seed
movie, command and CSV together. A life loss ends a branch. The two general
modes run through `THROUGH` with neutral input after the last movie row.

The CSV gives the first stairs, next load, life loss and last frame.
Zero in an event column means the event was absent. Read health, phase,
actor fraction, leftward X in eighths of a pixel, timer and the thrower
slot at stair entry or, on a miss, at the last frame. After death these
bytes can hold other values.

```sh
target/release/search "$ROM" "$SKIM" pulse 1799 1800 1990 8 42
target/release/search "$ROM" "$LAPIS" knife --trials 3016 3018
```

Set `LAPIS` to the private Lapis BK2. The second command repeats waits
of 16 frames, 17 frames and 18 frames starting on frame 7,510.
Trial 3,017 reproduces Ghost, including the health byte of 255 and floor 4
on frame 8,521. The full [4,009-case study](Search.md) comes from the
prototype. We checked these three waits and the control in Lemurs.

## Join two runs at a floor load

Set `RELAY` to the private Relay BK2. Keep Skim through the floor 2 load,
then take the rest of Relay. The searcher replays each opening to locate
the load and copies only the controller input after it.

```sh
target/release/search "$ROM" "$SKIM" splice 2 "$RELAY" .local/turn/join.pads
cargo lemurs replay nes/kungfu --rom "$ROM" --movie .local/turn/join.pads
```

Skim loads on frame 2,885 and Relay on frame 2,896. Join Skim’s first
2,885 rows to Relay starting at row 2,897. All 13,091 bytes match Skim.
For other joins, specify floor 2, 3, 4 or 5. The earlier inputs can change
the state at the join, so replay the new stream from power-on.

## Reproduce the last two-pixel step

Cross uses Skim through frame 13,009. Hold Right on frames 13,010 through
13,016 and Left from frame 13,017 through frame 13,103. Press Up on
frame 13,104, then release everything. On frame 13,136 Thomas is at
x = 81 px with a fraction of 224. In one update he reaches x = 80 px
and attempts another pixel. Both the stairs and the crossing occur on
frame 13,137. Requiring x = 80 px on the previous frame rejected this run.

Cross clears the exit on frame 13,139 and shows the rescue on frame 13,876.
It loses 14 frames to Skim at the finish but only 11 frames at the rescue.
The [timing tests](TimingTests.lean) check both ways to cross the boundary.
