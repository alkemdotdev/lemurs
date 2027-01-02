# Kung Fu · Replay the first 3:29.921 clear

**TL;DR** The [player](Replay.astro) pairs all 14,256 pictures with their controller inputs for the single floor 3 knife jump, which saved 22 frames over the 3:30.287 run.

[Open at the jump](https://lemurs.alkem.dev/blog/kung-fu-sub-330/?frame=7533#first330).
The player starts paused. Change the frame number in the URL or use the
slider and arrow buttons. **Play from start** begins at movie frame 1.
The run clock starts on frame 487 when READY disappears, stops at the
empty exit on frame 13,103 and stays at 3:29.921 through the rescue on
frame 13,843. Counts include lag and use 3,579,546 / 59,561 frames per second.

## Replay the 3:29.372 turn on floor 3

[Play the new run](https://lemurs.alkem.dev/nes/games/kungfu/articles/kungfu-tas-gamea-3m29s372ms/?frame=7493#reverse-jump).
The [second input](../Book/Inputs/reverse.csv) uses the same player with
a separate clock, controller schedule and [sheet index](reverse/index.json).
It opens on the hit at frame 7,515. The visible finish is frame 13,070.
The rescue appears on frame 13,810. QuickNES and the capture agree on
every RAM byte from frame 2 through frame 14,234.

To verify this version, set `PADS` to `kung-fu-reverse.pads` from the
article and run the following commands after building `capture` as below.
Set `QUICK_RAM` only if you have the matching 14,234-row QuickNES trace.

```sh
job=reverse-jump
game=Lemurs/NES/Games/KungFu
target/release/capture "$ROM" "$PADS" "$job" run 1 14234
node "$game/First330/export.ts" "$job" --reverse --check
```

The 223 sheets include 29 from the two-frame turn, 5 from the first
sub-3:30 clear and 189 new ones. The exporter checks the decoded RGBA
of every sheet against the capture, including the final padding.

## Rebuild the picture sheets for 3:29.921

Use [the US cartridge](../cartridge.json) and the article’s **one knife
jump** input download. The [button list](../Book/Inputs/single.csv)
specifies the controller intervals. The [timing record](../splits.json)
pins the input and independent QuickNES memory digests under `AirStairs`.
Leave the cartridge, movie and raw output in private storage.

From the Lemurs root, set `ROM` and `PADS` to the local files and choose a
fresh job name. Use the project’s Node version and the WebP command-line
tools. The capture supplies two neutral startup pictures before row 1.

```sh
job=single-knife
game=Lemurs/NES/Games/KungFu
cargo build --locked --release -p lemurs-nes-kungfu-search --bin capture
target/release/capture "$ROM" "$PADS" "$job" run 1 14256
node "$game/First330/export.ts" "$job" --check
cargo lemurs media check
```

For a second check, set `QUICK_RAM` to the independent 14,256-row file
of 2,048 bytes per row. The exporter verifies the complete file identity
before comparing RAM on rows 2 through 14,256. The first startup row
differs. The images come from Lemurs using the TetaNES 1.0.0 Pixellate
palette. The memory comparison does not establish cross-emulator pixel
identity.

The [exporter](export.ts) checks the full native RGBA stream, then reads
64 pictures at a time to make 8 × 8 sheets with transparent padding in the
last one. Each cell is a complete 256 px × 240 px picture. It verifies
every decoded pixel, including RGB under zero alpha. Of the 223 sheet
positions, 116 reuse existing [replay images](../frames/) and one repeats
a new sheet, so only 106 new files are needed. The [index](sheets/index.json)
keeps them in playback order. To create the sheets in a clean directory,
omit `--check`. The exporter refuses to replace existing output.
