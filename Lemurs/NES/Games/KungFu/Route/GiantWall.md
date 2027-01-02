# Kung Fu · The live Giant stops Thomas 40 pixels from the stairs

**TL;DR** Thomas can walk to x = 120 px while the Giant still has all 48 health points, reaching the exact limit of the ordinary movement model.

On floor 3 the stairs start at x = 80 px. Keep the Giant close enough to
attack, give him room to retreat and follow him left. At x = 111 px he
stops retreating. A two-pixel step then brings Thomas to within 9 px.

| Completed input row | Thomas | Giant | Gap | Thomas’s saved fraction |
| --- | ---: | ---: | ---: | ---: |
| Frame 7,820 | 123 px | 112 px | 11 px | 192/256 px |
| Frame 7,821 | 122 px | 112 px | 10 px | 224/256 px |
| Frame 7,822 | 122 px | 111 px | 11 px | 224/256 px |
| Frame 7,823 | 120 px | 111 px | 9 px | 0/256 px |
| Frame 7,830 | 120 px | 111 px | 9 px | 0/256 px |

## One blocked step saves the carry

The [walk scan](../Decomp/Source/kungfu.s#L3493) runs before the Giant
moves. On frame 7,822 it reads the 10 px gap from frame 7,821. The Giant
blocks the step. Thomas keeps 224/256 px. The Giant then moves left
by 1 px, opening the gap to 11 px.

On frame 7,823 Thomas can move. Adding 32/256 px gives a whole pixel
on top of the ordinary 1 px step. That puts him 9 px away. Hold Left
for another 7 frames. Thomas stays at x = 120 px with 21 health points.
The Giant still has 48.

For a live Giant, [the Lean proof](../Physics/StairGate.lean) requires
x ≥ 111 px for the boss and a gap of at least 9 px. This replay attains
both at once. An earlier position would need an update outside the
[model assumptions](../BossBarrier.md), such as a displacement outside
the normal walk. This experiment ends during play. It does not establish
a faster finish.

## Repeat the approach from power-on

Use the US NTSC image and the [two-frame turn recording](../Tools.md)
from the 3:30.287 clear. The [Rust example](../crates/search/examples/giant_wall.rs)
checks the original input digest, replaces frames 7,253 through 7,830
and checks the changed prefix digest. Each row in `EDITS` gives the
first frame and the buttons to hold until the next change. Press
Down + Right on frame 7,745, Right on frame 7,748 and Left from frame
7,753 through frame 7,830. Port 2 stays neutral.

```sh
cargo test --release --locked -p lemurs-nes-kungfu-search --example giant_wall
cargo run --release --locked -p lemurs-nes-kungfu-search --example giant_wall -- "$ROM" "$MOVIE"
```

We selected an approach with a heuristic search. Every 4 frames the
search favored a gap near 32 px and kept up to 46 candidates. We then
varied the last turn and removed redundant inputs. That selection can
discard useful moves. The example replays the resulting inputs on the
NES engine from power-on. It verifies the Giant’s slot, health, side,
cached distance and both fighters’ position bounds from frame 7,252
through frame 7,830.
