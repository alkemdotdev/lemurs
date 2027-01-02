# Kung Fu · Replay all five fights and compare six changes to the controls

**TL;DR** Release B on frame 12,959 and Thomas misses the final kick and loses a life.

[Open the replay](https://lemurs.alkem.dev/nes/games/kungfu/articles/fights/#watch).
The pictures and comparisons come with the site. You can watch without a
cartridge or movie file.

## Pressing B on frame 12,959 beats Mr. X

1. The player opens paused on frame 12,964. Look for the 10,000-point
   award in the original run. In the edited run, Mr. X is still standing.
2. Select **Replay the move** to watch the kick at half speed. Choose
   **Input** to pause on the changed frame. Step with ← and →.
3. Select **Remove the first B**. Both kicks land on frame 12,961 when
   Thomas keeps B held on frame 12,959.
4. Select **Watch from READY** to play from frame 487 or **Full run**
   to start at power-on. **Finish** jumps to frame 13,125, when the last
   enemies disappear. **Rescue** shows the confirmation on frame 13,865.

## Compare the original move and the changed input

| Change to the original input | What to look for |
| --- | --- |
| Hold Left on frames 1,799 and 1,800 | On frame 1,990 the enemies keep approaching Thomas only in the changed run. |
| Remove B on frame 4,278 | By frame 4,312 the boomerang thrower still has 48 health points. |
| Remove B on frame 7,340 | The Giant survives. Thomas takes a lethal hit on frame 7,353. |
| Move A from frame 9,858 to frame 9,857 | On frame 9,871 the Wizard disappears into smoke. |
| Remove B on frame 12,959 | Thomas misses Mr. X and loses a life on frame 13,540. |
| Remove B on frame 12,958 | The second press still beats Mr. X on frame 12,961. |

## Run the viewer locally

After [site setup](../../../../../site/README.md), run `npm run dev` in
`site/`. Open `/nes/games/kungfu/articles/fights/#watch` on the address
the server prints. The normal `npm run build` includes the same replay.
Neither command needs a capture job or special environment variables.

The [player](player.ts) loads the pictures for the selected frame and
reads [events](events.json) for that same frame. The controller lights
up during the five fights. Health can change before the bars catch up.
The cartridge, original movie, full controller streams and raw memory
traces stay private.

## Check the public pictures against a fresh capture

This check needs the [US cartridge](../cartridge.json) and the private
BK2 with the two-frame turn after the staff fight. Its
[SHA-256](../runs.json) begins with `409f18d4785b`. Set `ROM` and
`MOVIE` to those files. Use the [site’s Node version](../../../../../site/.nvmrc),
the Rust workspace and `dwebp`. Allow 5 GB for the raw pictures.

From the repository root, use a fresh job name for each capture. The
example keeps the raw files under `.local/kungfu/job/`.

```sh
node Lemurs/NES/Games/KungFu/film/capture.ts "$ROM" "$MOVIE" job
node Lemurs/NES/Games/KungFu/film/export-images.ts job --check
node Lemurs/NES/Games/KungFu/film/export-events.ts job --check
```

[The capture tool](../crates/search/src/bin/capture.rs) boots the NTSC
event-driven engine for every input. Two neutral pictures precede movie row 1.
The [edits](experiments.ts) change only the listed P1 bytes. The renderer
applies the TetaNES 1.0.0 Pixellate palette to the color and emphasis planes.
Each frame contains 256 px × 240 px of opaque RGBA at the recorded rate of
3,579,546/59,561 frames per second. No sound is captured.

The full run supplies 14,256 frames and the six comparisons add 3,447
frames. The [image index](../frames/index.json) maps all 17,703 frames
to 274 distinct lossless WebP sheets. Each sheet has 8 rows of 8 pictures,
with room for 64 frames. Identical sheets share a file. The articles also
use 23 individual stills.

[The image check](export-images.ts) verifies the [native pixel digests](checks.ts),
compares every decoded RGBA byte with the capture and checks the
[media credits](../frames/media.toml). [The event check](export-events.ts)
verifies the edits and reproduces the displayed readings. Use the
[game replay](../README.md) to judge the finish. The viewer also shows
failed attempts.
