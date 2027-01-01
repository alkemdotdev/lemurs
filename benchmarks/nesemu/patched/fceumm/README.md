# FCEUmm skips both NES video planes in state-only mode

**TL;DR** The patched FCEUmm worker passes all seven NTSC scenes with read-only color and emphasis buffers and matches the stock core on 4,403 frame boundaries.

The [stock skip flag](https://github.com/libretro/libretro-fceumm/blob/dac51b8e48afffb0532190972b94e4a5aea7d6f1/src/fceu.c#L369-L387)
returns a null image but still draws the frame. The [PPU patch](state.patch)
keeps tile fetches, scrolling and sprite evaluation. Only the eight positions
under sprite zero need background opacity for the CPU-visible hit flag. A
separate control that discarded that information changed the scrolling
scene's status from `$60` to `$20` on frame 6.

## Build and compare

Use the seven original [benchmark scenes](../../README.md). From the
repository root, run

```sh
out=$(mktemp -d)
for scene in scroll background sprites cpu dma palette audio; do
  lake exe bench-nesemu-lean image "$scene" "$out/$scene.nes"
done
python3 benchmarks/nesemu/patched/fceumm/build.py --out-dir "$out" --verify "$out"
"$out/bench-fceumm-patched" "$out/scroll.nes" 240 --state
```

The build checks the pinned upstream archive, links a stock control and
rebuilds the PPU in a temporary directory. It leaves the stock worker intact.

- Each [control](verify.c) observes the 29 startup frames and 600 subsequent
  frames. Compare CPU registers, clock, work RAM, PPU registers, nametables,
  sprite memory, palette and scroll latches.
- The stock control checks that frame drawing overwrites both sentinel
  planes. The patched control maps both planes read-only before emulation.
  These checks run outside the timer.
- The timed worker uses the shared [direct host](../../direct/main.c).
  It checks six RAM bytes on every measured frame, rejects fallback rendering
  and requires zero audio samples.

This experiment covers the seven NTSC NROM-256 scenes with standard pads.
It does not establish equivalence on other cartridges. The patch targets
[FCEUmm dac51b8](https://github.com/libretro/libretro-fceumm/tree/dac51b8e48afffb0532190972b94e4a5aea7d6f1),
which ships under [GPL-2.0-or-later](https://github.com/libretro/libretro-fceumm/blob/dac51b8e48afffb0532190972b94e4a5aea7d6f1/src/ppu.c#L1-L20).
