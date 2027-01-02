# Kung Fu · Match Joecurr’s video to each floor’s READY screen

**TL;DR** The five clips show 1,506 distinct counter readings from [Joecurr’s video](https://www.youtube.com/watch?v=yenPEP7UOTw) and leave 22 gaps where the counter jumps.

Use the **white counter at bottom left**. The first picture without READY
on each floor is elapsed frame 0. A step advances that counter by one,
even when the video repeats a number or skips one. The counter is an
overlay. It cannot establish the original button presses or independently
verify the advertised 3:31.567.

| Floor | READY clears at counter | Elapsed frames shown | Pictures | Missing counters | Extra occurrences |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 489 | 1,230–1,550 | 321 | 0 | 0 |
| 2 | 3,090 | 1,180–1,455 | 276 | 0 | 0 |
| 3 | 6,103 | 1,240–1,530 | 291 | 0 | 0 |
| 4 | 8,671 | 1,090–1,502 | 402 | 11 | 10 |
| 5 | 11,739 | 1,240–1,466 | 216 | 11 | 10 |

For example, floor 4 skips counter 10,065 and shows 10,066 twice.
In [timeline.json](timeline.json), look up `frames[elapsed - start]`.
A missing counter gives `null`. Otherwise `index` identifies its first
zero-based video picture and `repeat` counts extra occurrences.
The 17 `bonus` pictures show the stair climb, score changes and when
the next floor starts in each run. They sit outside the clips.

## Check the pictures

Each sheet has 8 rows of 8 pictures. Divide `tile` by 64 and round down
for the zero-based sheet index. Read the remaining position across each
row from left to right. The final 13 empty slots have no timeline entry.

These viewing copies preserve the source video’s controller and both
counters. For each 256 px × 224 px picture, we sample the center of each
cell in an 824 px × 720 px crop at x = 228 px, y = 0 px. Output pixel
`(x, y)` takes its RGB value from the decoded source pixel at

```
source x = 228 + floor((2x + 1) × 824 / 512)
source y =       floor((2y + 1) × 720 / 448)
```

The video already contains compression artifacts. The exporter keeps
those pixels and checks all decoded WebP bytes against the samples.
Use the full source for measurements of the original overlays.

## Rebuild from a local copy

Use the original silent 1,280 px × 720 px video identified by
`VIDEO_SHA` in [export.py](export.py). We used FFmpeg 9.1, Python 3.14,
NumPy 2.5.5 and Pillow 13.0.0. From this directory run

```sh
output=$(mktemp -d)
python3 export.py "$VIDEO" "$output"
cmp timeline.json "$output/timeline.json"
cmp media.toml "$output/media.toml"
```

The exporter reads all 13,646 pictures in presentation order. It checks
the digest of the original 100 px × 22 px grayscale counter crops at
x = 236 px, y = 626 px before reducing the gameplay pictures. It compares
each 19 px digit cell to ten examples from the first 21 pictures. A match
allows at most 70 differing pixels and must beat the next choice by at
least 8 pixels. The counter starts at 486. We accept increments of 0, 1
or 2 only when the visible digits admit a single reading.

The resulting two-column CSV must match the reviewed mapping’s SHA-256.
This tests reproducibility of the digit readings. A systematic recognition
error could survive both checks. For a visual check, step from video
index 1 to 2, 2,598 to 2,599, 5,606 to 5,607, 8,170 to 8,171 and
11,233 to 11,234. READY disappears at each of those boundaries.

## Check the 132 frames

Each cell below is a reading on Joecurr’s white counter followed by the
one-based Lemurs frame. We checked each picture and the preceding picture
in both recordings. The boss marker is the first white point award. The
exit marker requires all pursuers and shots to be gone. The last split
ends at that exit. All earlier splits end at the next READY disappearance.

| Floor | READY clears | Boss award | Empty hall | End of split | Gain |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 489 / 487 | 1,802 / 1,772 | 2,016 / 1,998 | 3,090 / 3,033 | 55 frames |
| 2 | 3,090 / 3,033 | 4,358 / 4,301 | 4,529 / 4,472 | 6,103 / 6,046 | Tied |
| 3 | 6,103 / 6,046 | 7,383 / 7,326 | 7,593 / 7,517 | 8,671 / 8,548 | 66 frames |
| 4 | 8,671 / 8,548 | 9,959 / 9,836 | 10,153 / 10,032 | 11,739 / 11,605 | 11 frames |
| 5 | 11,739 / 11,605 | 13,043 / 12,909 | 13,204 / 13,070 | 13,204 / 13,070 | Tied |

On floor 3 the thrower vanishes at Lemurs frame 7,516. The knife remains
for one more picture. Joecurr’s empty hallway is already visible at 7,593.
The two empty halls occur 1,490 and 1,471 frames after READY. That gives
19 frames to the exit. The remaining 1,078 and 1,031 frames give 47 more.
The floor total is 66 frames.

On floor 4 the two health bonuses are visible in the scores. Joecurr
gains 100 points on counters 10,806 and 10,808. Lemurs gains 100 points on
frame 10,682 before TIME starts counting down. One award per health point
explains the difference under the ordinary bonus rule. Only Lemurs supplies
the original inputs and direct memory readings for this comparison.

Joecurr’s first and last video indices are 2 and 12,696 at 60 frames per
second. The difference of 12,694 video frames rounds to 3:31.567. His
displayed counter advances 12,715 times. Our run takes 12,583 NTSC frames.
Use the video timestamps for the time comparison and the displayed counts
for the 132-frame breakdown. The source video gives no controller file.
