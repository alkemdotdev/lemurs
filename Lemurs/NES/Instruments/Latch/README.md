# Measure PPU latch retention on an NTSC NES

**TL;DR** Run this original cartridge and compare SAME with CROSS to see whether bit 4 survives 200 CPU cycles across the pre-render boundary.

![Lean shows 10 for all six latch readings and 34 for both CPU checks.](screen.webp)

Lean frame 8 at 256px × 240px. Both controller ports are neutral.
The two emulator runs below disagree. We have no physical measurement yet.

## Get the cartridge

Open the [Checks workflow](https://github.com/alkemdotdev/lemurs/actions/workflows/check.yml)
for the revision you trust. Sign in, download the `nes-latch-v1-…` artifact
and extract `latch.nes` and `latch.sha256`. Run `shasum -a 256 -c latch.sha256`
in that directory. GitHub retains the artifact for 90 days.

Or build from the repository root with Python 3.10+ and the
[cc65](https://cc65.github.io/) assembler and linker on your path.
We used cc65 2.19. The script checks the complete 40,976-byte iNES file.

```sh
probe=Lemurs/NES/Instruments/Latch
python3 "$probe/build.py"
shasum -a 256 .local/latch.nes
```

The v1 SHA-256 is `581fde7b8a0e310b3b2b0e0b1c6d70f425541168bad6d9d5ca0a6d98753585ed`.
The [program and font](latch.s) and [board definition](board.cfg) use the
[repository MIT license](../../../../LICENSE). You need no game image.

## Take one reading

1. Use an NTSC NES with a compatible NROM-256 board or a flashcart that
   supports mapper 0, 32KiB PRG ROM, 8KiB CHR ROM and vertical mirroring.
   Follow the loader's instructions for the complete iNES file.
2. For a cold trial, start with a cooled console and note how long it
   was off. Use `power` only for a direct boot. A quick off/on can preserve
   state. If you select the file in a flashcart menu, use `menu` even
   after a long wait with the power off.
3. Leave the controls alone. Wait for **NTSC NES LATCH V1** and photograph
   all eight rows together. If the title or any digit is unclear, retry
   and keep that attempt separate. The screen holds until reset.
4. After warming the console, note the elapsed time and press Reset.
   Record `reset` if that restarts the program, or `menu` if you select it
   again. The [NES-001 resets both chips](https://www.nesdev.org/wiki/PPU_power_up_state).
   On an NES-101, Reset restarts only the CPU. Keep these runs separate.

## Validate a transcription

Save one JSON file per trial under `.local/`. Fill the empty fields below
and replace the launch details with yours. The blank template fails validation.
Keep photos and identifying details private.

```json
{
  "schema": "lemurs.readout.v1",
  "instrument": "nes.latch.v1",
  "sha256": "581fde7b8a0e310b3b2b0e0b1c6d70f425541168bad6d9d5ca0a6d98753585ed",
  "profile": {
    "kind": "hardware", "model": "", "cpu": "unknown", "ppu": "unknown",
    "loader": "", "start": "menu", "warmupSeconds": null, "phase": "unknown"
  },
  "readings": {
    "BOOT": "", "PRE": "", "POST": "", "LATE": "",
    "SAME": "", "CROSS": "", "PLP": "", "RTI": ""
  }
}
```

Record the console model, known chip revisions, board or loader and firmware,
and CPU/PPU phase if measured. Use `unknown` for unknown details.
Record whole seconds powered before launch, or `null` if unknown.
Use the [schema](record.schema.json) for imports. Transcribe both hex
digits in uppercase, including leading zeros. Run from the repository root.

```sh
probe=Lemurs/NES/Instruments/Latch
uv run "$probe/record.py" --expect hardware .local/trial.json
uv run "$probe/record.py" --expect emulator "$probe/tetanes.json"
```

The checker validates the declared origin, cartridge hash and field values.
It cannot authenticate the source or the transcription. For emulators,
include the version in `model` and record startup settings under `phase`.

## Read the pairs

The PPU holds the last value driven on its [register bus](https://www.nesdev.org/wiki/PPU_registers).
The first six rows show only bit 4 of a read from `$2002`. A set bit reads
`10` and a clear bit reads `00`. The program writes `$10` to `$2000` on
CPU cycle 17, then polls status at seven-cycle intervals after BOOT.
The short controls each drive `$10` anew through `$2002`.

| Row | [Lean](lean.json) | [TetaNES 1.0.0](tetanes.json) | Lean transfer time |
| --- | --- | --- | --- |
| BOOT | 10 | 10 | CPU cycle 25 |
| PRE | 10 | 10 | CPU cycle 29,662 at 260:325 |
| POST | 10 | 00 | CPU cycle 29,669 at 261:5 |
| LATE | 10 | 00 | CPU cycle 57,060 |
| SAME | 10 | 10 | CPU cycles 86,976–87,176 within vertical blanking |
| CROSS | 10 | 00 | CPU cycles 118,922–119,122 across 261:1 |
| PLP | 34 | 34 | PHP after PLP restores 04 |
| RTI | 34 | 34 | PHP after RTI restores 04 |

- Check BOOT and SAME first. If either reads `00`, the control failed.
  Preserve the reading and repeat before interpreting the difference.
- SAME=`10` with CROSS=`00` supports a loss at the boundary. Two `10`
  readings argue against an unconditional clear there on that run.
  POST=`10` with LATE=`00` places a loss later in the startup sequence.
- PLP and RTI show the **full byte** PHP pushed. PHP sets bits 4 and 5
  [on the stack](https://www.nesdev.org/wiki/Status_flags). A debugger's
  internal status value can differ from this byte.

The timing table uses one-based CPU cycles including seven reset cycles
and zero-based scanline:dot. Only Lean's default power profile has these
verified timings. Startup phase, temperature and the launch path can affect
a hardware result. Exact attribution needs a bus trace of `$2000` and
`$2002` relative to reset and the PPU clock.

## Reproduce both screens

With the [repository toolchains](../../../../AGENTS.md), uv and `dwebp`,
run these commands after building the cartridge.

```sh
probe=Lemurs/NES/Instruments/Latch
uv run --with jsonschema==4.25.1 python "$probe/test_record.py"
uv run "$probe/verify.py" .local/latch.nes
lake env leanchecker --fresh Lemurs.NES.Instruments.Latch.Probe
```

[Lean](Probe.lean) checks ten transfers. Both Lean and the
[TetaNES adapter](../../crates/lemurs-tetanes/examples/latch.rs) start fresh
and compare frames 8 and 9. The [verifier](verify.py) checks all eight
saved bytes and every native color code against the text and glyphs.
It applies a four-color display palette to Lean's frame and compares the
decoded RGBA bytes of the lossless WebP. Analog video remains unmeasured.
