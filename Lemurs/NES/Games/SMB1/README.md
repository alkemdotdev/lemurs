# Identify Super Mario Bros. (World) for NES

**TL;DR** Run `cargo lemurs identify "$SMB1_ROM"` to check a local cartridge before replaying a recording.

Set `SMB1_ROM` to the path of your image. Run the command from the
workspace root or a game directory. Relative paths start at your current
directory. The filename and extension do not affect the match.

```console
$ cargo lemurs identify "$SMB1_ROM"
Super Mario Bros. (World): exact file match (mapper 0)
```

Both the identifier and the [Lean replay](LeanReplay.md) use
[cartridge.json](cartridge.json). The game image stays local.

| Observation | Result |
| --- | --- |
| All 40,976 bytes match, including the 16-byte header | Report the game and mapper |
| Only the 40,960 bytes of program and graphics match | Reject the changed header or trainer |
| The program or graphics differ | Reject the unknown revision |
| Two game manifests claim the same file | Report a duplicate |

## Replay a full game

Use a local copy of a reviewed NTSC FM2 from the
[baseline table](Baseline.md). Both the cartridge and the complete
movie must match the registered SHA-256 values.

```sh
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE"
```

Lean reads the controller states for every recorded picture. It reports the
first Start press, victory, closing prompt and the frame count for the
category. The [timing rules](Baseline.md#replay-evidence) distinguish
the full movie length from the interval that ends on victory.

## Grade a new full-game recording

Set `MOVIE` to the original NTSC FM2. The grader accepts unlisted inputs.

```sh
cargo lemurs grade nes/smb1 --rom "$SMB1_ROM" --input "$MOVIE" --category any
```

| Category | Rule | Ranked frames |
| --- | --- | --- |
| `any` | Any route, including arbitrary code execution (ACE) | First Start through World 8 victory, inclusive |
| `warps` | Reach the 8-4 axe without ACE. Warp Zones are allowed. | Full recording |
| `warpless` | Clear all 32 stages in order without Warp Zones and reach the 8-4 axe. | Full recording |

- Use the World image, FCEUX legacy video and default power-on RAM.
  Connect pad 1. Keep pad 2 as recorded, including a disconnected port.
  Leave row 1 neutral with either no command or a reset. No later commands
  or saved states are allowed. The first Start press must enter gameplay.
- Victory must occur in the recording. The world-selection prompt can
  appear later.
- Lean runs by default. Add `--engine compare` or `--engine compare-event-driven`
  to check either Rust engine against Lean. Use `--engine native` or
  `--engine event-driven` to run that engine alone. With `--headless`, the
  grader still checks the rows that show the ending.
- Check `rule_version`, `revision`, `timing` and `clock_id` against the category in
  [game.toml](game.toml). The grader checks these rules before replay and reads
  baseline recordings from [runs.json](runs.json). It ranks frames and the
  site displays time in milliseconds.
- Read `value` in frames, `victory_row` and `comparison` in the JSON receipt.
  For example, grading Elián’s movie under `any` gives `3389`, `3430` and `tie`.
  A shorter file with the same victory row gets `shorter_input`. A movie
  that ties or beats the file length but finishes later gets `later_victory`.
  `ranked_frame_delta` and `victory_row_delta` subtract the baseline from the
  candidate. A negative value means fewer frames or an earlier victory.
  Review the route and replay independently before listing a result.

Omit `--category` for the [World 1-1 grader](Stage.md), which takes binary
controller inputs.

## Search controller inputs

[Try a checkpoint search](Search.md) to toggle one button or remove one
row in a reviewed recording. The command replays the winner from power-on
and keeps the original on a tie.

## How discovery works

The [NES reader](../../crates/cartridge/src/lib.rs) looks for
`cartridge.json` directly inside each NES game directory. Each descriptor
gives a name, mapper number and two lowercase SHA-256 values. The file
digest covers the entire image. The payload digest covers program and
graphics bytes after the header and any 512-byte trainer.

The reader accepts the standard layout of [iNES](https://www.nesdev.org/wiki/INES)
and the linear-size subset of [NES 2.0](https://www.nesdev.org/wiki/NES_2.0).
It rejects ambiguous legacy headers, extra data, exponent sizes and
unsupported console types. This bounds the file read before allocating its
contents. The [Lean cartridge model](../../Cartridge.lean) separately
decides which boards and hardware features it can run.

To repeat the public checks without a cartridge, run
`cargo test --locked -p lemurs-nes-cartridge` and
`cargo test --locked -p lemurs-cli --test identify`.
