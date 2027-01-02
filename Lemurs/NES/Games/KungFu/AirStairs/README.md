# Kung Fu · Verify the two knife jumps and their stair times

**TL;DR** Both jumps start the climb at y = 116 px, so Thomas takes seven rises instead of nine and clears Game A 33 frames sooner than the 3:30.287 run.

## Compare the same floor on the same clock

[Play both comparisons](../articles/air-stairs.astro). Each frame is one
completed movie row, counted from 1 after two neutral startup pictures.
The second controller stays neutral. Playback uses the recorded NTSC
rate of 3,579,546 / 59,561 frames per second at 1×.

| Floor | Walk | Jump | First frame | Last frame |
| --- | --- | --- | ---: | ---: |
| 3 | 3:30.287 | 3:29.921 | Frame 7,432 | Frame 8,465 |
| 1 | 3:29.921 | 3:29.738 | Frame 1,884 | Frame 2,907 |

The first-floor inputs in the 3:29.921 and 3:30.287 runs are identical.
We check those captures against the same original sheets. In the two-jump
run the first-floor gain moves the floor 3 inputs forward by 11 frames.
Thus the floor 3 collision shown at frame 7,551 occurs at frame 7,540
in the final run. See the [three complete timelines](../splits.json)
under `Skim`, `AirStairs` and `DoubleStairs`.

## Rebuild the gameplay clips

Use Node 24, Rust, `dwebp` and the [US cartridge](../cartridge.json).
Set `ROM` to your image and `WALK` to the private 3:30.287 P1 stream.
The article exports the two full button sequences. Set `SINGLE` to the
3:29.921 P1 file and `DOUBLE` to the 3:29.738 file. The digests in
[splits.json](../splits.json) identify all three. Pick a fresh job name.

```sh
umask 077
job=air-comparison
game=Lemurs/NES/Games/KungFu
cargo build --release --locked -p lemurs-nes-kungfu-search --bin capture
target/release/capture "$ROM" "$WALK"   "$job" ground   7432 8465
target/release/capture "$ROM" "$SINGLE" "$job" jump     7432 8465
target/release/capture "$ROM" "$SINGLE" "$job" previous 1884 2907
target/release/capture "$ROM" "$DOUBLE" "$job" first    1884 2907
node "$game/AirStairs/export.ts" "$job" --check
```

The [exporter](export.ts) checks the input and RGBA digests, clip boundaries,
clock, and every button in [the player](clock.ts). It compares the original
frames with the existing [sheet collection](../frames/index.json).
For the two new clips it checks the 33 lossless WebP sheets against
2,058 native 256 px × 240 px pictures. Each sheet holds up to 64 pictures,
left to right and then top to bottom. The last sheet keeps all unused cells
transparent black. To regenerate, run without `--check` in a copy without
the `sheets` directory. This also needs `cwebp`.

## Separate the stair state from the picture

After each update, read the phase at `$60`, the phase flag at `$053B` and
Thomas’s Y coordinate at `$B6`. The phase changes to 3 when scrolling ends.
The flag changes to 1 when climbing starts. The first change of 8 px in Y
comes 4 frames later. Phase 4 begins on the next height check after Y
falls below 64 px. The loaded floor at `$5F` changes later.

| Event | Walk on floor 1 | Jump on floor 1 | Walk on floor 3 | Jump on floor 3 |
| --- | ---: | ---: | ---: | ---: |
| Stairs | Frame 1,969 | Frame 1,996 | Frame 7,529 | Frame 7,551 |
| End scroll | Frame 2,072 | Frame 2,177 | Frame 7,631 | Frame 7,725 |
| Start climb | Frame 2,146 | Frame 2,178 | Frame 7,705 | Frame 7,726 |
| First rise | Frame 2,150 | Frame 2,182 | Frame 7,709 | Frame 7,730 |
| Last rise | Frame 2,342 | Frame 2,326 | Frame 7,901 | Frame 7,874 |
| Bonus | Frame 2,366 | Frame 2,350 | Frame 7,925 | Frame 7,898 |
| Next floor loads | Frame 2,885 | Frame 2,874 | Frame 8,444 | Frame 8,422 |

Both jumped entries have a health byte of 255, indicating a lethal hit.
The remaining lives stay at 3. This lies outside the ordinary
[bonus equations](../Model.lean). The [stair routine](../crates/search/src/frame/bonus.rs)
handles the offset wrap and height checks directly. The timing claims
above come from replays. The pictures can display an older game state.
The [browser checks](../../../../../site/tests/kungfu-air.spec.ts)
compare decoded pixels against independent capture digests and verify
both controller panels on the jump and release frames.
