# Measure three silent outputs in Mesen 0.9.9

**TL;DR** The patched Mesen worker skips sound mixing in all three modes, skips RGB conversion in color-code mode and skips picture writes in state-only mode.

Run the [builder](build.py) with the seven synthetic scene files in
`$SCENES`. It checks the [pinned archive](../../build_cores.py) before
applying the [patch](output.patch) to a temporary copy.

```sh
python3 benchmarks/nesemu/patched/mesen/build.py --out-dir "$OUT" --verify "$SCENES"
"$OUT/bench-mesen-patched" --describe
```

[Stock Mesen](https://github.com/libretro/Mesen/tree/db07fcfce64cb09e95b4c61bff39d94c457eeddb)
still draws and mixes when its callbacks are disabled. This worker fixes
the output mode before power-on. Audio channels keep ticking. The picture
processor still fetches tiles, evaluates sprites and detects sprite-zero hits.

| Mode | Picture buffer | RGB decoder | Mixer |
| --- | --- | --- | --- |
| State only | Untouched | Off | Off |
| NES color codes | Six-bit indices | Off | Off |
| RGB video | Native colors | XRGB8888 | Off |

The [control](check.cpp) boots the original and patched builds separately.
After interrupt 24, it compares 60 consecutive frames per mode and scene.
It checks all 2,048 RAM bytes, CPU registers, interrupt flags, cycle count,
PPU timing, status flags, bus address, read buffer and requested pixel bytes.
Both PPU buffers must retain their sentinel values in state-only mode.
The control also checks decoder counts and rejects audio from a silent run.

The [timing host](mesen.cpp) uses the [same timer](../../direct/main.c)
as the direct workers. Its name includes `patched`. These checks cover the
seven NROM scenes with a standard controller. Keep stock Mesen for accuracy
scores and games that read back pixels or use sound-dependent peripherals.
