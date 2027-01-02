# Kung Fu · Verify both routes past the Wizard

**TL;DR** Holding Left on frame 11,798 takes Thomas to the stairs on frame 12,337 with the Wizard at 48 health points, while holding Down for one more frame gets Thomas knocked out on frame 12,231.

The comparison keeps the original NTSC clock. Each row starts with
the controller input and ends with the captured picture and memory
readings. Row 1 follows two neutral pictures. At 1× playback uses
3,579,546 / 59,561 frames per second.

| Scene | First row | Last row | What to check |
| --- | ---: | ---: | --- |
| `setup` | Frame 9,789 | Frame 11,779 | Both attempts have the same lead-in. |
| `pass` | Frame 11,780 | Frame 12,370 | Switch to Left on frame 11,798. The game starts the climb with Thomas at x = 1,712 px and 37 health points. |
| `stay` | Frame 11,780 | Frame 12,370 | Switch to Left on frame 11,799. Thomas takes three hits. |
| `ascent` | Frame 12,371 | Frame 12,750 | Release the controller and watch Thomas climb. |

[positions.json](positions.json) stores the readings for each clip in
row order. Each tuple gives Thomas’s world X in pixels, the walking
fraction in 256ths of a pixel and his remaining health points. A lethal
hit leaves the health byte at 255. For these rows the tuple is `null`.
The picture can show an earlier state than the memory reading.

## Reproduce the two captures

From the repository root use Node 24, Rust and `dwebp`. Set `ROM` to the
[US cartridge](../../cartridge.json) and `SEED` to the private P1 stream
of the 3:30.287 run with the two-frame turn after the staff fight. The
second controller stays neutral. Use a new job name.

```sh
umask 077
game=Lemurs/NES/Games/KungFu
job=pass-recheck
mkdir -p .local/kungfu
out=".local/kungfu/$job"
mkdir "$out"
node --input-type=module - "$SEED" "$out" <<'JS'
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {join} from 'node:path';
const seed=readFileSync(process.argv[2]);
const splits=JSON.parse(readFileSync('Lemurs/NES/Games/KungFu/splits.json','utf8'));
assert.equal(createHash('sha256').update(seed).digest('hex'),splits.Skim.padsSha256);
const pass=Buffer.alloc(12750);
seed.copy(pass,0,0,9788);
let start=9788;
for(const [last,pad] of [[10023,64],[11396,0],[11422,128],[11454,64],
  [11495,128],[11797,32],[11833,64],[12337,128]]){
  pass.fill(pad,start,last);
  start=last;
}
const stay=Buffer.from(pass);
stay[11798-1]=32;
for(const [name,data] of Object.entries({pass,stay})){
  writeFileSync(join(process.argv[3],name+'.pads'),data,{flag:'wx'});
}
JS
cargo build --release --locked -p lemurs-nes-kungfu-search --bin capture
target/release/capture "$ROM" "$out/pass.pads" "$job" setup 9789 11779
target/release/capture "$ROM" "$out/pass.pads" "$job" pass 11780 12370
target/release/capture "$ROM" "$out/stay.pads" "$job" stay 11780 12370
target/release/capture "$ROM" "$out/pass.pads" "$job" ascent 12371 12750
node "$game/Book/PassReplay/export.ts" "$job" --check
```

The [exporter](export.ts) checks all 3,553 pictures against the native
RGBA digests, the input prefix for each clip and the captured readings.
It checks that only the successful run changes from play to stair mode
on frame 12,337. The Wizard keeps all 48 health points in every row.

Each [sheet](sheets/media.toml) holds up to 64 pictures at 256 px × 240 px,
arranged in 8 columns. Reading order goes left to right, then top to bottom.
The decoded RGBA pixels must match the original capture byte for byte,
including transparent black in unused cells. To rebuild the WebPs with
`cwebp`, run the last command without `--check` in a copy without the
`sheets` directory. Only the lossless WebPs, manifest and selected public
readings belong on the site. Keep the inputs and capture directory local.
