# Kung Fu · Take a knife in midair after beating the Giant on frame 7,332

**TL;DR** A 17-frame release and a jump put Thomas on the floor 3 stairs with the knife, saving 33 frames against the same early knockout and 22 frames against the 3:30.287 replay.

| NTSC Game A | Original | Earlier kick | Earlier kick and knife |
| --- | ---: | ---: | ---: |
| Giant falls | Frame 7,340 | Frame 7,332 | Frame 7,332 |
| Stair entry | Frame 7,529 | Frame 7,534 | Frame 7,551 |
| Floor 4 loads | Frame 8,444 | Frame 8,455 | Frame 8,422 |
| Visible exit after Mr. X | Frame 13,125 | Frame 13,136 | Frame 13,103 |
| Rescue appears | Frame 13,865 | Frame 13,876 | Frame 13,843 |
| Elapsed from frame 487 | 12,638 frames | 12,649 frames | 12,616 frames |
| First clear | 3:30.287 | 3:30.470 | **3:29.921** |

The [3:29.372 route](../Search.md#turn-right-in-the-floor-3-jump)
uses a different fight. The Giant falls on frame 7,323. Thomas faces
right during the last jump and takes the stairs on frame 7,515.
Floor 4 loads on frame 8,389, 22 frames ahead of the 3:29.738 run below.

## Wait for the second knife

Start with the [two-frame turn recording](../Tools.md) and the pinned US
cartridge. Count completed P1 input rows from 1, including lag. On this
clock the first row follows two neutral startup pictures. Keep P2 neutral.

1. Keep the original through frame 7,315. Release all buttons on frames
   7,316 and 7,317. Press Right on frame 7,318.
2. Hold Left from frame 7,319 through frame 7,457. Add Up on frame 7,322
   and B on frame 7,332, each for 1 frame. The kick defeats the Giant.
   The first knife hits on frame 7,361 and leaves 1 health point.
3. Release all buttons on frames 7,458 through 7,474. Hold Left from
   frame 7,475 through frame 7,551. Add Up on frames 7,529 and 7,530.
4. Release everything from frame 7,552 through frame 8,422. Resume the
   original at its frame 8,445 on the new frame 8,423. Keep the suffix
   unchanged.

For the earlier-kick control, keep holding Left after frame 7,457 through
frame 7,534. Skip the jump. Release everything from frame 7,535 through
frame 8,455. Resume original frame 8,445 on frame 8,456.

## The hit changes the height of the climb

The [ordinary calculation](Giant.md) assumes the normal approach to the
stairs. Here the game enters stair mode just before the second knife
lands. The [lethal hit](../Decomp/Source/kungfu.s#L7740) moves Thomas
4 px to the right and 8 px down. At the end of frame 7,551 his position
is x = 84 px, y = 116 px. His health byte reads 255. Stair mode
continues without consuming a life.

The [climb](../Decomp/Source/kungfu.s#L2098) moves Thomas up 8 px every
24 frames until y is below 64 px. From 116 px he needs 7 rises to reach
60 px. A normal 135 px start needs 9 rises to reach 63 px. That removes
48 frames of climbing. The altered scroll and bonus clocks also affect
the load. In the matched early-kick pair, the 17-frame delay at the
stairs becomes a 33-frame gain at floor 4.

## Verify the full replay separately from the search

We used the headless game translation to vary a single release and a
2-frame jump after the earlier knockout. Start the release on any frame
from 7,375 through 7,513 and hold it for 1 to 36 frames. Let the estimated
arrival be frame 7,534 plus the release length. Keep the release if
Left resumes at least 16 frames before that estimate. Start the jump
14 to 28 frames before the estimate, on or after the return to Left. Continue holding
Left and check through 4 frames past the estimate.

| First outcome | Schedules |
| --- | ---: |
| Ordinary stair entry | 57,343 |
| Lethal hit on entry | 510 |
| Negative health before entry | 16,049 |
| Unresolved by the limit | 150 |
| Total | 74,052 |

Among the 510 simultaneous hits, 47 loaded floor 4 on frame 8,422.
They entered on frames 7,549 through 7,551. This is a bounded search
over one knockout and one family of inputs. Other routes remain open.

We replayed both edited P1 streams from power-on through the visible exit
and rescue with the fast NES engine and the [video checker](../Frame.md).
The checker observed the timings in the table. The search did not
grade the 74,052 schedules as completed runs.

| P1 stream | Rows | SHA-256 of the complete P1 bytes |
| --- | ---: | --- |
| Earlier kick | 14,267 rows | `d9bef913d6d85dd067bdf22b4576d25dffb3fea2a6f9962f57645cd61c39a29d` |
| Earlier kick and knife | 14,234 rows | `2a7a451c2b8d196ee9a0e840b448eccd135b789e5ab3fd9b505886c7f65f3ed1` |

With the original P1 bytes in `BASE`, run these commands from the
repository root. They create private files in a fresh directory.

```sh
mkdir -p .local
out=$(mktemp -d .local/giant.XXXXXX)
python3 - "$BASE" "$out" <<'PY'
import hashlib, pathlib, sys
base = pathlib.Path(sys.argv[1]).read_bytes()
assert hashlib.sha256(base).hexdigest() == "24e620e48508a4fecc593b56c6c349ab9aaea666c6c4882f875c48bbfb3b3ac8"
for knife, stairs, load in [(False, 7534, 8455), (True, 7551, 8422)]:
    rows = bytearray(base[:7315]) + bytearray([64]) * (stairs - 7315)
    rows[7315:7318] = bytes([0, 0, 128])
    rows[7321], rows[7331] = 80, 66
    if knife:
        rows[7457:7474] = bytes(17)
        rows[7528:7530] = bytes([80, 80])
    rows += bytes(load - stairs) + base[8444:]
    name = "knife" if knife else "control"
    print(name, len(rows), hashlib.sha256(rows).hexdigest())
    with (pathlib.Path(sys.argv[2]) / (name + ".pads")).open("xb") as f:
        f.write(rows)
PY
cargo build --release --locked -p lemurs-nes-kungfu-search --bin frame-check
for name in control knife; do
  target/release/frame-check "$ROM" "$out/$name.pads" --video
done
```

## Use the same trick on floor 1 to finish in 3:29.738

The [airborne hit after the staff fight](Staff.md) brings floor 2
forward by 11 frames. Keep that earlier start and take the knife after
the Giant. The clocks above belong to the isolated floor 3 experiment.
Once the two routes are joined, the Giant falls on **frame 7,321** and
Thomas enters the floor 3 stairs on **frame 7,540**.

| Checkpoint | Earlier Giant and knife | Both airborne hits |
| --- | ---: | ---: |
| Floor 2 loads | Frame 2,885 | Frame 2,874 |
| Floor 4 loads | Frame 8,422 | Frame 8,411 |
| Mr. X falls | Frame 12,939 | Frame 12,928 |
| Visible exit | Frame 13,103 | Frame 13,092 |
| Rescue card | Frame 13,843 | Frame 13,832 |
| Elapsed from frame 487 | 12,616 frames | **12,605 frames** |

Reuse the private output directory from the previous command.
This version kicks in the air on the first floor.

```sh
python3 - "$out" <<'PY'
from hashlib import sha256
from pathlib import Path
import sys

directory = Path(sys.argv[1])
giant = (directory / "knife.pads").read_bytes()
assert sha256(giant).hexdigest() == "2a7a451c2b8d196ee9a0e840b448eccd135b789e5ab3fd9b505886c7f65f3ed1"
both = bytearray(giant[:1934]) + bytes(27) + bytes([64]) * 35
both[1965:1967] = bytes([80]) * 2
both[1987:1989] = bytes([66]) * 2
both += bytes(2874 - len(both)) + giant[2885:]
assert sha256(both).hexdigest() == "cd52ef70a10fce2dbaf3e701e6b36de1d2660856322190664085caaf3fbac73c"
with (directory / "both.pads").open("xb") as handle:
    handle.write(both)
PY
target/release/frame-check "$ROM" "$out/both.pads" --verify
```

The scalar and fast engines agreed on all 14,225 pictures, including two
neutral startup pictures and 53 returns to video. The controller stream
has 14,223 rows. Both hits produce a health byte of 255 at the stairs.
Thomas keeps his lives through the first rescue. These branches fall
outside the ordinary bonus model on floors 1 and 3.
