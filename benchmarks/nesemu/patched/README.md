# Measure the missing outputs on patched NES emulators

**TL;DR** These nine experimental builds run the 105 speed tests that eight [stock emulators](../README.md) cannot perform under the requested output settings.

We compare each build with a fresh, unmodified TetaNES 1.0.0 on the same
NTSC scene, output and computer, an Apple M3 Max. Each row below covers all seven synthetic scenes.
The [stock results](../example/) and [correctness scores](../diagnostics/)
stay separate.

| Patched output | Engines | Tests |
| --- | --- | ---: |
| State only | BloodNES, FCEUmm, Mesen, Monsoon, Nestopia, nes-sim, x-nes, YANE | 56 |
| NES color codes | Mesen, nes-sim, YANE | 21 |
| Silent RGB | Mesen, nes-sim, YANE | 21 |
| RGB and 48kHz audio | Monsoon with its newer four-channel audio unit | 7 |

[Open the dashboard](https://lemurs.alkem.dev/docs/nes-benchmarks/patched/) ·
[Inspect the 28 charts and trial data](example/)

![Patched NES state-only throughput for the scrolling scene on an Apple M3 Max, with TetaNES at 1.00×.](example/scroll/state.svg)

Each patched output ran 10 times for 240 frames. The stock results come from
another computer, so compare ratios and not frames/s between the two.
The 105 timings used 1,050 trials. We ran TetaNES another 280 times to
set 28 baselines. The ratios compare different engines running the same
scene and output. They cannot tell us how much faster a patch made its
own engine because the original build lacks that output.

## Build and measure

Use Python 3.12+, Git, curl, tar, patch, GNU Make, C and C++ compilers, zlib
headers and the repository's Rust and Lean toolchains. Run from the root.
The [builder](build.py) downloads pinned sources and the pinned Blood
compiler. It patches temporary copies and runs the controls before releasing
the executables into a new directory.

```bash
out=$(mktemp -d)
python3 benchmarks/nesemu/patched/build.py --out-dir "$out/workers"
cargo lemurs bench-nesemu --patched-bin "$out"/workers/bench-*-patched \
  --frames 240 --rounds 10 --out "$out/results"
python3 benchmarks/nesemu/patched/check.py "$out/results"
```

Use `--group mesen` on the build command for a smaller experiment.
Only run the final coverage check on a complete set. The check matches
each measured mode to one unsupported stock row and checks the cartridge
digest for every scene. The runner rejects stock workers on the patched
path and requires the `patched` suffix on the reported identity.

## What the controls test

| Build | Check before timing |
| --- | --- |
| [BloodNES 3493200](blood/) | Compare the serialized machine after excluding both video planes. |
| [FCEUmm](fceumm/) | Protect the output planes from writes and compare registers, clocks, RAM and PPU state. |
| [Nestopia](nestopia/) | Check that the display buffer stays untouched and that the full serialized state matches stock. |
| [Mesen](mesen/) | Check the CPU, RAM, picture timing and requested pixels against stock. Compare raw colors with Lean. |
| [Four Rust cores](rust/) | Count pixel writes and audio mixes. Compare work RAM and every requested color code against stock. |
| [Monsoon audio](monsoon/) | Backport Monsoon's own audio code. Compare pixels, timing and work RAM against 0.2.5. Test two pulse channels, triangle, noise and silence. Reject DMC. |

Each timed trial starts from power-on, warms up through interrupt 24 and
checks six RAM bytes after every measured frame. The audio scene must
produce sound and the other six must stay silent. Only the AV test
accepts audio samples. The charts show the median and full range.

The timing workers run without the verification instrumentation.
Monsoon builds a cartridge catalog in an unspecified order, so rebuilding
can change its executable digest. Each report records the actual digest
and the runner verifies it again after each scene. The evidence covers
these seven cartridges and standard pads. It does not establish accuracy
on unrelated games or hardware.
