# Skip framebuffer writes in Nestopia

**TL;DR** The patched Nestopia worker runs all seven NTSC NES scenes in state-only mode and checks six RAM bytes per frame.

[Stock Nestopia](https://github.com/libretro/nestopia/tree/f7f5868259ded630f4d6a6cb5837d11425b37864)
still writes a picture when the host passes a null video target.
[The patch](headless.patch) drops the final stores for visible pixels,
the last pixel on each line and the blank backdrop. It keeps the tile
fetches, sprite counters, sprite-zero hits and CPU-visible video timing.
The [host](state.cpp) passes null sound to select Nestopia’s
[SyncOff path](https://github.com/libretro/nestopia/blob/f7f5868259ded630f4d6a6cb5837d11425b37864/source/core/NstApu.cpp#L857-L884).

## Compare the patched core with stock

Run these commands from the repository root. The build requires the
[core tools](../../README.md#reproduce-the-13-engine-comparison) and `patch`.

```sh
out=$(mktemp -d)
lake build bench-nesemu-lean
for scene in scroll background sprites cpu dma palette audio; do
  .lake/build/bin/bench-nesemu-lean image "$scene" "$out/$scene.nes"
done
python3 benchmarks/nesemu/patched/nestopia/build.py --out-dir "$out" --verify "$out"
"$out/bench-nestopia-patched" "$out/scroll.nes" 240 --state
```

The builder verifies the archive against the [stock pin](../../build_cores.py)
and patches a temporary copy. `--verify` runs each scene from power-on
through interrupt 24 and then 600 more frames.

- The [control](control.cpp) fills the screen with a marker before every
  frame. Stock replaces every marker after warmup. The patched core
  must leave all 61,440 markers intact, including during warmup.
- Compare the monotonic CPU clock and uncompressed Nestopia save data
  after each frame. The traces stay in memory.
- A [probe-only assertion](verify-audio.patch) checks that the audio unit
  skips sample generation. The timed worker uses Nestopia’s original audio unit.

The evidence covers the seven standard-pad benchmarks. Devices that read
display pixels, including light guns, need a rendered picture.

Nestopia and the upstream changes in the patches use
[GPL-2.0-or-later](https://github.com/libretro/nestopia/blob/f7f5868259ded630f4d6a6cb5837d11425b37864/README#L34-L42).
