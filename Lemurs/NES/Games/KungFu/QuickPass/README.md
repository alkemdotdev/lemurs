# Kung Fu · Hold Right to pass the Wizard in 3:58.840

**TL;DR** The [replay](Replay.astro) shows all 16,027 controller rows of a first clear with the Wizard at 48 health points, and the [control](NearMiss.astro) shows why Thomas needs Up on frame 11,769.

[Open the deciding picture](https://lemurs.alkem.dev/blog/kung-fu-wizard-time/?frame=11767#quick-pass).
The camera carries the rear figure 2 px beyond the left edge. The last
comparison reads 254 for that figure. On frame 11,768 the game removes the
figure ahead. On frame 11,769 hold Up + Right, then return to Right.
Keep only Right on that one frame and Thomas takes lethal damage on
frame 11,771. The life count drops on frame 11,979.

The [movie clock](timing.json) counts completed P1 rows from 1, including
lag. The timer starts when READY disappears on frame 487, stops when the
last enemies leave the picture on frame 14,841 and stays stopped through
the rescue on frame 15,581. The 14,354 elapsed frames use the rate
3,579,546 / 59,561 frames per second. The [full inputs](../Book/Inputs/swift-wizard.csv)
also cover the neutral tail.

## Enter floor 4 earlier

The Giant falls on frame 7,323. On frames 7,493 and 7,494, hold Up + Right
while moving left. The knife hits on frame 7,515, leaving Thomas at
x = 76 px after the stairs take control. Floor 4 loads on frame 8,389.
The [earlier 3:59.206 route](../Book/Inputs/fast-wizard.csv) loads the
same floor on frame 8,411. From that point the inputs move 22 rows earlier.

## Reproduce the captures

From the Lemurs root, set `ROM` to your [US cartridge](../cartridge.json)
and `PADS` to the article’s downloaded P1 file. Use a fresh local job name.
The capture tool runs from power-on for each segment and supplies two
neutral pictures before reading the first byte. The captures split at a
64-frame boundary because each command allows at most 15,000 pictures.

```sh
set -e
umask 077
job=wizard-right
game=Lemurs/NES/Games/KungFu
mkdir -p ".local/kungfu/$job"
miss=".local/kungfu/$job/no-up.pads"
python3 - "$PADS" "$miss" <<'PY'
from pathlib import Path
import hashlib,sys
p=bytearray(Path(sys.argv[1]).read_bytes())
assert hashlib.sha256(p).hexdigest()=='8c98a5d0eaa142aea7554b6916017aeec56d1ad5457dde88f96f80f52b8abaf1'
assert p[11768]==144
p[11768]=128
with open(sys.argv[2],'xb') as out:
    out.write(p)
PY
cargo build --release --locked -p lemurs-nes-kungfu-search --bin capture
target/release/capture "$ROM" "$PADS" "$job" early 1 9728
target/release/capture "$ROM" "$PADS" "$job" late 9729 16027
target/release/capture "$ROM" "$miss" "$job" stay 11769 11979
node "$game/QuickPass/export.ts" "$job" --check
cargo lemurs media check
```

The [exporter](export.ts) checks the public button schedule against every
capture row and verifies the post-startup RAM digest, the recorded clock and
the original RGBA digests. The full run’s RAM digest from row 2 onward
also matched two QuickNES runs. Startup row 1 differs. The captures use
the TetaNES 1.0.0 Pixellate palette. RAM agreement alone says nothing
about a different emulator’s choice of colors.

Pictures run left to right, then top to bottom, on 8 × 8 sheets.
The final sheet has transparent padding. The four matched control
pictures occupy the first four cells of `stay.webp`. The exporter
rejects the first changed RGBA byte, including RGB under transparency.
It uses a prior replay sheet only if its decoded bytes match exactly.
The control starts at frame 11,769 and uses the same suffix, including
all held inputs after the edit. The movie source and traces stay local.
