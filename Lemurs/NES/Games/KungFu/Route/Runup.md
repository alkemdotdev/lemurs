# Kung Fu · Six backward jumps change when to release Left before Mr. X

**TL;DR** After six jumps facing right, release Left on frame 12,800 to tie the 3:30.287 clear, because the original release on frame 12,804 falls on an animation change and Mr. X ducks under the kick.

On the way to the last fight, Thomas can leap toward the stairs while
facing the enemies behind him. The [jump routine](../Decomp/Source/kungfu.s#L3235)
keeps the previous walking direction. The [enemy routine](../Decomp/Spawns.md)
uses his facing to pick a side for the next fighter. On frame 12,026 a
fighter enters 138 px behind Thomas in this run. In the original recording
a fighter arrives 138 px ahead of him.

## Face right while moving left

Start with the [3:30.287 recording that turns right for 2 frames](../Tools.md).
Keep every input through frame 11,900. Count completed input rows from 1.
Hold Left from frame 11,901 through frame 12,840 except for these changes.
Each entry replaces the input for one frame. Up + Right launches a jump.
Left + B kicks toward the right while Thomas continues to travel left.

| Jump | Up + Right | Left + B |
| --- | ---: | ---: |
| 1 | Frame 11,987 | Frame 12,008 |
| 2 | Frame 12,145 | Frame 12,168 |
| 3 | Frame 12,232 | Frame 12,255 |
| 4 | Frame 12,315 | Frame 12,338 |
| 5 | Frame 12,359 | Frame 12,369 |
| 6 | Frame 12,612 | Frame 12,634 |

On frame **12,800**, release every button. Return to Left on the next
frame. Keep the original inputs from frame 12,841 through the rescue.

## An earlier arrival lets Mr. X duck

The original jumps and the new jumps bring Thomas to the same position
on frame 12,803 if we keep holding Left. The two walking animations are
out of step. Only the original recording accepts the release on frame
12,804. Moving the release to frame 12,800 restores the timing.

| Check | Original | Six jumps, release on frame 12,804 | Six jumps, release on frame 12,800 |
| --- | ---: | ---: | ---: |
| X on frame 12,803 | 401 px | 401 px | 402 px |
| Walking fraction on frame 12,803 | 128/256 px | 128/256 px | 96/256 px |
| Saved and current animation steps on frame 12,803 | 1 and 1 | 1 and 0 | 1 and 0 |
| Walk requested on frame 12,804 | None | Left | Left |
| First attack by Mr. X | Frame 12,905 | Frame 12,904 | Frame 12,905 |
| First damage to Mr. X | Frame 12,907 | Frame 12,965 | Frame 12,907 |
| Final stairs | Frame 13,123 | Life lost on frame 13,617 | Frame 13,123 |

We tried every single release from frame 12,800 through frame 12,840
after the six jumps. The game sampled a neutral controller on all 41
trials. On 7 releases, starting at frame 12,804 and recurring every 6
frames, the saved step at `$036E` differed from the current step at
`$68`. The [dispatch check](../Decomp/Dispatch.md) skipped the handler
that would have cleared `$67`. All 7 trials lost a life. The other 34
tied the original stair time. We verified the **visible finish** for the
frame 12,800 release separately.

Taking one extra step lets Mr. X attack on frame 12,904. He ducks.
His target starts at y = 161 px and the kick ends at y = 152 px.
[The first attack](Phase.md) depends on the random state when he gets
within range. The first promising earlier jump kick in that model needs
7 extra steps before the encounter. We have no input that achieves this.
After the recorded first hit, [the retreat limit](Retreat.md) puts
sub-3:30 out of reach under ordinary movement and timer assumptions.

## Repeat the approach search

Set `ROM` to the pinned US image and `MOVIE` to the two-frame turn BK2
or its complete controller stream. The BK2 ends early. The checker appends
neutral rows to reach 14,256 and verifies the full input digest in
[the split data](../splits.json). Run from the repository root.

```sh
cargo build --release --locked -p lemurs-nes-kungfu-search --bin mrx_runup
target/release/mrx_runup "$ROM" "$MOVIE" find 6
target/release/mrx_runup "$ROM" "$MOVIE" verify
mkdir -p .local
out=$(mktemp -d .local/mrx.XXXXXX)
target/release/mrx_runup "$ROM" "$MOVIE" save "$out/six.pads"
cargo lemurs replay nes/kungfu --rom "$ROM" --movie "$out/six.pads" --engine native
```

The [search](../crates/search/src/bin/mrx_runup.rs) walks left until a
grab, hit or unexpected mode change. It tries a launch on that row and
the previous 109 rows, after the previous jump lands. Both directions
are available. It tries one kick 10 to 26 updates after launch and a
no-kick control. Failed launches, ignored kicks and contacts drop out.
Each surviving jump must land by frame 12,803.

After landing, hold Left again. Keep a candidate only if the new obstruction
comes at least 6 frames after the old one and at least 14 frames after
landing. Group by the new obstruction row and the four state and kind
bytes at `$80–$83` and `$87–$8A`. Keep the first candidate per group.
Favor at least 19 frames before contact, later obstructions and earlier landings.
Retain at most 6 groups per round. These cuts can discard useful inputs.

On the fast engine, the six rounds produced 2, 8, 16, 12, 12 and 4
groups before trimming. After 2,041,985 emulator steps beyond the
shared start, a path cleared the approach. The unreleased path reached
x = 401 px with a fraction of 128/256 px on frame 12,803.
`verify` compares the unchanged recording with the 41 single releases.
`save` writes only the pinned frame 12,800 route to a new file.
These checks keep both ports and timing on the [ordinary category](../Baseline.md).

Two fresh QuickNES video replays of the saved route agreed on all 14,256
RAM samples. The READY sign disappeared on frame 487. The last enemy
region went from 271 foreground pixels to zero on frame 13,125 and stayed
empty on the next two frames. The rescue card matched on frame 13,865.
The Lemurs replay grader returned the same 12,638 elapsed frames.
The input SHA-256 is
`6a7344ebf85a517e77cb1c4f21f2dbe127b0290046e78bfb0961dd48a3640635`.
