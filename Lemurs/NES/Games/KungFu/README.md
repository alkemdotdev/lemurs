# Kung Fu · Three tool-assisted runs clear Game A in 3:30.287

**TL;DR** Three ways past the first knife thrower tie at 12,638 frames, 165 frames ahead of our replay of TASVideos 6908M.

On the NTSC NES, start when the music begins and you take control.
Beat Mr. X, then keep going left until Thomas climbs the stairs
automatically. We use the first picture without READY and the first
picture without enemies at the exit as visible cues for the
[speedrun rule](Baseline.md). The human leaderboard excludes tool-assisted play.

| Run | Start | Mr. X down | Visible exit | Elapsed | Time |
| --- | ---: | ---: | ---: | ---: | ---: |
| [Three ways to turn after the staff fight](Tools.md) | 487f | 12,961f | 13,125f | 12,638f | 3:30.287 |
| Earlier jump against the Giant · 3 runs | 487f | 12,972f | 13,136f | 12,649f | 3:30.470 |
| Knife hit on frame 7,384 | 487f | 12,983f | 13,147f | 12,660f | 3:30.653 |
| [6908M](https://tasvideos.org/6908M) · eien86 and Phil | 487f | 13,126f | 13,290f | 12,803f | 3:33.032 |
| [1358M](https://tasvideos.org/1358M) · Phil | 489f | 13,161f | 13,325f | 12,836f | 3:33.582 |

Here f means frames. Count completed pictures from 1 on the recording’s
clock, continuing after the last input. Subtract start from exit, then
convert at 3,579,546/59,561 frames per second. The 6908M input holds
opposite directions on 5 frames. We include it for comparison only.

## Press B on frame 12,959 to beat Mr. X

In the replay that turns right for 2 frames after the staff fight, hold
Left + B on frames 12,958 and 12,959. Release B on the first frame only
and the kick still lands. Release it on the second frame only and Thomas
misses Mr. X. He loses a life on frame 13,540.

[Compare the five fights](https://lemurs.alkem.dev/nes/games/kungfu/articles/fights/#watch)
or select **Watch from READY** to play the entire timed run. The replay
opens paused on frame 12,964, five frames after the changed input.

| Hold B on frame 12,959 | Release B on frame 12,959 |
| --- | --- |
| ![Thomas kicks Mr. X and earns 10,000 points.](frames/still-12964.webp) | ![Thomas misses and Mr. X stays on his feet.](frames/miss-12964.webp) |

Select **Replay the move** to see the kick at half speed. On floor 4,
moving the second punch 1 frame earlier makes the Wizard disappear.
[Check the pictures and inputs](film/README.md) or step through the
comparisons with the arrow keys.

[All 24 runs and credits](runs.json) · [Five-floor measurements](splits.json) ·
[Floor 1 saves 77 frames](Search.md) · [Test all 36 inputs](Tools.md) ·
[Time a jump kick](Physics.md)

## Try the model without a game image

From the root run `cargo lemurs check nes/kungfu`. Inside this folder,
`cargo lemurs check` selects the same game. The [ten cases](game.toml)
include a check of 598 observations across 116 distinct entries in
[the stair data](bonus.csv). Identical observations share a row.
Forcing the fractional byte to 128 makes the model miss 37 floor loads.

Two runs enter the third stairs on frame 7,532. Hold the phase, health
and timer fixed. A fraction of 192 loads floor 4 on frame 8,477. Change it
to 64 and the load slips to frame 8,488. From the repository root, give
the [model](Model.lean) a deadline to work backwards on the same 11-frame
update cycle.

```sh
echo '{"version":1,"floor":3,"frame":7532,"phase":8,"health":12,"timer":1550,"fraction":64,"deadline":8477}' | lake exe kungfu-model
```

The latest stair frame is 7,529. A result of 0 rules out all positive
frames under those assumptions. Omit `deadline` to see the eight predicted
events. The proof covers the model. It does not show which entries a
player can reach.

## Replay a public input

Use your own [40,976-byte US cartridge](cartridge.json). Extract the FM2
from [Phil’s 1358M download](https://tasvideos.org/1358M?handler=Download).
Set `ROM` and `MOVIE` to the two files. From the repository root run

```sh
cargo lemurs identify "$ROM"
cargo lemurs replay nes/kungfu --rom "$ROM" --movie "$MOVIE"
```

Lean boots the console, drives the controller and prints one JSON receipt.
Expect `elapsed_frames` of 12,836 and `rescue` on frame 14,065. To compare
Lean with the native engine and check the receipt against the archive, run

```sh
mkdir -p .local/kungfu
cargo lemurs replay nes/kungfu --rom "$ROM" --movie "$MOVIE" \
  --engine compare --headless > .local/kungfu/phil.json
node Lemurs/NES/Games/KungFu/figures.ts .local/kungfu/phil.json
```

The local profile accepts a single Start press from power-on for one-player
Game A, no Select, resets, second-player input, opposing directions or
deaths. It checks the five floors and bosses in order. These are the
supported inputs for this comparison. The [source survey](Baseline.md)
covers emulator differences and gaps.

- **Power-on FM2.** Row 1 drives picture 1. Keep the original neutral
  opening. The later reset-based FM2 convention would miss Start here.
- **BizHawk 2.11 quickerNES BK2 or raw `.pads`.** Use two neutral startup
  pictures on the Lemurs NTSC profile. Row 1 drives picture 3. The raw
  stream uses one byte per frame with A in bit 0 and Right in bit 7.
  For the two-frame turn, the first RAM row differs at startup. Rows 2
  through 14,256 matched QuickNES in all 2,048 bytes each. Without the
  two pictures, Start on row 9 missed the title screen and the game
  entered its demo.

## Grade a Game A recording

Use the same cartridge and the original FM2, BK2 or `.pads` file. Keep the
recording in its own format. The first movie row depends on that format.

```sh
mkdir -p .local/kungfu
cargo lemurs grade nes/kungfu --category game-a --rom "$ROM" --input "$MOVIE" \
  --engine rust --headless > .local/kungfu/grade.json
cargo lemurs verify .local/kungfu/grade.json --rom "$ROM" --input "$MOVIE"
```

Grade runs the [Lean judge](Replay.lean) from power-on. Headless mode
keeps the pixel rows needed to see READY, the enemies and the rescue.
Use `--engine rust --compare-with lean` for a frame-by-frame check.
Verify repeats the grade and runs the Lean reference independently.

![Kung Fu Game A timing. READY disappears on frame 487 in the two-frame run. The last input is on frame 13,091 and enemies vanish on frame 13,125. The rescue check ends on frame 13,905.](game-a-clock.svg)

| Observation | Phil’s [1358M](https://tasvideos.org/1358M) | Two-frame turn |
| --- | ---: | ---: |
| First blank READY | Frame 489 | Frame 487 |
| Last recorded input | Frame 13,290 | Frame 13,091 |
| Enemies disappear | Frame 13,325 | Frame 13,125 |
| Last rescue check | Frame 14,105 | Frame 13,905 |
| Both pads released after input | 815 frames | 814 frames |
| Ranked interval | 12,836 frames | 12,638 frames |
| Time | 3:33.582 | 3:30.287 |

The [Game A rules](game.toml) allow up to 1,200 released frames, including
the rescue check. A grade requires all 41 consecutive rescue pictures.
Only the interval from READY to the exit counts. For the two-frame turn,
the exit comes 34 frames after the recording ends.

### Propose a new run

Review eligibility and write [the attribution and sources](../../../../docs/submitting-runs.md)
in `.local/kungfu/review.toml`. Use a new recording. Both examples above
already appear in the [run table](runs.json).

```sh
d=.local/kungfu
cargo lemurs submit "$d/grade.json" --rom "$ROM" --input "$MOVIE" \
  --metadata "$d/review.toml" --out "$d/runs.json" --json > "$d/proposal.json"
node Lemurs/NES/Games/KungFu/figures.ts --propose-splits \
  "$d/grade.json" "$d/proposal.json" "$d/splits.json"
```

Submit repeats both replays. The second command adds the five floor
splits to a new copy of [splits.json](splits.json). Review both proposed
files together. Keep the original movie and game image local.

## The enemies disappear 2 frames after Thomas enters the stairs

![At frame 13,123 Thomas enters the stairs. The last enemies disappear on frame 13,125.](exit.svg)

The recording with the two-frame turn ends on row 13,091. The
[judge](Replay.lean) keeps both controllers released for up to 1,200
more frames. The active mode begins on frame 486. Stair mode begins on
frame 13,123. Those internal changes are 12,637 frames apart. The visible
interval is 1 frame longer.

- Count foreground pixels against the background at x = 38 px, y = 115 px
  on the native 256 px × 240 px image. READY occupies 144 px × 16 px at
  x = 56 px, y = 120 px. Its 1,600 foreground pixels disappear on frame 487.
- At the final stairs, check 127 px × 44 px at x = 88 px, y = 138 px.
  Require an occupied region followed by three blank pictures starting
  2 frames after stair entry. An earlier gap in the hallway cannot score.
- Check the first rescue line at x = 38 px, y = 76 px. Its 180 px × 28 px
  palette-index digest must match and stay unchanged for 41 pictures.
  It appears on frame 13,865. Removing the final attacks on frames
  12,829 through 13,008 loses a life on frame 13,518 and earns no finish.

Our runs build on eien86 and Phil’s route. The site includes the gameplay
pictures and shows button cues during the fights. The cartridge, full
controller streams and raw memory traces stay private.
[The split data](splits.json) records the
SHA-256 of each QuickNES P1 stream padded to 14,256 frames and the
concatenated post-frame RAM rows. The QuickNES core SHA-256 was
`a882b263178645b0741beeea76384cc4756123f9d580f45d51a6746e968cf945`.
The [figures](figures.ts) use the split data and eight measured exit samples.
Run `node Lemurs/NES/Games/KungFu/figures.ts` to check them or add
`--write` to regenerate the SVGs.
