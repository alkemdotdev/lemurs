# Super Mario Bros. World 1-1 — Replay the opening in Lean

**TL;DR** Lean and aligned TetaNES matched RAM, pixels and clocks at all 1,095 frame ends, but the accumulator and zero flag differed on frame 2 of each trial.

![Holding Right changes RAM on frame 300, the picture on frame 301 and X on frame 306.](opening-comparison.svg)

| After frame | Neutral X | Right X | Different RAM bytes | Different pixels |
| ---: | ---: | ---: | ---: | ---: |
| 299 | 40px | 40px | 0B | 0px |
| 300 | 40px | 40px | 16B | 0px |
| 301 | 40px | 40px | 17B | 110px |
| 305 | 40px | 40px | 17B | 58px |
| 306 | 40px | 41px | 32B | 58px |
| 365 | 40px | 109px | 41B | 7,301px |

Holding Right first changed work RAM on frame 300. The picture changed
one frame later. Mario’s whole-pixel X coordinate changed on frame 306.
A third run held Right without pressing Start and stayed outside gameplay.
This test has no finish or ranking.

[Controller inputs](opening-inputs.csv) · [All 365 frame comparisons](opening-comparison.csv)

## Check without a cartridge

Run `cargo lemurs check nes/smb1`. From this game folder, use
`cargo lemurs check`. Lean reads the 365 paired observations and checks
six windows. A window ending on frame 300 sees the first RAM difference,
on frame 301 it also sees a screen difference and on frame 306 it sees
the first X difference. Later observations cannot change an earlier window.
These checks verify the recorded data. They do not emulate the game.

## Reproduce the three runs

From the repository root, set `SMB1_ROM` to your local 40,976-byte iNES
file for the World release (mapper 0). The [identifier](README.md)
and replay use the same [cartridge manifest](cartridge.json).

```sh
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM"
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --cross-check
```

The first command runs Lean against stored observations. The second
also boots [TetaNES](crates/reference/src/main.rs) in a new local
process per trial. Lean passes the verified cartridge bytes and 365 pad
bytes through a pipe. The [adapter](../../crates/lemurs-tetanes/src/frame_end.rs)
advances the initial CPU master clock by one tick and flips initial PPU
frame parity. The returned stream contains work RAM, palette indices and
all ten [frame-end fields](../../FrameEnd.lean). It stays in memory.

The first trial prints these lines. For each pair, read Lean first and
TetaNES second. The first difference affects the zero flag (Z). The
later difference affects only the raw status byte (P).

```text
Register rows: 5 identical, 1 CPU-visible, 359 raw P only
First CPU-visible difference (Lean/TetaNES) frame 2 PC=$800f cycle=57063 A=$10/$00 P=$24/$26 P&$CF=$04/$06 Z=0/1
CPU registers agree again at frame 3 PC=$90df cycle=86842
First raw P only (Lean/TetaNES) frame 7 PC=$8057 cycle=205964 P=$a5/$85
```

The [opening check](RegisterCheck.lean) stops at the first unexpected
difference. It names the trial, frame, program counter (PC), CPU cycle
and changed fields or the first differing RAM address or pixel. It also
rejects a missing or reversed difference. The default and file modes
use recorded timing and omit the fresh register comparison.

To use existing capture files instead, replace `--cross-check` with
`--compare "$REFERENCE_DIR"`. Omit `nes/smb1` inside this game’s folder.

The build checks synthetic inputs and byte comparisons without the game.
The [executable](LeanReplay.lean) verifies the file with `shasum` and boots
the [Lean console](../../Console.lean) from power-on for each run. The default check needs
no reference emulator or downloaded recordings.

To run each trial in a separate process, use the following commands.
Only the combined command above checks the paired chart.

```sh
lake exe nes-smb1 "$SMB1_ROM" --trial neutral
lake exe nes-smb1 "$SMB1_ROM" --trial right
lake exe nes-smb1 "$SMB1_ROM" --trial nostart
```

### Inputs and observations

The replay reads [opening-inputs.csv](opening-inputs.csv) directly. Each
column after `frame` is one trial's raw port 1 byte in decimal. A byte
of `0` releases all buttons, `8` presses Start and `128` presses Right.
The build checks all 365 frame numbers and all 1,095 input bytes.
Port 2 stays neutral. Rebuild after changing the CSV.

1. Start with zero work RAM and NTSC timing. Count the first frame as 1.
2. For Neutral and Right, press Start (`$08`) only on frame 120.
3. For Right and No Start, hold Right (`$80`) from frame 300 through frame 365.
   Leave port 1 neutral at all other times.

