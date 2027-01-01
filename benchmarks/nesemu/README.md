# Compare NTSC NES emulator speed

**TL;DR** Each test measures NES emulator speed against TetaNES 1.0.0, which sets the 1.00× baseline for that case.

## Speed by workload

[Compare the four tests on the website](https://lemurs.alkem.dev/docs/nes-benchmarks/).
The default command runs Lean, Lemurs native, Lemurs batched and TetaNES.
The optional workers add BloodNES and four libretro cores.

| NTSC test | Lemurs native | Lemurs batched | BloodNES | TetaNES |
| --- | ---: | ---: | ---: | ---: |
| [Scrolling with 64 sprites](example/scroll/speed.svg) | 0.83× | 3.45× | 4.57× | 1.00× |
| [Background only](example/background/speed.svg) | 0.81× | 3.79× | 5.04× | 1.00× |
| [Sprites only](example/sprites/speed.svg) | 0.88× | 3.63× | 5.83× | 1.00× |
| [Combined scene without video](example/headless/speed.svg) | 0.87× | 3.61× | — | 1.00× |

We ran nine rounds of 600 frames on an Apple M3 Max. TetaNES sets the
baseline in each row. Compare engines within the same output group.
Only the four built-in engines support state-only playback in this benchmark.

![NES emulator speed while scrolling the background and moving 64 sprites](example/scroll/speed.svg)

## Test cartridge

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

The default runs three rounds of 300 frames per case. To measure just one,
add `--case scroll`, `--case background`, `--case sprites` or `--case headless`.
The CLI builds the release worker, compiles the [Lean reference](../NesEmu.lean) and generates
the [cartridge](../../Lemurs/NES/BenchScene.lean). Use a fresh output directory.
Omit `--out` for a Markdown report on standard output.

| Output | Contents |
| --- | --- |
| `summary.md` | Speed ratios for every engine and supported case |
| `<case>/speed.svg` | Emulator speeds relative to the TetaNES median |
| `<case>/summary.md` | All engine speeds and a folded table of trial times and output settings |
| `<case>/raw.json` | Individual samples, baseline, CPU, toolchains, revision and SHA-256 hashes |

For a complete game with input decoding and ending checks, use the
[replay profiler](../replay/). Its end-to-end clock includes work that
this benchmark deliberately leaves out.

## Compare BloodNES with Lean

The [BloodNES worker](bloodnes/src/main.blood) uses the original
[BloodNES core](https://github.com/AZHenley/bloodnes/tree/3493200aee26d956253ea4b31cf00a8d5b92d0b1)
and a small Lemurs entry point. The [helper](build_bloodnes.py) verifies
the source archive before building an isolated package. Use Python 3.11+
and a native C toolchain. Supply `--compiler PATH` for an installed
[Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25) or
use `--fetch-compiler` to download it temporarily on macOS arm64 or Linux
x86-64 or arm64. The build needs no SDL installation.

```sh
out=$(mktemp -d)
python3 benchmarks/nesemu/build_bloodnes.py --fetch-compiler --out-dir "$out"
cargo lemurs bench-nesemu --bloodnes "$out/bench-bloodnes" --out "$out/results"
```

Before timing a video case, Lean generates up to 600 frames on a separate
boot. The worker compares each of the 61,440 color indices per frame.
A difference reports the frame, interrupt, pixel coordinates and both
values. The runner stops without publishing a time. It discards the
temporary pictures. The result records `compared_frames`.

All 1,800 video frames matched in the [saved runs](example/). This check
covers the synthetic scenes. It does not cover emphasis, audio, hidden
state or the timing of individual bus accesses.

## Run the shared RAM diagnostics

The same helper builds `test-bloodnes`. Run it with the [pinned suite](../../Lemurs/NES/Diagnostics.md).
Each test starts from power-on with neutral controllers. The runner checks
the ROM hash and gives each cartridge 3,600 frames. It requires the
running signature, expected reset count, success code and final text.

```sh
python3 infra/nes_diagnostics.py --fetch --engine bloodnes --bloodnes "$out/test-bloodnes"
```

| Engine | Pass | Fail | No verdict |
| --- | ---: | ---: | ---: |
| [Lemurs Lean](diagnostics/lean.json) | 68 | 0 | 0 |
| [TetaNES 1.0.0](diagnostics/tetanes.json) | 66 | 1 | 1 |
| [BloodNES 3493200](diagnostics/bloodnes.json) | 68 | 0 | 0 |

[Compare individual tests](https://lemurs.alkem.dev/docs/nes-benchmarks/#checks).
The [TetaNES analysis](../../Lemurs/NES/crates/lemurs-tetanes/suites.md)
separates an early scanline interrupt from a missing result channel.
A different finish frame alone cannot identify a hardware error. These
reports omit process output and retain the verdict fields and build hashes.

## Add libretro cores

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
python3 benchmarks/nesemu/build_bloodnes.py --fetch-compiler --out-dir "$out/cores"
cargo lemurs bench-nesemu --frames 600 --rounds 9 \
  --out "$out/results" --bloodnes "$out/cores/bench-bloodnes" \
  --core "$out"/cores/*_libretro.dylib
```

Choose individual builds with `build_cores.py quicknes fceumm`. To try a
different NES core, pass its absolute or relative path with `--core`.
The [adapter](../../Lemurs/NES/crates/bench-nesemu/src/libretro.rs) uses
[libretro API v1](https://docs.libretro.com/development/cores/developing-cores/).
It needs NTSC timing, a working joypad, 2 KiB of system RAM, audio delivery
and one uncropped 256 px × 240 px software frame per call. It requests
overscan and disables Nestopia's analog TV filter. Verify output settings
when adding a new core.

## Measurement method

The [Apple M3 Max measurements](example/) include 279 timed trials.
Apple Clang 21 built QuickNES, FCEUmm and Nestopia at `-O2` and Mesen at
`-O3` with link-time optimization. The Rust report test redraws the
four charts from the recorded times.

1. Start a new process and load the same NROM-256 image. Hold **A** on
   controller one and leave controller two neutral. The background case skips
   sprite transfers. The sprite case disables the background. Headless
   runs the combined cartridge without storing new pixels.
2. Wait for the cartridge’s 24th video interrupt. FCEUmm needed 29 startup
   pictures. Nestopia also needed 29 in the background-only case. The remaining boots took 28. Starting
   every timer on picture 28 would measure different stretches of the scene.
3. Measure a continuous loop with a monotonic clock. Include controller
   input, the selected output mode and a six-byte RAM check on every frame.
   Exclude compilation, boot, warmup, file I/O and report generation.
4. Rotate the first engine by one position per round. Use as many rounds
   as engines to give each one a turn in every position. Use longer runs to reduce
   noise on fast cores. Compare the same frame count, host, build flags
   and output path. Keep slow samples.
5. Divide the median TetaNES wall time by the engine's median wall time
   for the same number of frames. A result of 2.00× means twice the
   throughput. A result of 0.90× means 10% fewer frames per second.

**Raw pixels, no audio.** Lean, both Rust modes, TetaNES and BloodNES
return NES color codes. Lemurs tracks audio events that affect the CPU.
The benchmark skips sound output and [turns off the BloodNES mixer](bloodnes/src/main.blood).

**RGB + audio samples.** FCEUmm, Mesen, Nestopia and QuickNES convert
colors to RGB and send audio samples at 48kHz in these runs. The
[test cartridges](../../Lemurs/NES/BenchScene.lean) disable all sound
channels at startup. The benchmark counts audio frames and discards them.
It measures the cost of delivering silence. It does not check sound quality.

## Correctness checks

The first measured update has interrupt counter 25. For each expected
counter `n`, the cartridge must report the following values.

| CPU RAM | Expected value |
| --- | --- |
| `$00–01` | `n` as a 16-bit little-endian counter |
| `$02–03` | `$4C $4D`, the cartridge signature |
| `$04` | `1` from the A button |
| `$05` | Low byte of `n × (n + 1) / 2 + 17 × n` |

A missed update, stale input, inconsistent output, blank probe or failed
worker stops the comparison. Video tests require a nonblank picture.
Headless tests check state without reading a picture. TetaNES keeps
an unused internal pixel buffer in this mode. These checks cover
cartridge progress. They do not establish pixel or cycle equivalence.
Run `lake exe nes-frame-check` for the separate Lean/native comparison.

## CI and history

Ordinary checks run each case on the four built-in engines for 240
frames in each of three rounds. The manual **Checks** workflow also offers
`compare_libretro` for BloodNES and the four libretro cores. That run measures
600 frames in each of nine rounds. Timing stays advisory. Incorrect
output fails the job.

Download the `nesemu` artifact for the complete report. Successful pushes
to `main` attach the built-in samples to the existing [benchmark history](../).
Its reader returns the baseline and each engine's `speed_ratio` in
`nesemu_cases`. Older single-scene reports still use `nesemu`. Match the cartridge digest,
workload version, runner, trial length and output before comparing revisions.
