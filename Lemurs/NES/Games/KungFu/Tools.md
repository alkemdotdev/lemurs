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
| `approach FRAME AT DEADLINE THROUGH` | Try the same inputs on floor 3. After frame `AT`, stop edits that cannot reach the stairs by `DEADLINE` under the walking speed limit. |
| `pulse FIRST LAST THROUGH COUNT SEED` | Try up to 100,000 seeded edits. Hold one legal input for 1 to 16 frames within the inclusive window. Keep repeats. |
| `staff` | On frames 1,799 and 1,800 try Left twice, Right then Left, or Right twice. Combine each with 64 starts, 5 durations and [13 masks](crates/search/src/bin/search/schedules.rs). Stop at stairs, a recovery counter above 1 (`$23`) or frame 1,990. |
| `knife` | Release Left once after the knife hit on floor 3, then hold Left to the stairs. Release until the next load or frame 8,600. A saved branch rejoins the original input after the corresponding load. |

Trial 0 always keeps the original recording. Use `--trials FIRST_ID LAST_ID`
for a contiguous batch or `--save ID NEW.pads` for one edit. Keep the seed
movie, command and CSV together. A life loss ends a branch. The two general
modes run through `THROUGH` with neutral input after the last movie row.

For the single-edit modes, the CSV gives the first stairs, next load, life loss and last frame.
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

## Combine button changes on several frames

Pick the frames that could change the route. On each frame, give a list
of controller masks or use `all` for the 36 legal inputs. The
[grid search](crates/search/src/bin/search/grid.rs) always tries the
original input first. It branches from the complete NES state immediately
before each choice. It never combines two states because their positions
or RAM match.

On floor 2, change the last recovery frame, the turn and the kick.
In the smaller test choose neutral instead of Right on frame 3,607,
Right instead of Up + Left on frame 4,227, and Right instead of Right + B
on frame 4,278. Three binary choices give eight trials.

```sh
mkdir -p .local
out=$(mktemp -d .local/grid.XXXXXX)
target/release/search "$ROM" "$MOVIE" grid 4490 3607:0 4227:128 4278:128 >"$out/fork.csv"
target/release/search "$ROM" "$MOVIE" grid 4490 3607:0 4227:128 4278:128 --cold >"$out/cold.csv"
cmp "$out/fork.csv" "$out/cold.csv"
```

The two CSV files matched. Two trials reached the stairs on frame 4,481.
Two were still fighting at frame 4,490. The other four lost a life on
frame 4,077, before the later choices. Those four report the same event
under their individual IDs.

| Search over the same eight trials | Boots | Forks | Movie rows advanced |
| --- | ---: | ---: | ---: |
| Fresh start per trial | 8 | 0 | 34,250 rows |
| Share the common opening and branches | 1 | 8 | 5,633 rows |

