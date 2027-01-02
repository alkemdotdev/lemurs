# NES emulator speed and correctness

**TL;DR** Compare 13 emulator configurations on seven NTSC scenes, with a separate TetaNES baseline for each output mode.

[Explore the charts](https://lemurs.alkem.dev/docs/nes-benchmarks/) · [Compare individual tests](https://lemurs.alkem.dev/docs/nes-benchmarks/#checks) · [See the rendering differences](pixels/)

![NES emulator speed with a scrolling scene, 64 sprites and four active sound channels. TetaNES 1.0.0 sets the baseline at 1.00×.](example/audio/av.svg)

## Choose a scene and output

Each link opens a chart. Every run plays one game on one core of an AMD
Ryzen Threadripper PRO 9985WX. Read the median in frames/s and the range
across 10 trials of 240 frames. A result of 2.00× means twice TetaNES’s
speed for that scene and output. [A machine full of games](#play-many-games-at-once)
has its own charts.

| Scene | State only | NES color codes | RGB video | RGB + 48kHz audio |
| --- | ---: | ---: | ---: | ---: |
| [`scroll`](example/scroll/raw.json) · Scrolling with 64 sprites | [State](example/scroll/state.svg) | [Codes](example/scroll/raw.svg) | [RGB](example/scroll/rgb.svg) | [Audio](example/scroll/av.svg) |
| [`background`](example/background/raw.json) · Background only | [State](example/background/state.svg) | [Codes](example/background/raw.svg) | [RGB](example/background/rgb.svg) | [Audio](example/background/av.svg) |
| [`sprites`](example/sprites/raw.json) · 64 sprites only | [State](example/sprites/state.svg) | [Codes](example/sprites/raw.svg) | [RGB](example/sprites/rgb.svg) | [Audio](example/sprites/av.svg) |
| [`cpu`](example/cpu/raw.json) · CPU memory loop | [State](example/cpu/state.svg) | [Codes](example/cpu/raw.svg) | [RGB](example/cpu/rgb.svg) | [Audio](example/cpu/av.svg) |
| [`dma`](example/dma/raw.json) · Four sprite transfers | [State](example/dma/state.svg) | [Codes](example/dma/raw.svg) | [RGB](example/dma/rgb.svg) | [Audio](example/dma/av.svg) |
| [`palette`](example/palette/raw.json) · 32 palette entries | [State](example/palette/state.svg) | [Codes](example/palette/raw.svg) | [RGB](example/palette/rgb.svg) | [Audio](example/palette/av.svg) |
| [`audio`](example/audio/raw.json) · Four sound channels | [State](example/audio/state.svg) | [Codes](example/audio/raw.svg) | [RGB](example/audio/rgb.svg) | [Audio](example/audio/av.svg) |

The [cartridges](../../Lemurs/NES/BenchScene.lean) keep controller 1’s A
button down. Only the sound scene enables audio channels. The six others
still deliver samples in audio mode, and every sample must be silent.
RGB depth and audio filters can vary. The libretro cores deliver stereo
samples. Several other engines deliver mono.

| Engine | State | Color codes | RGB | RGB + audio |
| --- | :---: | :---: | :---: | :---: |
| Lemurs Lean, native and event-driven | Yes | Yes | Yes | Yes |
| TetaNES and QuickNES | Yes | Yes | Yes | Yes |
| BloodNES, FCEUmm, Nestopia and x-nes | — | Yes | Yes | Yes |
| Monsoon | — | Yes | Yes | — |
| Mesen, YANE and nes-sim | — | — | — | Yes |

This run measured 259 of 364 combinations. The other 105 represent
15 unavailable outputs across seven cartridges. Each chart shows
the reason for every untimed row. The [direct adapters](direct/)
explain how we check that each core actually omits disabled work.

[Patched builds](patched/) cover all 105 missing outputs in a separate
experiment. [View the patched results](https://lemurs.alkem.dev/docs/nes-benchmarks/patched/)
to compare them with fresh TetaNES trials. The table above stays on the
original cores.

## Run locally

The built-in comparison runs Lean, both Rust engines and TetaNES.
It needs no game file. Start with one scene.

~~~sh
cargo lemurs bench-nesemu --case audio --mode av --frames 60 --rounds 3
~~~

Omit both selectors for all seven scenes and four modes. Defaults are
120 frames and three trials. Use a fresh directory with `--out` to keep
the data. The earlier `--case headless` option selects scroll with state
output. See the [replay profiler](../replay/) for complete game timings.

## Play many games at once

The charts above time one game on one core. Use `--streams` to fill the
machine and measure throughput.

![NES emulator throughput with 128 games at once on 64 cores, with RGB video and 48kHz audio.](streams/av/av.svg)

The second chart leaves out [picture and sound](streams/state/state.svg). Both
come from three trials with every other program paused. See the recorded
times [with](streams/av/streams.json) and [without](streams/state/streams.json) output.

~~~sh
cargo lemurs bench-nesemu --case audio --mode av --streams 1 64 128
~~~

Each stream is one game in its own process. Pass the number of cores and
the number of hardware threads to see both limits. The report lists

- the total frames/s of all streams,
- the frames/s left for each physical core and
- the NES CPU cycles that one core finishes per second. An NTSC frame has
  29,780.5 CPU cycles.

Every run lasts about half a second. A stream’s run counts only while all
the others keep playing, so no stream gains from an idle neighbor.

Lemurs event-driven also plays one game per stream. Its name refers to the work
inside that game. It draws whole scanlines and passes CPU waits in one step.

## Reproduce the 13-engine comparison

Use Python 3.11+, curl, tar, GNU Make and a native C/C++ compiler.
Only run trusted workers. Each process can access your files. Use the
[core helper](build_cores.py) and [BloodNES helper](build_bloodnes.py)
to check source hashes before building. The latter can fetch the pinned
[Blood compiler](https://github.com/anomalyco/blood/releases/tag/v0.0.25)
into a temporary directory. The [Rust workers](extra/) use their own
lockfile so normal builds need none of those optional dependencies.

~~~bash
out=$(mktemp -d)
cores="$out/cores"
workers="$out/extra/release"
python3 benchmarks/nesemu/build_cores.py --direct --out-dir "$cores"
python3 benchmarks/nesemu/build_bloodnes.py --fetch-compiler --out-dir "$cores"
cargo build --release --locked --manifest-path benchmarks/nesemu/extra/Cargo.toml \
  --target-dir "$out/extra"
suffix=so
if [ "$(uname -s)" = Darwin ]; then suffix=dylib; fi
cargo lemurs bench-nesemu --frames 240 --rounds 10 --out "$out/results" \
  --bloodnes "$cores/bench-bloodnes" --core "$cores"/*_libretro."$suffix" \
  --worker-bin "$cores"/bench-{quicknes,fceumm,nestopia} "$workers"/bench-{xnes,monsoon,yane,nes-sim}
~~~

Follow the [AccuracyCoin instructions](../../Lemurs/NES/Accuracy.md#run-it-locally)
to obtain the original test cartridge and license. Then set ACCURACY_COIN
to the cartridge path and run the independent checks.

~~~bash
python3 infra/nes_matrix.py --cores "$cores" --workers "$workers" \
  --coin "$ACCURACY_COIN" --out "$out/diagnostics"
cargo run --release --locked -p bench-nesemu --example pixel-check -- \
  --frames 600 --out "$out/pixels"
lake exe bench-nesemu-lean check-audio
~~~

The first command fetches each public test once and checks its digest.
Use `--roms DIR` for a local directory with the original paths. A missing
pass on any Lemurs engine fails the run. Other emulators can fail tests and still
produce a complete report. See [all results and missing verdicts](diagnostics/).

## What the timer includes

1. Boot a fresh process with the same NROM-256 image. Start timing after
   interrupt 24. Startup lengths differ, so matching frame numbers alone
   would measure different parts of the scene.
2. Use a monotonic clock. Include input, emulation, requested output
   and six RAM checks per frame. Exclude startup, file I/O, CPU profiling
   and comparisons against Lean. Rotate which engine runs first.
3. Verify interrupt count, signature, A button and checksum after every
   frame. The low byte of the count plus 17 accumulates at $05. Reject
   blank video, unexpected output, unstable startup and bad audio counts.
4. Divide the median TetaNES time by the candidate’s median time.
   Each [record](example/scroll/raw.json) identifies the host, revision,
   tools, input and executable hashes. Keep every sample, including outliers.

All three Lemurs engines can emit unfiltered 48kHz mono samples.
The opt-in [Rust mixer](../../Lemurs/NES/crates/accelerator/src/apu/audio.rs)
follows the Lean channel model. A generated test compares both clock
phases, register writes and sample transfers against Lean.

The [Lean sampler](../../Lemurs/NES/BenchAudio.lean) clocks 48kHz output
from the NTSC CPU clock and includes sprite transfers. It uses the console
mixer before analog filtering. The signal check detects silence and missing
samples. It does not test sound quality or exact waveforms.

The [BloodNES worker](bloodnes/src/main.blood) and [direct hosts](direct/)
for QuickNES, FCEUmm and Nestopia check every raw color index against
Lean on an independent boot before timing, up to 600 frames per scene.
An incorrect picture stops the run. The timed RAM checks establish progress,
not pixel accuracy. See the [right-edge test](pixels/) and the
[scroll register test](pixels/scroll-register.md) for separate evidence.

The BloodNES worker converts only the rows that changed since the last frame,
like BloodNES's own window and speed test. Lemurs does the same. The untimed
check compares that picture with a full conversion after every frame.

## Count the work behind a picture

Use a count of host instructions to compare two versions of Lemurs
event-driven. A time moves with the load of the machine. The count doesn’t.

~~~sh
python3 infra/nes_work.py origin/main HEAD
~~~

Install [Valgrind](https://valgrind.org/) first. With Nix, the script borrows it
from nixpkgs. Two commits take about two minutes.

1. The script builds each commit in a private clone, with one compiler.
2. It plays 60 pictures and 120 pictures of every scene under
   [Callgrind](https://valgrind.org/docs/manual/cl-manual.html). Both runs
   contain the same startup.
3. The difference divided by 60 is the work for one picture. It covers
   everything that the timer above covers.

Two runs give the same numbers, even after a new build. Fewer instructions
don’t always take less time, so measure the speed as well.

Callgrind counts up to 1.7% more than the processor itself. Under Valgrind a
program sees an older processor, so the C library compares, copies and fills
memory with other routines.

[steps.json](steps/steps.json) holds the counts of the ten changes that made
the engine faster and of the state before them. When `main` gets the next one,
add its pull request to `STEPS` in the [script](../../infra/nes_work.py).

~~~sh
git fetch origin
python3 infra/nes_work.py --steps --time 2
~~~

It counts only programs that changed since the last record. If the compiler
changed, it counts all of them. `--time` also times the first and the last
step on an idle core, here core 2, with 10 trials of 240 frames per scene.

## Pinned sources

| Core | Source revision | Output observed on arm64 macOS |
| --- | --- | --- |
| [QuickNES](https://github.com/libretro/QuickNES_Core/tree/a3bcb8f7f30a4480d2ca20ecfcf1ab2fea995ee6) | `a3bcb8f` | RGB565, 48kHz |
| [FCEUmm](https://github.com/libretro/libretro-fceumm/tree/dac51b8e48afffb0532190972b94e4a5aea7d6f1) | `dac51b8` | XRGB8888, 48kHz |
| [Nestopia](https://github.com/libretro/nestopia/tree/f7f5868259ded630f4d6a6cb5837d11425b37864) | `f7f5868` | XRGB8888, 48kHz |
| [Mesen](https://github.com/libretro/Mesen/tree/db07fcfce64cb09e95b4c61bff39d94c457eeddb) | `db07fcf` | XRGB8888, 48kHz |

Use the original [BloodNES 1fb0938](https://github.com/AZHenley/bloodnes/tree/1fb093894b2a98ad3646dbaa3f463a1b373aadcc)
and the [four additional Rust engines](extra/). The published numbers use
unmodified core sources. The separate diagnostic experiments document
their local changes and never contribute a time.

## CI and history

Routine checks require all 231 results on each Lemurs mode and time the four built-ins for three trials of 60 frames.
The Checks workflow’s `compare_libretro` option adds all nine optional
workers, five trials of 240 frames, the complete diagnostic matrix and
the independent pixel check. Timings stay advisory.

Download the nesemu artifact to inspect the results. Each successful
push to main archives the built-in samples in [benchmark history](../).
The reader reports ratios under
<code>nesemu_cases.scene.modes.output.engine.speed_ratio</code>.
For older records it omits ratios between different outputs. Check
the workload, output, host, binaries and trial length before comparing
two revisions.
