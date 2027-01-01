# Read and write NES BK2 movies

**TL;DR** Convert power-on NesHawk movies with one or two standard pads while keeping the region, every button press and each reset or power command.

## Read a frame

This synthetic `Input Log.txt` records one frame. Press Reset and hold Right + A
on the first pad.

```text
[Input]
LogKey:#Power|Reset|#P1 Up|P1 Down|P1 Left|P1 Right|P1 Start|P1 Select|P1 B|P1 A|
|.r|...R...A|
[/Input]
```

The [BK2 controller][controller] reads button names from the key. Only a dot
releases a button. A space counts as pressed, unlike FM2. The reader accepts
printable ASCII in each button column and accepts reordered columns within
a group. The writer uses the [NesHawk order][pad] and [BizHawk symbols][symbols].

| Group | Pressed symbols in output order | Decoded value in this frame |
| --- | --- | --- |
| Console | `Pr` | `0x01` for Reset |
| P1 | `UDLRSsBA` | `0x81` for Right + A |
| P2, when present | `UDLRSsBA` | Disconnected |

## Check compatibility

- Supply a ZIP with [`Header.txt` and `Input Log.txt`][files] in its root.
  Use `Platform NES`. The reader assumes NesHawk if `Core` is absent and NTSC
  if `PAL` is absent. Use `PAL 1` for PAL.
- Include both console commands and every button for P1, then optionally P2.
  A connected second pad with no buttons pressed still needs eight dots.
  The reader rejects partial groups, additional devices, other cores,
  saved starts and unrecognized ZIP entries.
- When supplied, the single-line `SyncSettings.json` must describe matching
  [NesHawk ports][pad] and a compatible [region override][region].
  The root, `o` and `Controls` must be JSON objects. Omit `FamicomExpPort`
  or specify `"UnpluggedFam"`. A null value is invalid.
  For new movies the writer sets both ports explicitly and forces the
  selected region.
- The archive limit is 32 MiB. The reader checks the ZIP directory against
  the local headers, rejects duplicate entries and caps each decoded member.
  The movie limit is 1,000,000 frames, with at most 4,096 metadata entries
  totaling 1 MiB.

## Read a quickerNES movie for replay

Use [`lemurs_nes_movie::decode_quicknes`](src/bk2.rs) for a BizHawk 2.11
power-on recording with `Core quickerNES`. It requires NTSC, one P1 pad
and no reset or power commands. The QuickNES settings in `SyncSettings.json`
must specify `Port1 = 1` and `Port2 = 0`. The decoder preserves
`bk2.header.Core` and `bk2.sync` so the NesHawk writer will refuse to
relabel the recording. The CLI converter still uses the NesHawk profile.
Check the cartridge identity and the game's input rules before replay.

## Keep the original for replay

The writer preserves `GameName` as `romFilename` and combines multiple authors
in one `Author` field. Other BK2 headers use `bk2.header.` in JSON. Nondefault
sync settings, nonempty comments and subtitle lines use `bk2.sync`,
`bk2.comment` and `bk2.subtitle`. The writer regenerates the ZIP and log key.
It omits archive version stamps and unrelated source-format fields. It cannot
infer the game's hash or the original emulator version from controller input.

If you edit the frames in JSON, remove `bk2.header.CycleCount` before
exporting. [BizHawk computes duration][duration] from this count and
`bk2.header.ClockRate` when both exist. The codec checks the numeric range
but cannot tell if the original cycle count still matches the edited run.

Run `cargo test --locked -p lemurs-nes-movie --test bk2` to check the
[synthetic cases](tests/bk2.rs). Matching the decoded frames establishes
input fidelity. Verify synchronization separately in the intended emulator.

[controller]: https://github.com/TASEmulators/BizHawk/blob/c6987c8e432adf1112abcd1bc7f81f3aa1793536/src/BizHawk.Client.Common/movie/bk2/Bk2Controller.cs
[pad]: https://github.com/TASEmulators/BizHawk/blob/c6987c8e432adf1112abcd1bc7f81f3aa1793536/src/BizHawk.Emulation.Cores/Consoles/Nintendo/NES/NESControllers.cs
[symbols]: https://github.com/TASEmulators/BizHawk/blob/c6987c8e432adf1112abcd1bc7f81f3aa1793536/src/BizHawk.Emulation.Common/Base%20Implementations/Bk2MnemonicLookup.cs
[files]: https://github.com/TASEmulators/BizHawk/blob/c6987c8e432adf1112abcd1bc7f81f3aa1793536/src/BizHawk.Client.Common/movie/bk2/Bk2Movie.IO.cs
[region]: https://github.com/TASEmulators/BizHawk/blob/c6987c8e432adf1112abcd1bc7f81f3aa1793536/src/BizHawk.Emulation.Cores/Consoles/Nintendo/NES/NES.ISettable.cs
[duration]: https://github.com/TASEmulators/BizHawk/blob/c6987c8e432adf1112abcd1bc7f81f3aa1793536/src/BizHawk.Client.Common/movie/BasicMovieInfo.cs#L42-L61
