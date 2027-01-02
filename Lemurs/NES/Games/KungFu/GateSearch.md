# Kung Fu · Thomas stops 9 px from the Giant when he misses the kick

**TL;DR** All 18 inputs without B on frame 7,340 let Thomas close to 9 px from the live Giant before a lethal hit on frame 7,353.

## Take the last step against each boss

Start from the [3:30.287 Game A run](README.md). At each checkpoint,
try every legal combination of directions and attacks for the stated
duration. Then hold the direction toward the exit. The original movie
runs separately at each checkpoint. These are post-frame RAM observations
on the one-based movie clock.

| Boss | First input | Hold | Then | Last frame checked | What happened in the 36 trials |
| --- | ---: | ---: | --- | ---: | --- |
| Staff fighter | Frame 1,769 | 1 frame | Left | Frame 1,990 | All 36 inputs knocked him out on frame 1,769. None reached the stairs by the cutoff. |
| Boomerang thrower | Frame 4,309 | 1 frame | Right | Frame 4,500 | The 18 inputs with B knocked him out on frame 4,309 and reached stairs on frame 4,481. The other 18 stopped 8 px away. |
| Giant | Frame 7,340 | 1 frame | Left | Frame 7,550 | The 18 inputs with B knocked him out on frame 7,340 and reached stairs on frame 7,529. All 18 others reached a gap of 9 px on frame 7,342. |
| Wizard | Frame 9,839 | 6 frames | Right | Frame 10,135 | Nine inputs started his vanish phase on frame 9,886. These reached a gap of 12 px on frame 9,985. The other 27 reached 13 px. |
| Mr. X | Frame 12,959 | 1 frame | Left | Frame 13,160 | The 18 inputs with B knocked him out on frame 12,961 and reached stairs on frame 13,123. All 18 others reached a gap of 17 px on frame 13,033. |

None of these 180 trials passed a live boss. A trial can repeat the
original input. The five unedited controls reached the stairs on frames
1,969, 4,481, 7,529, 10,085 and 13,123 respectively. For each control, concatenating
all 2,048 RAM bytes after each frame from the first tested input through
stair entry gave the same SHA-256 digest as the independent QuickNES
recording for that interval.

On the staff floor, the edited suffix omits [two frames of Right](Tools.md).
This explains why a knockout can match and the stairs can still be late.

### The stopping distance applies before movement

Hold Left from frame 7,340. On frame 7,341 Thomas stands at x = 288 px
and the Giant at x = 277 px. The gap of 11 px permits a step. On frame
7,342 Thomas advances 2 px to x = 286 px. He now stands **9 px** from
the Giant, who still has 24 health points. The game blocks the next step.

The [walk rule](Physics/Walk.lean) checks the old gap against 10 px.
Using 10 px as a minimum separation **after** a step would exclude these
18 legal executions. The [single-boss proof](Physics/StairGate.lean)
allows a 9 px separation.

## The Wizard disappears while Thomas stands still

