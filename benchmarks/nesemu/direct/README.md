# NES output modes in QuickNES, FCEUmm and Nestopia

**TL;DR** Calling three cores directly adds 35 timing results across seven scenes while preserving the original emulator code.

| Core | Direct output | Output through libretro |
| --- | --- | --- |
| [QuickNES](quicknes.c) | Raw NES colors | State, RGB, RGB + audio |
| [FCEUmm](fceumm.c) | Raw NES colors, RGB | RGB + audio |
| [Nestopia](nestopia.cpp) | Raw NES colors, RGB | RGB + audio |

## Reproduce the comparison

Use the [full run command](../README.md#reproduce-the-13-engine-comparison).
The build helper’s `--direct` option links each small host to the same
object files as its libretro library. Both come from one pinned archive.
The host reports the matching library’s SHA-256 through `--describe`.

- A direct timing records the host’s own hash in `sha256` and the paired
  library’s hash in `libretro_sha256`. A missing or mismatched pair stops the run.
- The runner rejects a second host for the same library or a mode that
  the original interface already supplies.
- Each host runs the same RAM checks from interrupt 24 and resolves the
  entire 256 × 240 picture inside the timer. An independent boot compares
  all raw color codes with Lean before timing.
- We checked 600 frames per scene for each direct host. Each matched
  all 258,048,000 Lean color indices. We also checked that silent RGB
  matched each core's own RGB output with audio enabled on these scenes.

## What still runs

**QuickNES** stores indices into a per-frame table. The direct host resolves
those entries into NES color codes. Its silent buffer must emit zero samples.
For state-only playback the original libretro path skips drawing the frame.

**FCEUmm** stops generating samples when the host sets the sound rate to
zero. The host checks the sample count and reads the six-bit color codes.
The frame-skip option still writes the full pixel buffer, so it does not
qualify for state-only timing.

**Nestopia** skips mixing with a null sound target. The host supplies an
RGB target for the video test and reads the picture processor’s output
directly for raw color codes. The core still draws into that buffer when
the RGB target is absent.

## Limits of the other pinned builds

| Core | What prevents the requested timing |
| --- | --- |
| BloodNES | Both drawing paths write the picture buffer. |
| Mesen 0.9.9 | Skip mode suppresses callbacks after audio mixing and picture decoding. |
| Monsoon 0.2.5 | This version draws every frame and has no audio unit. |
| x-nes | The video unit still draws when sample output is disabled. |
| YANE and nes-sim | Both draw every frame and produce sound samples even when the caller discards them. |

See the [Rust worker notes](../extra/) for the pinned versions and individual
controls. An engine needs a genuine way to suppress the extra work before
we can time a cheaper mode.
