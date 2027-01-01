# Replay a two-controller movie on the Lean NES

**TL;DR** Run `cargo lemurs playback` with a local NTSC image to check both pads, reset timing, work RAM and video over the whole recording.

## Choose a replay engine

For reviewed movies, `cargo lemurs replay` uses Lean by default.
Add `--engine native` for accelerated NTSC NROM playback, or
`--engine compare` to check both engines at every picture. Add
`--headless` to save only the rows required by the game’s judge.
See the [engine contract](crates/accelerator/) and
[profiling guide](../../benchmarks/replay/).

The generic `playback` command below uses literal controller rows on the
reference console. It has no game-specific finish test.

## Compare two recordings

Keep the image, movies and traces in an ignored directory. Record the
checkout revision with `git rev-parse HEAD`. Run each recording in a fresh
process and compare the two summaries before checking individual frames.

```sh
cargo lemurs playback .local/run.fm2 --rom .local/game.nes --trace .local/a.json
cargo lemurs playback .local/run.json --rom .local/game.nes --trace .local/b.json
cargo lemurs compare .local/a.json .local/b.json --level frame --input
```

Use the [movie reader](crates/movie/) for recorded inputs. Playback reads
the image once and identifies those bytes with SHA-256. Check that digest
against your expected revision. Playback does not verify a movie's
checksum or reproduce its author’s startup settings.

Playback uses the [reference console](Console.md) with compatibility RAM
and two standard controllers. A disconnected port fails by default.
An idle pad shifts in ones after eight reads. Use `--neutral-unplugged`
only to substitute that behavior deliberately. The summary keeps the
original `recorded_ports` flags alongside the two `effective_ports`.

## Match an FCEUX cold start

The [FCEUX profile](FCEUX.lean) is an explicit adapter for the reviewed
[Super Mario Bros. recordings](Games/SMB1/Baseline.md). Use
`cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE"`.
Generic `lemurs playback` still applies every command literally.

| Boundary | FCEUX 2.7.0 | Lean replay profile |
| --- | --- | --- |
| Initial RAM | Four zero bytes, then four set bytes, repeated | Same pattern before the reset reads |
| First row | Neutral with or without a reset command | Check the command and pads, then perform one cold reset |
| First vblank | Two initial blank pictures | Lean picture 1 ends before its first vblank, at source row 2 |
| Following rows | One pair of inputs per picture | Source row `n + 1` drives Lean picture `n`, even on lag frames |

Use the recording’s port settings. Pad 1 must be connected. An empty second
port reads zero on bit 0 even after eight clocks. A neutral pad shifts in ones.

An [FM2 reset](https://fceux.com/web/help/fm2.html) is a command.
FCEUX [reads the row](https://github.com/TASEmulators/fceux/blob/a6d03e7968bd77a8156a7c9b628a673753f2f4c6/src/movie.cpp#L1246-L1266)
before executing the frame. Power and that first reset request share one
[CPU reset](https://github.com/TASEmulators/fceux/blob/a6d03e7968bd77a8156a7c9b628a673753f2f4c6/src/x6502.cpp#L516-L554).
Its [video startup](https://github.com/TASEmulators/fceux/blob/a6d03e7968bd77a8156a7c9b628a673753f2f4c6/src/ppu.cpp#L1771-L1799)
differs from Lean’s. The adapter rejects a button on the first row, another
reset or a power command. It never searches for a favorable offset.

## Follow one frame

1. Start from power-on. Input index 0 drives frame 1. Apply the command
   first. Command 0 continues, 1 calls soft reset and 2 powers on with the
   original cartridge. Reject combined commands.
2. Hold both button masks through the first instruction boundary at or
   after the next scanline 240, dot 0. Consume one row even if the program
   never reads a pad. Do not add a startup row or repeat the last input.
3. Sample the clock, work RAM, color and emphasis. Stop on any failed
   frame. Only a complete replay prints the summary and saves a new trace.

The clock is `nes/ntsc/power-on/240:0/instruction-end/v1`. CPU cycles
include the seven startup reads. A soft reset retains work RAM and advances
the clock. Power clears RAM and restarts the machine clock. Elapsed cycles
and frame numbers continue across power commands.

The [synthetic test](../../crates/lemurs-cli/tests/playback.rs) reads both
A buttons and counts entries through the reset vector. Run it without a
game image with `cargo test --locked -p lemurs-cli --test playback`.

| Frame | Command | A held on | Reset entries in RAM | Machine clock | Elapsed |
| ---: | --- | --- | ---: | ---: | ---: |
| 1 | Continue | Pad 2 | 1 entry | 27,280 cycles | 27,280 cycles |
| 2 | Continue | Pad 1 | 1 entry | 57,063 cycles | 57,063 cycles |
| 3 | Reset | Pad 2 | 2 entries | 84,343 cycles | 84,343 cycles |
| 4 | Power | Neither | 1 entry | 27,280 cycles | 111,623 cycles |

## Read the summary

Each SHA-256 covers one stream in frame order. The RAM, color and timing
streams use the same encoding as the [World 1-1 replay](Games/SMB1/LeanReplay.md).

| Field | Bytes |
| --- | --- |
| `rom_sha256` | Entire cartridge file, including the header |
| `input_sha256` | Command, pad 1 and pad 2 as three bytes per row, without headers |
| `ram_sha256` | 2,048 CPU work RAM bytes per frame in address order |
| `pixels_sha256` | 256 × 240 color indices per frame, row by row from the top left |
| `emphasis_sha256` | One emphasis byte per pixel in the same order |
| `timing_sha256` | ASCII frame number, PC, machine cycles, scanline and dot separated by spaces, then LF. PC uses four lowercase hexadecimal digits. All other numbers use decimal. |

The optional trace gives each frame its own RAM, color and emphasis
digests. Its `input` field hashes all input rows through that frame, so
`--input` catches the first changed command or pad. Keep traces private.
Short input sequences can be guessed from their hashes.

A match covers these observations only. Playback does not emulate another
recorder's startup settings, grade a finish or establish a hardware result.
