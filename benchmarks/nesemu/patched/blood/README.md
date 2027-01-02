# BloodNES state-only timing

**TL;DR** The patched BloodNES worker skips both display planes and audio output while preserving the serialized machine state on seven NTSC benchmark cartridges.

The patch stays at BloodNES 3493200, the revision it was written for. The
[stock builder](../../build_bloodnes.py) uses a newer one and supplies the
compiler pin. The [patch](build.py) checks the exact video source before
removing the [pixel and emphasis writes](https://github.com/AZHenley/bloodnes/blob/3493200aee26d956253ea4b31cf00a8d5b92d0b1/src/video.blood#L625-L824)
from the dot, blank-span and tile paths. The picture processor still
executes tile fetches, sprite evaluation and sprite-zero hit checks.
The core’s existing silent setting clocks the audio unit without mixing
samples.

## Reproduce the check

Use the seven original benchmark images in `SCENE_DIR` and a fresh
output directory. The builder fetches Blood 0.0.25 temporarily. Pass
`--compiler PATH` to use a local copy of that version.

```sh
python3 benchmarks/nesemu/patched/blood/build.py --out-dir "$OUT" --verify "$SCENE_DIR"
"$OUT/bench-bloodnes-patched" "$SCENE_DIR/audio.nes" 240 --state
```

The untimed control builds the original core with the same host. It
checks the cartridge hashes, compares both states at interrupt 24 and
repeats the comparison after each of 240 frames. The host removes the
display planes from temporary copies and compares the remaining
serialized bytes in memory. All 1,687 comparisons matched. The patched
worker also requires empty display planes and zero audio samples.

The timer checks six RAM bytes on every frame. These results cover the
seven NROM scenes with standard controllers. Light-gun input depends on
picture data and falls outside this mode.