Lean holds each input through the instruction that reaches scanline 240.
After that instruction, read X from `$006D` (high) and `$0086` (low). From
frame 300 the started runs must have mode 1 at `$0770` and zero at both
`$075F` and `$075C` for World 1-1. No Start must remain in mode 0 throughout.

## What each SHA-256 identifies

| Digest in [LeanReplay.lean](LeanReplay.lean) | Exact bytes |
| --- | --- |
| `file_sha256` | The entire 40,976-byte iNES image, including its 16-byte header |
| `payload_sha256` | The 40,960 bytes of program and graphics following the World header |
| `openingJsonSHA` | The 17,584 bytes of [opening.json][pairs] from [PR #16](https://github.com/alkemdotdev/lemurs/pull/16) |
| `ram` | 365 consecutive 2,048-byte work RAM snapshots per trial |
| `pixels` | 365 consecutive 256×240 arrays of palette indices per trial, one byte per pixel, left to right and top to bottom |
| `timing` | The first five fields of each aligned TetaNES row, with spaces and a final LF |
| `leanRegisters` | The ten fields of each Lean row in the same format |
| `tetaRegisters` | The ten fields of each aligned TetaNES row, checked in `--cross-check` mode |

Lean reconstructs the chart from the measured Neutral and Right runs.
Row 1 represents frame 1. The JSON uses UTF-8, one object per line, two
leading spaces, no spaces within an object and LF line endings. Each
row contains the two X positions and whether all 61,440 color indices
match. Brackets and the final LF count toward the digest.

```json
  {"neutralX":40,"rightX":41,"sameScreen":false}
```

That is frame 306. The [comparison CSV](opening-comparison.csv) adds
the frame number and counts of differing RAM bytes and pixels for each
pair. Each count compares Neutral and Right at the same frame.
Both files keep the raw work RAM and graphics private.

### Verify the image, chart and CSV

Run these commands from the repository root after `lake build nes-smb1`.
Each export runs all three trials and writes only the verified data to
standard output. Use `--compare "$REFERENCE_DIR"` before `--chart` or
`--report` to check each RAM byte and pixel against a local capture.

```sh
set -eu
out="$(mktemp -d)"
replay=.lake/build/bin/nes-smb1
shasum -a 256 "$SMB1_ROM"
"$replay" "$SMB1_ROM" --chart > "$out/opening.json"
shasum -a 256 "$out/opening.json"
"$replay" "$SMB1_ROM" --report > "$out/comparison.csv"
cmp "$out/comparison.csv" Lemurs/NES/Games/SMB1/opening-comparison.csv
```

Compare the full image digest with the one above. The chart must hash to
`e861c8be9e729445930d4082bddb1be8b966926773959b7abf70c9b11404ab86`.
If you have the original PR #16 commit, compare its exact bytes too.

```sh
git show 8dfdf1c00a94e43b3542632f2df2da6d01cd8d80:Lemurs/NES/Games/SMB1/opening.json |
  cmp - "$out/opening.json"
```

To regenerate the [figure](opening-comparison.svg) without a game image,
use the CSV and the [drawing code](OpeningFigure.lean).

```sh
game=Lemurs/NES/Games/SMB1
lake build smb1-opening
lake env lean --run "$game/OpeningFigure.lean" "$game/opening-comparison.csv" > "$out/figure.svg"
cmp "$out/figure.svg" "$game/opening-comparison.svg"
```

Lemurs repeated the [original experiment][opening] with TetaNES 1.0.0
on 2026-12-30. The capture reproduced the original input, RAM and
Pixellate RGBA [digests][digests]. The palette indices agreed on screen
equality for all 365 frame pairs. Color emphasis stayed off throughout.

## Why the startup settings matter

With the [original TetaNES settings][adapter], the first program counter
(PC) and CPU clock mismatch came on frame 5. On cycle 116,736, the
penultimate read of the jump at `$8057`, Lean sampled scanline 241 dot 1.
TetaNES sampled dot 0. [Vblank begins at dot 1][vblank], so TetaNES saw
the interrupt one cycle later and [executed one more jump][interrupts].

| Observation | Lean | Default TetaNES 1.0.0 |
| --- | ---: | ---: |
| First arrival at interrupt handler `$8082` | 116,744 cycles | 116,747 cycles |
| After sprite DMA, at `$80B9` | 117,336 cycles | 117,340 cycles |
| After frame 5 | `$90DE`, 146,404 cycles | `$90D8`, 146,403 cycles |

To inspect interrupt entry, compare `Console.step` with TetaNES
`clock_frame_until` using a callback that records PC and CPU cycles and
returns false. Lean steps interrupt entry separately. TetaNES can include
it in an instruction step. For frame-end readings, wait until `runFrame`
and `clock_frame` return.

Advancing the TetaNES CPU master clock by one master tick at startup
aligned the first interrupt. The next difference came on frame 33, at
dot 6 in Lean and dot 5 in TetaNES. TetaNES increments the frame counter
at scanline 240, before checking for a [skipped dot on odd frames][timing].
[Lean](../../PPU.lean) changes parity after the check, at the end of
scanline 261. Incrementing the initial TetaNES counter once aligns this
choice without running an extra frame.

| TetaNES startup change | Frames with a different PC, CPU cycle, scanline or dot |
| --- | ---: |
| None | 713 of 1,095 frames |
| Advance CPU clock by 1 master tick | 652 of 1,095 frames |
| Flip initial PPU parity | 352 of 1,095 frames |
| Both | 0 of 1,095 frames |

All four profiles reproduced the original input, work RAM and RGBA
digests and the same palette indices. These observations leave physical
console timing unresolved.

## Which registers differed?

After both startup changes, X, Y and the stack pointer matched throughout.
Two differences remained in the accumulator (A) and processor status (P).

- On frame 2 of each trial, Lean read `A=$10` with zero flag Z clear.
  TetaNES read `A=$00` with Z set. TetaNES clears the PPU data latch on
  the pre-render line. [Lean](../../PPURegisters.lean) models decay.
  Preserving just the low five latch bits across the first clear in a
  separate TetaNES run reproduced Lean's A and Z at the same CPU cycle.
  [Physical decay varies][latch].
- From frame 7 onward, Lean kept P bit 5 set and TetaNES cleared it after
  returning from the interrupt. Bits 4 and 5 describe how the status byte
  is represented. Of the six CPU flags N, V, D, I, Z and C, only Z differed
  on frame 2.

A separate instruction trace narrows the interval. On CPU cycle 29,669,
the instruction at `$800F` read `$2002` as `$10` in Lean and `$00` in
TetaNES. By cycle 57,189 both held `A=$00` and `P=$26`. On cycle 188,336,
RTI at `$8181` pulled `$A5`. [TetaNES clears bits 4 and 5 on restore][restore].
The frame-end checker samples the results of those instructions. It
cannot determine the first differing bus cycle or how long a physical
PPU holds [the low five bits][bus].

The checker compares `P & $CF` for the six flags and retains every bit of
P for the raw comparison. No mask applies to RAM or stack bytes. Only
the exact frame 2 pair and the one-way bit 5 difference on frames 7
through 365 are expected for these recordings. Both complete raw traces
must also reproduce the published SHA-256 values. Matching shifts in
both emulators would still fail those digests.

## Regenerate the TetaNES observations

In a private Rust scratch crate, use
`tetanes-core = { version = "=1.0.0", features = ["unstable"] }`.
Save this program as `src/main.rs`. It uses the published API without
patching either emulator. Each run creates two new files in the working
directory. Keep them and the cartridge outside Git. Set `SMB1_INPUTS` to
the absolute path of [opening-inputs.csv](opening-inputs.csv).

```rust
use std::{env, fs::File, io::{Cursor, Write}};
use tetanes_core::{
    common::NesRegion,
    control_deck::{Clocked, Config, ControlDeck, HeadlessMode},
    input::{JoypadBtnState, Player},
    prelude::RamState,
    video::VideoFilter,
};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args = env::args().collect::<Vec<_>>();
    let [_, path, name, csv] = args.as_slice() else { panic!("expected IMAGE TRIAL INPUTS") };
    let column = match name.as_str() {
        "neutral" => 1, "right" => 2, "nostart" => 3, _ => panic!("unknown trial"),
    };
    let content = std::fs::read_to_string(csv)?;
    let mut rows = content.lines();
    assert_eq!(rows.next(), Some("frame,neutral,right,nostart"));
    let mut deck = ControlDeck::with_config(Config::default()
        .with_sram_dir(None).with_region(NesRegion::Ntsc)
        .with_ram_state(RamState::AllZeros)
        .with_headless_mode(HeadlessMode::NO_AUDIO)
        .with_filter(VideoFilter::Pixellate));
    deck.load_rom("reference", &mut Cursor::new(std::fs::read(path)?))?;
    // Remove either or both lines to reproduce the other startup settings.
    deck.bus_mut().cpu.master_clock += 1;
    deck.bus_mut().ppu.frame.increment();

    let mut ram = File::create_new(format!("{name}.wram"))?;
    let mut pixels = File::create_new(format!("{name}.pixels"))?;
    for f in 1..=365 {
        let fields: Vec<_> = rows.next().expect("missing frame").split(',').collect();
        assert_eq!(fields.len(), 4);
        assert_eq!(fields[0].parse::<usize>()?, f);
        let pad = fields[column].parse::<u8>()?;
        deck.joypad_mut(Player::One).buttons = JoypadBtnState::from_bits_retain(pad.into());
        deck.joypad_mut(Player::Two).buttons = JoypadBtnState::empty();
        assert_eq!(deck.clock_frame()?, Clocked::Complete);
        let b = deck.bus();
        let c = &b.cpu;
        println!("{f} {:04x} {} {} {} {} {} {} {} {}", c.pc, c.cycle,
            b.ppu.scanline, b.ppu.cycle, c.acc, c.x, c.y, c.status.bits(), c.sp);
        ram.write_all(deck.wram())?;
        let colors = deck.frame_buffer_raw();
        assert!(colors.iter().all(|&v| v < 64));
        pixels.write_all(&colors.iter().map(|&v| v as u8).collect::<Vec<_>>())?;
    }
    assert!(rows.next().is_none());
    Ok(())
}
```

Use a fresh directory for each profile. The first five fields are frame,
four-digit lowercase hexadecimal PC, CPU cycle, scanline and dot. The
remaining fields are A, X, Y, P and SP. Use decimal except for PC, one
space between fields and one LF after each row.

```sh
for trial in neutral right nostart; do
  cargo run --quiet --release -- "$SMB1_ROM" "$trial" "$SMB1_INPUTS" > "$trial.rows" || exit 1
  shasum -a 256 "$trial.wram" "$trial.pixels"
  cut -d ' ' -f1-5 "$trial.rows" | shasum -a 256
  shasum -a 256 "$trial.rows"
done
```

Compare the RAM, pixel and five-field digests with `ram`, `pixels` and
`timing` in [LeanReplay.lean](LeanReplay.lean). Compare the ten-field
digest with the aligned TetaNES capture below.

| Trial | SHA-256 of all ten fields |
| --- | --- |
| Neutral | `ba4d7fd2655cb47c21b04115cbfff7c92fefe0216f46e63b87970f9d2ec37e99` |
| Right | `a3c5e061a84c02ee5163ce448e9d57d10ce1dc418f7129723eca5df5f3a38ba6` |
| No Start | `1814f291ceeeae72e93a42e62655c5ed2bea0935dfa67256cd462929169d3900` |

Back in the Lemurs root, set `REFERENCE_DIR` to the private directory
containing the six `.wram` and `.pixels` files. The command verifies the
reference digests before comparing each run, then stops at the first
differing RAM address or pixel (x, y).

```sh
lake exe nes-smb1 "$SMB1_ROM" --compare "$REFERENCE_DIR"
```

[vblank]: https://www.nesdev.org/wiki/NMI
[interrupts]: https://www.nesdev.org/wiki/Interrupts
[timing]: https://www.nesdev.org/wiki/PPU_frame_timing
[latch]: https://www.nesdev.org/wiki/PPU_registers
[bus]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/ppu_open_bus/readme.txt#L6-L30
[restore]: https://github.com/lukexor/tetanes/blob/515b40f50af02a0399aac0efc02f86c80e7bf015/tetanes-core/src/cpu.rs#L396-L398
[opening]: https://github.com/alkemdotdev/lemurs/blob/8dfdf1c00a94e43b3542632f2df2da6d01cd8d80/Lemurs/NES/Games/SMB1/Opening.md
[digests]: https://github.com/alkemdotdev/lemurs/blob/8dfdf1c00a94e43b3542632f2df2da6d01cd8d80/Lemurs/NES/Games/SMB1/digests.toml
[pairs]: https://github.com/alkemdotdev/lemurs/blob/8dfdf1c00a94e43b3542632f2df2da6d01cd8d80/Lemurs/NES/Games/SMB1/opening.json
[adapter]: https://github.com/alkemdotdev/lemurs/blob/8dfdf1c00a94e43b3542632f2df2da6d01cd8d80/Lemurs/NES/crates/lemurs-tetanes/src/lib.rs