The work counter excludes the two startup pictures per boot. The same
counts and events held on this branch’s event-driven engine and the experimental
[fast NES engine](https://github.com/alkemdotdev/lemurs/pull/96). The counts
measure emulated work. Time depends on the cost of copying a checkpoint.

### Skip branches that miss the stair deadline

With the original opening, [Lean bounds the floor 2 stairs](Route/Second.md)
at frame 4,461 for any earlier ordinary floor 3 load. Try every legal
button combination on all three frames.

```sh
target/release/search "$ROM" "$MOVIE" grid 4490 3607:all 4227:all 4278:all \
  --by 4461 >"$out/cut.csv"
```

| First change | Assignments stopped | Earliest possible stairs |
| --- | ---: | --- |
| Frame 3,607 | 45,360 | Frame 4,462 |
| Frame 4,227 | 1,260 | Frame 4,465 |
| Frame 4,278 | 35 | Frame 4,467 |

Both engines gave identical rows. One boot and 108 forks covered all
46,656 assignments in 4,586 movie rows. The 46,655 changed trials stopped
at the first bound violation. Trial 0 continued to the recorded stairs.
The bound assumes no later step exceeds 1⅛ px of progress, including the
fractional carry, and the last step attempts to cross the edge. Omit
`--by` when looking for jumps in position or unusual exits.

### Specify a trial and read the result

- Use 1 to 16 increasing movie rows after Start. Give an inclusive
  observation limit first. Inputs past the recording are neutral.
- A = 1, B = 2, Up = 16, Down = 32, Left = 64 and Right = 128.
  Add simultaneous buttons. Opposite directions, Select and Start are
  invalid. Duplicate masks collapse to the first occurrence on that row.
- Trial 0 is unchanged. The last row varies fastest. The limit is 100,000
  assignments including the control. Pass `--save ID NEW.pads` alone after
  the choices to write that input without running or trimming it.
- `stairs`, `loss`, another `transition`, a deadline `cut` or the observation
  `limit` ends a branch. A cut can stop a whole family before a later choice.
  A stair event alone earns no finish. Use the full replay to check it.
- `last` counts completed movie rows from 1. `ko` and `jump` give the first
  observed knockout and takeoff since the first choice. `earliest` is
  the movement estimate at `last`. Zero means absent or unavailable.
  The remaining fields sample the last row. `boss` and `hp` are raw health
  bytes. `x` is world X in pixels. `walk_fraction` and `stair_fraction`
  count 256ths of a pixel. `phase` counts frames to the next stair update.
  `action`, `walk`, `pose` and `turn` read `$69`, `$67`, `$68` and `$49`.

For a search without a cutoff, [try all 46,656 launch triples against the
Giant](Route/Giant.md). For a complete edited movie, [reproduce the
Wizard’s 8-frame final gap](Route/Wizard.md). The [first and last
floors](Route/Approaches.md) show how a better intermediate position or
an earlier knockout can miss the exit.

## Test the Giant approach

Use the two-frame turn from the first example. On that clock, the
[floor 3 deadline](Route/README.md) is frame 7,507 **only if** the opening
stays fixed and the last two floors take at least 4,681 frames.
Use `buttons` without a cutoff to check new movement or unusual exits.

```sh
target/release/search "$ROM" "$MOVIE" approach 7311 7313 7507 7800
target/release/search "$ROM" "$MOVIE" buttons 7311 7800
target/release/search "$ROM" "$MOVIE" approach 7311 7313 7529 7800
```

The first command tries all 36 inputs on frame 7,311. After frame 7,313
it computes `earliest_stairs` with the walking fraction at `$049E`.
The ordinary CSV `fraction` column is the stair actor at `$049D`.
The new columns report the bound at the checkpoint and whether the search
stopped there (`cut=1`). Zero in `earliest_stairs` means no bound.
Keep the unchanged input even if it misses. The second command replays
all edits without filtering. The third keeps all 14 inputs that matched
the original stair time on frame 7,529.

### Check every single-frame change from the landing

Run from the repository root. Use a new directory for the private results.
Each `approach` run keeps the control and assigns the other 35 trials
in increasing button-mask order. The loop also runs each batch unfiltered.

```sh
mkdir -p .local
out=$(mktemp -d .local/approach.XXXXXX)
for frame in $(seq 7292 7313); do
  target/release/search "$ROM" "$MOVIE" approach "$frame" 7313 7507 7800 > "$out/$frame.cut.csv" || exit 1
  target/release/search "$ROM" "$MOVIE" buttons "$frame" 7800 > "$out/$frame.all.csv" || exit 1
done
awk -F, 'FNR>1 && $1!=0 && $17==0 {print $3, $1, $5, $16}' "$out"/*.cut.csv
```

On 1 January 2027 the bound stopped 765 of the 770 edits.
The five remaining trials all lost a life. Without filtering, 553 edits
entered the stairs on frame 7,529 and one on frame 7,530. Another 196
lost a life before entering the stairs. The last 20 reached neither
event by frame 7,800.

| First change | Trial ID | Input | Earliest stairs after frame 7,313 |
| --- | ---: | --- | ---: |
| frame 7,294 | 13 | Left | frame 7,506 |
| frame 7,294 | 17 | Up + Left | frame 7,506 |
| frame 7,311 | 12 | Left | frame 7,506 |
| frame 7,311 | 16 | Up + Left | frame 7,506 |
| frame 7,312 | 12 | Left | frame 7,507 |

### Try a second change from frame 7,314 through frame 7,320

Each first change allows 7 choices of frame and 35 replacements.
The 765 stopped edits miss the distance test before any second change.
The model alone excludes 187,425 of the 188,650 pairs at that point.
We replayed the remaining 1,225 pairs. Keep the first edits as private
inputs and change just one more row in each trial.

```sh
for pair in 7294-13 7294-17 7311-12 7311-16 7312-12; do
  pads="$out/$pair.pads"
  target/release/search "$ROM" "$MOVIE" buttons "${pair%-*}" 7313 --save "${pair#*-}" "$pads" || exit 1
  for frame in $(seq 7314 7320); do
    target/release/search "$ROM" "$pads" approach "$frame" 7320 7507 7800 > "$out/$pair-$frame.bound.csv" || exit 1
    target/release/search "$ROM" "$pads" buttons "$frame" 7800 > "$out/$pair-$frame.full.csv" || exit 1
  done
done
awk -F, 'FNR>1 && $1!=0 {print $16}' "$out"/*.bound.csv | sort -n | uniq -c
```

After frame 7,320, 445 pairs still needed at least 188 frames.
The other 780 needed more. The deadline allowed 187 frames.
Running all 1,225 pairs without the cutoff gave 1,171 life losses
and 54 unresolved attempts by frame 7,800. Each trial stops at the first
life loss or the end of the window.
These counts exclude the repeated control. They cover only one change
in each window, with the original input elsewhere.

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