Hold A alone for 6 frames from frame 9,839. Hold Right from frame 9,845.
The Wizard starts [trick 3](Decomp/Source/kungfu.s#L10410) on frame
9,886. The game sets bit 3 of his state on frame 9,902 and clears it
on frame 9,948. While that bit is set, Thomas stays at x = 1,506 px.
On frame 9,917 the Wizard moves from x = 1,522 px to x = 1,534 px.
On frame 9,985 Thomas reaches the Wizard’s old position, still 12 px
short of his new position. All nine combinations of A, B or A + B with
Left, Right or neither horizontal direction reached this minimum on the
same frame, without Up or Down.

### A removed character can look like a successful crossing

Extend the A trial through frame 10,400. Thomas has 1 health point
on frame 10,228. A hit on frame 10,229 leaves the health byte at 255.
He stays at x = 1,663 px while the Wizard stands at x = 1,680 px.
On frame 10,264 the game still reports play mode and the same life count.
Thomas’s raw coordinate jumps to 32,639.

The [slot removal routine](Decomp/Source/kungfu.s#L5281) writes
`$7F` to the high byte of his position at `$B294`. The low byte
stays `$7F`. Comparing `$7F7F` with the Wizard’s position would count a
pass. The search excludes removed and mortally wounded players from
gap measurements. It checks the stair transition separately because
a [lethal hit and stair entry](Search.md#floor-3--taking-the-knife-at-the-stairs-costs-55-frames)
can occur together.

The scalar emulator with video and the event-driven emulator with video
disabled produced the same 562-frame RAM digest for this trial,
`87ab713adbb30331cb1850fec60eb9c435aa90e45b2a92011b4ee3ed1cf8e08d`.
The corrected test reports 390 frames with both fighters alive, a
minimum separation of 12 px and no crossing.

## Delay the swap and keep 18 extra health points

The [Wizard’s double](Wizard.md) creates a different test. Keep the
same run through frame 9,788. Hold Left for 235 frames, wait 1,440
frames without pressing anything, then hold Right for 730 frames.
On frame 11,562 the Wizard moves behind Thomas. His double stands
between Thomas and the exit.

From frame 12,130 through frame 12,137 hold each legal mask in turn.
Then hold Right through frame 12,193. Each trial keeps the background
scroll at 1,472 px. Thomas reaches at most x = 1,667 px in each trial.
On every frame at least one of the two bodies stays ahead. The smallest
gap to the farther body is 13 px in all 36 trials.

| Input for 8 frames | Trials | Wizard returns to the front | Double disappears | Thomas on frame 12,193 |
| --- | ---: | --- | --- | ---: |
| Left alone | 1 trial | Frame 12,133 | Frame 12,163 | 1 health point |
| A, B or both, without Up | 18 trials | Still behind | Still present | 19 health points |
| Remaining inputs, including the original Right | 17 trials | Frame 12,134 | Frame 12,164 | 1 health point |

With A alone the Wizard reaches x = 1,603 px on frame 12,133. He
retreats to x = 1,558 px by frame 12,193. His double stays at
x = 1,680 px, and the Wizard keeps all 48 health points. The
[swap check](Decomp/Source/kungfu.s#L9422) requires the upper four bits
of Thomas’s action to be clear. The attack delays the swap, and both
bodies still matter for the walking test.

Across the five boss fights and the delayed swap, 90 of 216 trials
knocked out the boss. Of those, 54 reached the stairs before the cutoff.
None passed all live blockers or entered the stairs with a live boss.
Counting the six controls, the search advanced 42,422 branch frames
after the shared prefixes.

## Repeat the trials

Use a private copy of the [US cartridge](cartridge.json) and the
[14,256-row P1 stream](Decomp/Coverage.md#repeat-with-a-local-cartridge)
whose SHA-256 is `24e620e48508a4fecc593b56c6c349ab9aaea666c6c4882f875c48bbfb3b3ac8`.
The stream includes 1,165 neutral rows after the 13,091 recorded inputs.
The tool starts the NTSC machine with two neutral pictures. Port 2 stays
neutral. Log detailed output only in a private directory.

```sh
cargo build --locked --release -p lemurs-nes-kungfu-search --bin gate
gate=target/release/gate
"$gate" "$ROM" "$PADS" 1769 1990 1
"$gate" "$ROM" "$PADS" 4309 4500 1
"$gate" "$ROM" "$PADS" 7340 7550 1
"$gate" "$ROM" "$PADS" 9839 10135 6
"$gate" "$ROM" "$PADS" 12959 13160 1
"$gate" "$ROM" "$PADS" 9839 10400 6 1
"$gate" "$ROM" "$PADS" 9839 10400 6 1 --scalar
mkdir -p .local
SWAP="$(mktemp -d .local/double.XXXXXX)/swap.pads"
python3 - "$PADS" "$SWAP" <<'PYTHON'
from pathlib import Path
from hashlib import sha256
import sys
rows = Path(sys.argv[1]).read_bytes()[:9788]
rows += bytes([64]) * 235 + bytes(1440) + bytes([128]) * 730
assert sha256(rows).hexdigest() == "c615bd7d8edbbac33bd82e836dcd74e315cfd24159d31af8fe0d52e43458187c"
with open(sys.argv[2], "xb") as stream:
    stream.write(rows)
PYTHON
"$gate" "$ROM" "$SWAP" 12130 12193 8
```

The [search](crates/search/src/bin/gate.rs) clones the machine after the
last shared input and runs each branch in state-only mode. A final
decimal button mask or `original` selects one continuous run from
power-on. Use `--scalar` to execute with full video, and `--trace` to
print each position and timer. No states are merged. Each trial ends
on the first change of floor, departure from play, loss of a life or
the given cutoff.

For this search a living boss has the expected type in slot 5, active flag 1 and health
from 0 through 48. The knockout marker is a change from that health
range to at least 240. `behind` records a strictly passed boss in slot 5.
`past_both` also requires passing any type 8 double. `min_gap` measures
the farthest of those bodies toward the exit relative to Thomas.
A blank gap means no qualifying frame. `lethal` records the first frame
with Thomas’s health byte above 48. `retired` records the first frame
with the player-loss flag set or a position high byte of `$7F`.
`loss` records an actual decrease in the life count. Event columns use 0 when absent.
`live_stairs` checks for a living boss on both sides of a transition
to mode 3. A change inside one frame can escape this sampler.
These tests establish results only for the stated inputs and windows.
