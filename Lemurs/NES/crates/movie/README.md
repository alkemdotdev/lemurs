# Inspect and convert NES movies

**TL;DR** Use `cargo lemurs movie` to check both controllers and the reset and power flags on each recorded frame, then convert the inputs without opening a game image.

## Try three synthetic frames

Run from the repository root. The [example](examples/two-pads.fm2) uses a
placeholder checksum and a made-up game name. On frame 0, player 1 holds
Right + A and player 2 holds Start + Select.

```console
$ cargo lemurs movie inspect Lemurs/NES/crates/movie/examples/two-pads.fm2 --frame 0 --authors
NES NTSC | 3 frames | port 0 pad | port 1 pad
Reset flags 1 | power flags 1 | headers 6
Author "Example"
Frame 0 | commands 0 | P1 0x81 | P2 0x0c
```

Save a new copy. Choose the format with the file extension.

```sh
mkdir -p .local
cargo lemurs movie convert Lemurs/NES/crates/movie/examples/two-pads.fm2 .local/edit.json
cargo lemurs movie convert .local/edit.json .local/two.bk2
cargo lemurs movie inspect .local/two.bk2 --frame 0
```

Conversion decodes the output and compares the region, connected ports,
frame count, commands and every pad byte before creating a file. Existing files
stay untouched. The CLI warns when decoded headers change and when importing
FCM or BK2 can discard source details. Keep the source for emulator settings,
metadata and any original state. Keep private movies
and JSON edits under `.local/`.

## Edit the inputs

The Rust crate exposes [`read`, `Format`, `Movie` and `Frame`](src/lib.rs).
Use `Format::Json` to edit the same data with a text editor. The first row of
the example has this shape.

```json
{"commands": 0, "pads": [129, 12]}
```

Frame indices start at 0. Set a bit in each pad byte to hold a button.
A disconnected pad must read 0. Each command applies at the start of that
frame. Reset is 1 and power is 2. A value of 3 preserves both flags in
formats that support them.

| Button | A | B | Select | Start | Up | Down | Left | Right |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Mask | 1 | 2 | 4 | 8 | 16 | 32 | 64 | 128 |

The top-level keys are `region` (`"ntsc"` or `"pal"`), `ports` (two booleans),
`headers` (ordered key/value pairs) and `frames`. The key `author` can repeat.
JSON preserves the normalized fields. Frame rows carry no CPU-cycle timestamp
or lag marker. A recording can include frames after the finish. Matching inputs
alone cannot establish a finish time or playback agreement across emulator cores.

## Choose a format

| Format | Import | Export |
| --- | --- | --- |
| [FM2 v3](https://fceux.com/web/help/fm2.html) | Text or binary, power-on, standard or disconnected pads | Text with canonical button columns and a preserved or newly generated GUID |
| [FCM v2](https://fceux.com/web/help/fcm.html) | Power or reset start, two pads, complete event stream | Power-on stream for FCEUX conversion with explicit reset commands |
| [BizHawk BK2](BK2.md) | NesHawk, player 1 and optional player 2, supported sync settings | Deflated ZIP with the selected ports and region |
| JSON | Validated movie fields and byte ranges | All decoded headers in order |

FM2 and FCM export require `emuVersion` and a 16-byte `romChecksum` in
`base64:` or `0x` form. FM2 also requires a nonempty `romFilename`. BK2
normally lacks these FCEUX fields. Supply verified values in JSON before
exporting to either format. A stored checksum is metadata. No cartridge
identity check runs during conversion.

FM2 import requires the documented identity and port fields, including
`guid`, `port0`, `port1` and `port2 0`. The reader rejects saves, Four Score,
FDS, microphone, unknown headers and project trailers. Following the
[FCEUX reader](https://github.com/TASEmulators/fceux/blob/fceux-2.7.0/src/movie.cpp),
a dot or space releases a button and another printable marker presses it.
After `binary 1`, FCEUX reads the first pipe as the start of the binary log.
The converter rejects pipes in subsequent header values to avoid skipping
part of the input.

For FCM, the [FCEUX converter](https://github.com/TASEmulators/fceux/blob/fceux-2.7.0/src/oldmovie.cpp#L470-L680)
ignores embedded states on reset and power starts. Conversion drops that
data and normalizes the start and legacy sync flags. It rejects trailing
bytes, saved starts, other devices and simultaneous reset and power commands.
FCM and BK2 join multiple authors in one field.

Inputs must fit in 128 MiB, with a 32 MiB archive limit for BK2. Movies
contain 1 to 1,000,000 frames and at most 4,096 metadata pairs totaling
1 MiB of key and value bytes. The tests use synthetic data only.

```sh
cargo test --locked -p lemurs-nes-movie
cargo test --locked -p lemurs-cli --test movie
```
