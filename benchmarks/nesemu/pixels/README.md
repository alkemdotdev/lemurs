# NES sprite colors at the right edge

**TL;DR** TetaNES 1.0.0 differed from Lean at 27,042 pixels across seven test scenes, all in the rightmost column.

![Lean draws a purple sprite pixel at x = 255 px and y = 43 px while TetaNES displays the background.](edge.svg)

**Scrolling with 64 sprites, interrupt 25.** The first difference appears at
x = 255 px, y = 43 px. Lean draws sprite color `$14`. TetaNES draws background
color `$0F`. Coordinates start at the top left. Both 32× crops show columns
246–255 and rows 41–50 with the same RGB palette.

| Scene | Pictures checked | Different pictures | Different pixels |
| --- | ---: | ---: | ---: |
| Scrolling with 64 sprites | 600 frames | 488 frames | 4,507 pixels |
| Background only | 600 frames | 0 frames | 0 pixels |
| Sprites only | 600 frames | 488 frames | 4,507 pixels |
| CPU memory loop | 600 frames | 488 frames | 4,507 pixels |
| Four sprite transfers per frame | 600 frames | 488 frames | 4,507 pixels |
| Changing the palette | 600 frames | 488 frames | 4,507 pixels |
| Four active sound channels | 600 frames | 488 frames | 4,507 pixels |

Both Lemurs Rust engines matched Lean at every pixel. The six scenes with
sprites repeat the same sprite motion. The [results](results.json) include
each cartridge hash, the hash of Lean’s color codes and the first difference.

## Check the column index

The NES draws x = 0 px on dot 1 and x = 255 px on dot 256.
TetaNES [marks sprite positions](https://github.com/lukexor/tetanes/blob/515b40f50af02a0399aac0efc02f86c80e7bf015/tetanes-core/src/ppu.rs#L1616-L1620)
by dot in a 256-entry array. The marked range stops before index 256.
On the last dot, the [lookup](https://github.com/lukexor/tetanes/blob/515b40f50af02a0399aac0efc02f86c80e7bf015/tetanes-core/src/ppu.rs#L1020-L1035)
[wraps to index 0](https://github.com/lukexor/tetanes/blob/515b40f50af02a0399aac0efc02f86c80e7bf015/tetanes-core/src/memory.rs#L1028-L1034).

In a separate local build we indexed that array by x throughout. The writer
started at `x`, and the two readers used `cycle - 1`. We left the sprite-zero
hit rule unchanged. All 4,200 frames then matched Lemurs native.
The [speed tests](../) use the unmodified release. This experiment
isolates a software difference. We have no physical capture for this scene.

## Reproduce the comparison

From the repository root, run

```sh
out=$(mktemp -d)
cargo run --locked --release -p bench-nesemu --example pixel-check -- --out "$out/check"
diff -u benchmarks/nesemu/pixels/results.json "$out/check/results.json"
diff -u benchmarks/nesemu/pixels/edge.svg "$out/check/edge.svg"
```

To see just the first picture of each scene, add `--frames 1` to the
Rust command. The [checker](../../../Lemurs/NES/crates/bench-nesemu/examples/pixel-check.rs)
starts each [cartridge](../../../Lemurs/NES/BenchScene.lean) from power-on,
holds A on controller one and waits for interrupt 24. It checks the six RAM
markers and compares all 61,440 color codes per frame before RGB conversion.
These scenes leave color emphasis off. The comparison runs outside the timer.
