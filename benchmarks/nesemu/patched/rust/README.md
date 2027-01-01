# Skip unused NES output in four patched Rust engines

**TL;DR** These experimental builds add eight output modes across seven scenes while keeping each emulator’s CPU, graphics timing and audio clocks running.

| Upstream version | Added timings | Change |
| --- | --- | --- |
| [x-nes 0.1.2](https://crates.io/crates/x-nes/0.1.2) | State | Disable the pixel store before reset. Reading the reset vector already produces five pixels. Use the existing 0Hz sample setting. |
| [Monsoon 0.2.5](https://crates.io/crates/monsoon-core/0.2.5) | State | Gate both the visible and forced-blank picture writes. Keep palette reads and sprite timing. This build still has no audio unit. |
| [YANE 1.1.11](https://crates.io/crates/yane/1.1.11) | State, color codes, RGB | Skip mixing and queuing samples. State mode also skips writing the output plane. |
| [nes-sim 0.4.0](https://crates.io/crates/nes-sim/0.4.0) | State, color codes, RGB | Bypass mixing after channel and DMA updates. State mode skips both background and sprite output stores. |

## Build and check

Run from the repository root with Git, Python 3.12+ and the pinned Rust
and Lean toolchains. Use an empty directory. The [builder](build.py)
checks archive hashes against [Cargo.lock](../../extra/Cargo.lock), patches
temporary copies and writes only `bench-*-patched` executables to the output
directory. It leaves the original crates and stock executables intact.

```bash
out=$(mktemp -d)
lake build bench-nesemu-lean
for scene in scroll background sprites cpu dma palette audio; do
  .lake/build/bin/bench-nesemu-lean image "$scene" "$out/$scene.nes"
done
python3 benchmarks/nesemu/patched/rust/build.py --out-dir "$out" --verify "$out"
"$out/bench-yane-patched" --describe
"$out/bench-yane-patched" "$out/audio.nes" 240 --state
```

For each scene, `--verify` boots each pinned registry core and captures 304
frames. That covers the maximum 64-frame warm-up plus 240 measured frames.
The [audit](audit.rs) compares all 2,048 work RAM bytes on every frame and
all 61,440 color indices when video is on. It checks three paths against
the original core.

- **Full output** exercises the pixel and mixer counters. Monsoon has only a pixel counter.
- **Silent video** must write the same number of pixels and mix zero samples.
- **State only** must write zero pixels and mix zero samples, including reset.

Timing builds omit counters. Use the [benchmark protocol](../../README.md)
for repeated timings and the matching TetaNES baseline. These checks apply to
the seven benchmark cartridges. They do not establish general equivalence.

The patch files contain small changes against the pinned projects. Upstream
licenses are MIT for YANE and nes-sim, MIT or Apache-2.0 for x-nes and
Apache-2.0 for Monsoon. The stock [worker notes](../../extra/) link the
original output paths.
