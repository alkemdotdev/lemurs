# Kung Fu · Turn right on frame 7,493 to take the knife four frames later

**TL;DR** Holding Up + Right on frame 7,493 delays lethal contact until the game takes the stairs on frame 7,515, while Up + Left costs Thomas a life.

Both recordings hold Up + Right on frame 7,494 and have the same remaining
inputs. The [jump rule](../../Physics/Knife.lean) gives a high knife fewer
horizontal positions that count as hits when Thomas turns right. It can
still hit him in midair. These are post-update readings from the two
cold-start captures, with world X and screen Y in pixels.

| Frame | Up + Right | Up + Left |
| --- | --- | --- |
| 7,493 | x = 104 px, y = 132 px, 9 HP | Same position and health |
| 7,511 | x = 84 px, y = 108 px, 9 HP | x = 88 px, y = 116 px, lethal hit |
| 7,515 | x = 76 px, y = 116 px, stairs | x = 88 px, y = 115 px, still in play |
| 7,728 | Climbing, 3 lives | Restart, 2 lives |

HP means health points. The [damage routine](../../Decomp/Knife.md) sets
the health byte to 255 after lethal damage. The [picture](../Turn.astro)
can still show a previous pose.

## Rebuild the eight pictures

From the Lemurs root, supply the US image as `ROM` and the
[reverse jump input](../README.md) as `PADS`. Choose a new job name.
Both captures include two neutral startup pictures before row 1.

```sh
set -e
umask 077
job=turn-proof
mkdir -p ".local/kungfu/$job"
miss=".local/kungfu/$job/miss.pads"
python3 - "$PADS" "$miss" <<'PY'
from hashlib import sha256
from pathlib import Path
import sys
p = bytearray(Path(sys.argv[1]).read_bytes())
assert sha256(p).hexdigest() == 'e46655e7808ef08e9f990561997392db9ac8449c4d83b87b076144a32a2a0f49'
assert p[7492:7494] == bytes([144,144])
p[7492] = 80
with open(sys.argv[2], 'xb') as out:
    out.write(p)
PY
cargo build --release --locked -p lemurs-nes-kungfu-search --bin capture
target/release/capture "$ROM" "$PADS" "$job" pass 7490 7736
target/release/capture "$ROM" "$miss" "$job" miss 7490 7736
python3 - ".local/kungfu/$job/raw" <<'PY'
from hashlib import sha256
from pathlib import Path
import subprocess, sys
raw = Path(sys.argv[1])
pair = [(raw / name / 'frames.rgba').read_bytes() for name in ['pass','miss']]
pixels = b''.join(clip[i:i+1024] for frame in (7493,7511,7515,7728)
                  for y in range(240) for i in [((frame-7490)*240 + y)*1024] for clip in pair)
assert sha256(pixels).hexdigest() == 'a1f5e7ca274bce9a60223d022c049cd200640cc330e00c31db31e81ca131aaa2'
sheet = 'Lemurs/NES/Games/KungFu/First330/Turn/turn.webp'
decoded = subprocess.check_output(['dwebp','-quiet','-pam','-o','-',sheet])
assert decoded.partition(b'ENDHDR\n')[2] == pixels
PY
```
