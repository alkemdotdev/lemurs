# Compare NTSC NES emulator speed

**TL;DR** Run one original scrolling cartridge on Lean, Lemurs native, TetaNES and any supported libretro cores, then compare wall times within each output group.

| Start of timing · interrupt 24 | 16 frames later · interrupt 40 |
| --- | --- |
| ![The test cartridge draws eight lanes of moving sprites.](scene-24.webp) | ![The sprites move 32 pixels left as the background scrolls 16 pixels.](scene-40.webp) |

These are lossless TetaNES 1.0.0 captures at the original 256 px × 240 px.
No game image, controller file, window or audio device is required.

## Run the benchmark

From a checkout with the project's Rust and Lean toolchains, run

```sh
out=$(mktemp -d)
cargo lemurs bench-nesemu --out "$out/builtins"
```

The default runs 300 frames in each of three rounds. The CLI builds the
release worker, compiles the [Lean reference](../NesEmu.lean) and generates
the [cartridge](../../Lemurs/NES/BenchScene.lean). Use a fresh output directory.
Omit `--out` for a Markdown report on standard output.

| Output | Contents |
| --- | --- |
| `speed.svg` | Every trial and the speed from median wall time on a logarithmic scale |
| `summary.md` | Wall time, speed, boot alignment, video format and audio output |
| `raw.json` | Nanoseconds per trial, CPU, toolchains, checkout revision, dirty flag and SHA-256 of the cartridge and binaries |

For a complete game with input decoding and ending checks, use the
[replay profiler](../replay/). Its end-to-end clock includes work that
this benchmark deliberately leaves out.

## Add open-source emulators

The optional [build helper](build_cores.py) downloads pinned archives,
checks each SHA-256 before extraction and runs the upstream makefiles.
Use Python 3.9+, curl, tar, GNU Make and a native C/C++ compiler.
Each core retains its own license. Libraries stay in your local directory.

| Core | Source revision | Output observed on arm64 macOS |
| --- | --- | --- |
| [QuickNES](https://github.com/libretro/QuickNES_Core/tree/a3bcb8f7f30a4480d2ca20ecfcf1ab2fea995ee6) | `a3bcb8f` | RGB565, 48kHz |
| [FCEUmm](https://github.com/libretro/libretro-fceumm/tree/dac51b8e48afffb0532190972b94e4a5aea7d6f1) | `dac51b8` | XRGB8888, 48kHz |
| [Nestopia](https://github.com/libretro/nestopia/tree/f7f5868259ded630f4d6a6cb5837d11425b37864) | `f7f5868` | XRGB8888, 48kHz |
| [Mesen](https://github.com/libretro/Mesen/tree/db07fcfce64cb09e95b4c61bff39d94c457eeddb) | `db07fcf` | XRGB8888, 48kHz |

On macOS, run the following commands. On Linux use `*_libretro.so` instead
of `*_libretro.dylib`. Only pass trusted libraries. Each runs as native
code in its own process with the caller's permissions.

```sh
out=$(mktemp -d)
python3 benchmarks/nesemu/build_cores.py --out-dir "$out/cores"
cargo lemurs bench-nesemu --frames 1200 --rounds 7 \
  --out "$out/seven" --core "$out"/cores/*_libretro.dylib
```

Choose individual builds with `build_cores.py quicknes fceumm`. To try a
different NES core, pass its absolute or relative path with `--core`.
The [adapter](../../Lemurs/NES/crates/bench-nesemu/src/libretro.rs) uses
[libretro API v1](https://docs.libretro.com/development/cores/developing-cores/).
It needs NTSC timing, a working joypad, 2 KiB of system RAM, audio delivery
and one uncropped 256 px × 240 px software frame per call. It requests
overscan and disables Nestopia's analog TV filter. Verify output settings
when adding a new core.

## Seven engines on one Apple M3 Max

![Seven rounds of 1,200 frames per emulator, split by video and audio output.](example/speed.svg)

The [individual samples](example/raw.json) include all 49 trials. We used
the pinned release builds on macOS arm64. Runs were sequential. Each
engine occupied each position once. Background load can still vary.
Apple Clang 21 built QuickNES, FCEUmm and Nestopia at `-O2` and Mesen at
`-O3` with link-time optimization. The builds used upstream defaults.
The Rust report test regenerates this figure from the measured times.

## What the clock measures

1. Start a new process and load the same NROM-256 image. Hold **A** on
   controller one and leave controller two neutral. The scene scrolls
   two nametables, transfers 64 sprites and updates a page of object data.
2. Wait for the cartridge's 24th video interrupt. FCEUmm needed 29 startup
   pictures on the test machine. The other six engines needed 28. Starting
   every timer on picture 28 would measure different stretches of the scene.
3. Measure a continuous loop with a monotonic clock. Include controller
   input, full rendering and the six-byte RAM check on every frame.
   Exclude compilation, boot, warmup, file I/O and report generation.
4. Rotate the first engine by one position per round. Use as many rounds
   as engines for equal time in every position. Use longer runs to reduce
   noise on fast cores. Compare the same frame count, host, build flags
   and output path. Keep slow samples.
5. Divide the frame count by median wall time. For the real-time ratio,
   divide again by 39,375,000/655,171 frames/s.

**Raw pixels** include the Lean console, Lemurs native and TetaNES. These
engines return NES color codes without mixing audio. **Libretro** cores
also convert colors and supply audio to callbacks. We count the audio
frames and discard them. RGB formats and mixing costs can differ.
A speed result applies to this scene and output configuration.

## Which failures invalidate a run?

The first measured update has interrupt counter 25. For each expected
counter `n`, the cartridge must report the following values.

| CPU RAM | Expected value |
| --- | --- |
| `$00–01` | `n` as a 16-bit little-endian counter |
| `$02–03` | `$4C $4D`, the cartridge signature |
| `$04` | `1` from the A button |
| `$05` | Low byte of `n × (n + 1) / 2 + 17 × n` |

A missed update, stale input, inconsistent output, blank probe or failed
worker stops the comparison. The probe checks that the picture contains
more than one color. It cannot establish pixel or cycle equivalence.
Run `lake exe nes-frame-check` for the separate Lean/native comparison.

## CI and history

Ordinary checks run the three built-in engines for 240 frames in each
of three rounds. The manual **Checks** workflow also offers
`compare_libretro` for the four pinned source builds. That run measures
600 frames in each of seven rounds. Timing stays advisory. Incorrect
output fails the job.

Download the `nesemu` artifact for the complete report. Successful pushes
to `main` attach the built-in samples to the existing [benchmark history](../).
Its reader exposes the optional `nesemu` field. Match the cartridge digest,
workload version, runner, trial length and output before comparing revisions.
