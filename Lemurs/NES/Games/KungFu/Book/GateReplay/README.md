# Kung Fu · Check the Wizard and the knife at the stairs

**TL;DR** [The replay](../barrier.astro) shows the Wizard’s exchange over 661 frames and the lethal knife over 34 frames, with a byte comparison for every captured pixel.

The clips start paused. Use the scene buttons to jump to a recorded event,
or focus the slider and press ← or → for one frame at a time. The frame
number counts from movie row 1. The recording starts after two neutral
pictures. The player uses 3,579,546 / 59,561 frames per second at 1×.

## Rebuild the pictures locally

From the repository root, use Node 24, Rust and `dwebp`. Set `ROM` to the
[US image](../../cartridge.json). Set `SEED` to the 3:30.287 run with the
two-frame turn after the staff fight. Set `DELAY` to the run with the
[17-frame wait](../../StairTrace/README.md). Both are raw one-byte P1
streams with a neutral second controller. The input digests are the
`Skim` and `Ghost` rows in [the split table](../../splits.json).
Choose a fresh job name. All inputs and capture outputs stay private.

```sh
umask 077
job=gate-check
game=Lemurs/NES/Games/KungFu
mkdir -p .local/kungfu
mkdir ".local/kungfu/$job"
swap=".local/kungfu/$job/swap.pads"
node --input-type=module - "$SEED" "$swap" <<'JS'
import { readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
const pads = readFileSync(process.argv[2]);
const splits = JSON.parse(readFileSync('Lemurs/NES/Games/KungFu/splits.json','utf8'));
if (createHash('sha256').update(pads).digest('hex') !== splits.Skim.padsSha256)
  throw new Error('Expected the two-frame turn with the full neutral tail');
writeFileSync(process.argv[3], Buffer.concat([
  pads.subarray(0, 9788), Buffer.alloc(235, 64), Buffer.alloc(1440), Buffer.alloc(730, 128),
]), {flag:'wx'});
JS
cargo build --release --locked -p lemurs-nes-kungfu-search --bin capture
target/release/capture "$ROM" "$swap" "$job" swap 11530 12190
target/release/capture "$ROM" "$DELAY" "$job" contact 7566 7599
node "$game/Book/GateReplay/export.ts" "$job" --check
```

The [exporter](export.ts) checks the input digest through the end of each
clip and the SHA-256 of all native 256 px × 240 px RGBA frames. It packs
64 frames in each sheet, from left to right and then top to bottom.
Unused cells are transparent black. Each decoded WebP must match the
packed sheet, including all four channels under zero alpha. The exporter
also checks the [sheet manifest](sheets/media.toml). Run without `--check`
in a copy without the `sheets` directory to regenerate it with `cwebp`.

The [Wizard check](../../Wizard.md) reads the two actor slots to tell
the figures apart. The [CPU write log](../../StairTrace/README.md)
shows the order of the stair trigger and knife hit within one frame.
The pictures alone cannot distinguish either of those events.
