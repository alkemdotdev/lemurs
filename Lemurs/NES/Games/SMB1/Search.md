# Search Super Mario Bros. NTSC controller inputs

**TL;DR** Try one change at a time, reuse the state before the changed row and replay the best result from power-on.

Start with the [World cartridge](cartridge.json) and an original
[leading FM2](Baseline.md). Keep both files local. The example tests
controller 2 on rows 3,429 and 3,430 of Elián’s Any% input.

```sh
cargo lemurs search nes/smb1 --rom "$SMB1_ROM" --input "$MOVIE" \
  --category any --from-row 3429 --to-row 3430 \
  --port 2 --buttons A,B --budget 4
```

[All four changes failed](#super-mario-bros-any-on-controller-2).
A fresh replay confirmed the original **3,389 frames**.

## Pick the interval

| Category | Clock | What can improve it |
| --- | --- | --- |
| `any` | First Start through victory, inclusive | Reach victory earlier. |
| `warps` | Whole movie | Shorten the movie **and** reach the 8-4 victory earlier. |
| `warpless` | Whole movie | Do both after taking all 32 stages in order. |

- Use one-based FM2 rows after the first Start press through the recorded
  victory row. Both bounds are inclusive. The first row sets up the console.
- A button proposal toggles one bit on one pad for one row. The default
  is pad 1 and the order is A, B, Select, Start, Up, Down, Left, Right.
  Supply a comma-separated list to narrow or reorder the buttons.
- Use `--delete-row` in place of `--port` and `--buttons` to test removing
  one complete row from both pads. Other inputs stay in their original
  order. A button change alone cannot shorten a movie.
- Each proposal starts from the original seed. The search visits rows in
  ascending order and tests the supplied buttons in order on each row.
  Set `--budget` from 1 to 4,096 proposals. Rejections count toward it.

For example, test two row deletions near the end of HappyLee’s
[Any% (no ACE) recording](https://tasvideos.org/1715M). Set `MOVIE` to M1715 first.

```sh
cargo lemurs search nes/smb1 --rom "$SMB1_ROM" --input "$MOVIE" \
  --category warps --from-row 17866 --to-row 17867 \
  --delete-row --budget 2 --out best.fm2
```

## Read the report

| Field | Meaning |
| --- | --- |
| `seed`, `best` | Ranked frame count, victory row, prompt picture, video dots and number of simulated pictures. |
| `edit` | Winning change, or `null` when the seed wins. The first result wins a tie. |
| `trials` | Every change, its comparison with the seed, observed timing or first rejection and number of complete frames simulated. |
| `exhausted` | Every proposed edit in this window ran. The search does not combine changes or establish a global optimum. |
| `verified` | A separate Lean power-on replay reproduced the winning timing and closing prompt in the same process. |
| `elapsed_ns` | Time for seed, proposals and verification. Excludes setup, movie decoding and export. |

A CPU jam stops that branch. Its rejection names the edit, the first jammed
picture and the CPU cycle. Emulator faults, a bad seed or a failed cold
verification stop the search without producing a winner.

Add `--out FILE` to write a new FM2. The command refuses to overwrite files.
A winning edit produces a text FM2. If the seed wins, the original bytes
are copied exactly. Check the exported movie in a fresh process and review
the [route rules](README.md#grade-a-new-full-game-recording) before proposing
a result. The search keeps the catalog unchanged.

```sh
cargo lemurs grade nes/smb1 --rom "$SMB1_ROM" --input best.fm2 \
  --category warps --engine compare-event-driven --headless
```

## Compare with cold playback

A change on row 3,429 first affects Lean picture 3,428. The checkpoint
therefore holds the unmodified console, route history and clock after
picture 3,427. Each proposal gets its own state. Moving to the next row
advances the checkpoint using the original input. Checkpoints stay in
memory and last only for this command.

Repeat the same command with `--cold` to boot every proposal from scratch.
Compare each edit, timing and rejection. `emulated_frames` counts completed
pictures in the seed replay, all trials, extra frames spent moving the
checkpoint (`checkpoint_frames`) and the final verification. A jammed
partial frame costs time but does not count as a completed picture.

Run the [synthetic controls](SearchTests.lean) without a cartridge.

```sh
lake build Lemurs.NES.Games.SMB1.SearchTests
cargo test --locked -p lemurs-cli --test search
```

### Super Mario Bros. Any% on controller 2

![Super Mario Bros. Any% NTSC search. Four edits require 24,013 simulated frames from cold starts or 10,304 with checkpoints.](search-work.svg)

The [opening example](#search-super-mario-bros-ntsc-controller-inputs) uses [Elián’s recording](Baseline.md#source-comparison).
Repeat it with `--cold` to compare the same four changes. The table counts
complete frames of emulation, including the two unchanged runs.

| Work | Cold starts | Checkpoints | Outcome in both modes |
| --- | ---: | ---: | --- |
| Original input | 4,159 frames | 4,159 frames | Victory on row 3,430 |
| Row 3,429 · A | 4,089 frames | 662 frames | No victory by row 4,090 |
| Row 3,429 · B | 4,089 frames | 662 frames | No victory by row 4,090 |
| Advance the fork | 0 frames | 1 frame | Original input on row 3,429 |
| Row 3,430 · A | 4,089 frames | 661 frames | No victory by row 4,090 |
| Row 3,430 · B | 3,428 frames | 0 frames | CPU jam at cycle 102,091,308 |
| Verify from power-on | 4,159 frames | 4,159 frames | Original input retained |
| **Total** | **24,013 frames** | **10,304 frames** | **3,389 ranked frames** |

The checkpoint run avoided 13,709 frames of work. Both searches kept the
original movie byte for byte. The search covered only the four edits shown.
