# Kung Fu · Pressing A one frame earlier lets the Wizard vanish

**TL;DR** Move A from frame 9,803 to frame 9,802 and the second punch lands 2 frames earlier, leaving 2 updates on the Wizard’s counter when he checks it.

Both attempts use the same 3:29.372 recording up to frame 9,801.
Only the A button changes. Both controllers match again from frame
9,804 through the end. Row 1 follows two neutral startup pictures.

The first hit lands on frame 9,789. The game sets the 16-update timer
on frame 9,790. On each hit the [damage routine](../../Decomp/Source/kungfu.s)
at `$C476` updates health. The Wizard checks the counter at `$D138` on
the next update. The earlier attempt reaches `$D143` on frame 9,804
with 2 ticks left. It starts the disappearance. The original reaches
the check on frame 9,806 with zero ticks left. The Wizard stays in place.

| Completed row | A on frame 9,803 | A on frame 9,802 |
| --- | --- | --- |
| Frame 9,805 | 23 HP · Second hit | 23 HP · Trick already started |
| Frame 9,829 | 10 HP · Third hit | 23 HP · Hidden |
| Frame 9,838 | Knocked out · 5,000 points visible | 23 HP · Hidden |

HP means health points after the update. The [comparison](../Vanish.astro)
shows a 96 px × 96 px crop at x = 96 px, y = 96 px from each original
256 px × 240 px picture. The sheet retains all six full pictures.
On frame 9,805 only 3 of the 9,216 pixels in each crop differ. The table describes this
fight only.

## Check the six pictures

From the Lemurs root, set `ROM` to the local NTSC US image and `PADS`
to the downloaded 3:29.372 controller input. Use a fresh job name.

```sh
set -e
umask 077
job=vanish-check
mkdir -p ".local/kungfu/$job"
trial=".local/kungfu/$job/early.pads"
python3 - "$PADS" "$trial" <<'PY'
from hashlib import sha256
from pathlib import Path
import sys
p = bytearray(Path(sys.argv[1]).read_bytes())
assert sha256(p).hexdigest() == 'e46655e7808ef08e9f990561997392db9ac8449c4d83b87b076144a32a2a0f49'
assert p[9801:9803] == bytes([0, 1])
p[9801:9803] = bytes([1, 0])
assert sha256(p).hexdigest() == 'f40fad3621355dbcfd334085544f8eeb6b8074e596c50726137b4f7b3e821752'
with open(sys.argv[2], 'xb') as out:
    out.write(p)
PY
cargo build --release --locked -p lemurs-nes-kungfu-search --bin capture
target/release/capture "$ROM" "$PADS" "$job" fast 9783 9910
target/release/capture "$ROM" "$trial" "$job" early 9783 9910
python3 - ".local/kungfu/$job/raw" <<'PY'
from hashlib import sha256
from pathlib import Path
import subprocess, sys
raw = Path(sys.argv[1])
pair = [(raw / name / 'frames.rgba').read_bytes() for name in ['fast','early']]
pixels = b''.join(clip[i:i+1024] for frame in (9805,9829,9838)
                  for y in range(240) for i in [((frame-9783)*240 + y)*1024] for clip in pair)
assert sha256(pixels).hexdigest() == 'cc96cea1aed5acdfb9420e132fcfb6ccdc6c0078c06d7923739f2c8e68697f4a'
sheet = 'Lemurs/NES/Games/KungFu/First330/Vanish/vanish.webp'
decoded = subprocess.check_output(['dwebp','-quiet','-pam','-o','-',sheet])
assert decoded.split(b'ENDHDR\n', 1)[1] == pixels
print('All six native pictures match.')
PY
```
