# Kung Fu · Replay Skim’s five fights beside six input edits

**TL;DR** Run the local viewer to see how releasing B on frame 12,959 changes a knockout into a missed kick.

## Open the replay on the dev server

From the repository root, set `ROM` to the [US cartridge](../cartridge.json)
and `SKIM` to the private BK2 identified in [runs.json](../runs.json).
The capture uses the pinned Rust workspace, the [site’s Node version](../../../../../site/.nvmrc)
and the WebP tools `cwebp` and `dwebp`. Use a new job name for each capture.
Allow 5 GB of private storage for the raw pictures.

```sh
node Lemurs/NES/Games/KungFu/film/capture.ts "$ROM" "$SKIM" fights
cd site
LEMURS_KUNGFU_CAPTURE=fights npm run dev -- --host 127.0.0.1 --port 4386
```

After [site setup](../../../../../site/README.md), open
[the five fights](http://127.0.0.1:4386/games/nes/kungfu/articles/fights/#watch).
If you already have a running dev server, select the job’s `frames.json`
on the page. Keep all generated files under `.local/kungfu/`.
The public build includes instructions and the viewer. It excludes the movie,
frames and controller streams.

## Compare the same frame on both sides

Start paused on frame 12,964. Skim shows the 10,000-point award. The
other run shows Mr. X still standing. Select **Replay the move** to see
the lead-in or **Input** to stop on the changed button. Use the arrow
keys to step through the pictures. Select **Remove the first B** to test
the adjacent frame. **Full run** starts at power-on and **Finish** jumps
to the first picture without the enemies. The controller and memory
readings always use the selected picture.

| Change to Skim | What to look for |
| --- | --- |
| Hold Left on frames 1,799 and 1,800 | On frame 1,990 the enemies keep approaching Thomas only in the changed run. |
| Remove B on frame 4,278 | By frame 4,312 the boomerang thrower still has 48 health points. |
| Remove B on frame 7,340 | The Giant survives. Thomas takes a lethal hit on frame 7,353. |
| Move A from frame 9,858 to frame 9,857 | On frame 9,871 the Wizard disappears into smoke. |
| Remove B on frame 12,959 | Thomas misses Mr. X and loses a life on frame 13,540. |
| Remove B on frame 12,958 | The second press still beats Mr. X on frame 12,961. |

## Check the pictures

[The capture tool](../crates/search/src/bin/capture.rs) boots the NTSC
batched engine for every input. Two neutral pictures precede movie row 1.
The [edits](experiments.ts) change only the listed P1 bytes. The renderer
applies the TetaNES 1.0.0 Pixellate palette to the color and emphasis planes.
Each frame contains 256 px × 240 px of opaque RGBA at the recorded rate of
3,579,546/59,561 frames per second. No sound is captured.

[The packer](pack.ts) checks the input and [native pixel digests](checks.ts).
It joins up to 16 pictures per lossless WebP and compares every decoded RGBA
byte with the original. Skim supplies 14,256 pictures. The comparison windows
supply 3,447 more. Use the [game replay](../README.md) to judge a finish.
The viewer also accepts failed attempts as comparisons.

To check the five edits against a running preview, use the site test from
the `site` directory with the same capture name and server address.

```sh
LEMURS_KUNGFU_CAPTURE=fights LEMURS_TEST_ORIGIN=http://127.0.0.1:4386 \
  npm test -- tests/nes-kungfu.spec.ts -g 'compare the private fights'
```
