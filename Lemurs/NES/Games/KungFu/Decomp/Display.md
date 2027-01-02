# Kung Fu · Mr. X’s health bar takes 5 frames to empty

**TL;DR** The final kick defeats Mr. X on frame 12,961, but two palette updates delay the background redraw that empties his health bar until frame 12,966.

In the [3:30.287 recording](../film/README.md), step through the kick and
watch the right end of the gold bar. It loses just **1 px** on frame
12,962. Three solid tiles stay lit even after the 10,000 points appear
over Mr. X on frame 12,964.

| Picture | What the previous row sent to the display | Gold width |
| ---: | --- | ---: |
| Frame 12,961 | Thomas’s kick pose | 25 px |
| Frame 12,962 | Palette and a new bar sprite position | 24 px |
| Frame 12,963 | Timer and scores | 24 px |
| Frame 12,964 | Palette again | 24 px |
| Frame 12,965 | Timer and scores | 24 px |
| Frame 12,966 | Timer, lives, floor indicator and both bars | 0 px |

## One sprite fills the last few pixels

The enemy bar spans 48 px × 8 px at x = 64 px, y = 56 px. The
[US routine](Disassemble.md) at `$C7CC–$C88B` prepares six background
tiles and places an 8 px × 8 px sprite behind them. A full tile fills 8 px of
the bar. An empty tile lets the sprite show through.

At 24 health points, three full tiles cover x = 64 px through x = 87 px.
The sprite spans x = 81 px through x = 88 px. Only the last column shows.
On the knockout row the health byte at `$04A5` changes from 24 to `$FF`.
The game moves the sprite to x = 56 px, just outside the bar.

In the [Lean model](../Physics/Display.lean), `fresh` proves that
8 through 48 health points give one extra column, clipped at 48 px.
The ordinary play path has two smaller cases. At 1 through 7 points
the width equals the points. A byte of zero gives 1 px. A byte with
bit 7 set gives 0 px on a complete redraw. This distinction matters
when reading a knockout from RAM.

## The game can prepare both layers and send only one

The NES picture processing unit (PPU) reads backgrounds from a tile map
and sprites from object attribute memory (OAM). At the start of the
vertical blank interrupt, the US game sends the sprites first.

1. At `$82D6–$82EB` the CPU disables rendering and writes 2 to `$4014`.
   This copies all 256 bytes at `$0200` to OAM. The enemy bar’s sprite X
   comes from `$0207`.
2. At `$82EE–$82FA` the CPU uses `$52` to select **one** list of PPU
   writes. Tables at `$8056` and `$80A5` supply the low and high address
   bytes. Selector 0 uses the RAM list at `$0301`. Selector 5 instead
   uses the palette list at `$DB6C`, which targets PPU address `$3F18`.
3. At `$DAEA–$DB47` each command gives the destination, then a control
   byte. Bit 7 selects a stride of 32 bytes instead of 1 byte. Bit 6
   repeats a single value. The low six bits give the count, with zero
   encoding 64 writes. A zero destination high byte ends the list.
4. At `$830D–$8317` the CPU clears the RAM list length, its first byte
   and the selector. A displaced write needs another turn.

During the fights, a [pose change](Dispatch.md) can take the drawing
turn. Otherwise `$8E61–$8E7E` toggles `$70`. The zero phase reaches
the bar call at `$884F`. On rows 12,961 and 12,963 the RAM list already
contains six empty enemy tiles at `$031C–$0321`. Both times `$52` is 5.
The US code selects this palette for the kind 7 knockout at `$C4CA`
and again at `$A765` when leaving the special floor 5 sprite bank.
On row 12,965 the next bar turn selects the RAM list.

`stale` proves that moving the sprite away leaves exactly the old full
tiles visible until a tile upload. `mrX` checks the five recorded choices
and a control that accepts the first upload. With that one change the
model gives 0 px on frame 12,962.

## Thomas moves with a strip of background

On row 12,960 selector 71 points to `$9474`. Its six commands place
13 tiles in the background. Read their patterns from the upper 4 KiB
of character memory. At the resulting screen positions on frame
12,961 all **832 pixels** match. The two pattern bits select violet
(470 pixels), gold (88 pixels), white (192 pixels) or black (82 pixels).
No sprite contributes ink there. That is Thomas’s airborne kick.

For Mr. X, use the same row’s OAM shadow and the sprite bank selected
by `$63`. In the 16 px × 40 px box at x = 101 px, y = 144 px,
nonzero sprite patterns cover all 353 non-violet pixels. The other 287
pixels are violet. Choosing the lower sprite bank misses the silhouette.
These are checks of those two regions on this picture.

The US scroll code lets Thomas stand still as the hall passes him.

- `$8E0D` resets the scroll for the scoreboard. Sprite zero sits behind
  an opaque black tile at x = 2 px, y = 65 px. Its stored Y is 64.
  Mask `$1A` hides sprites in the leftmost 8 px of the screen.
  The first possible overlap is x = 8 px. In the [NTSC renderer](../../../PPURender.lean) that sets
  the sprite-zero flag at dot 10 of scanline 65. The flag can be set
  even when the sprite is invisible.
- `$8E22` polls that flag in `$2002`. The first call to `$8E85` sets
  the upper hall scroll from `$12` and page bit `$61`. After other work
  and a delay loop, `$8E9B` selects the player strip with `$64` and
  page bit `$62`. The routine returns to `$8E85` for the lower hall.
  The [camera model](../Physics/Camera.lean) explains how the offset
  changes near the stairs.

Look at y = 72 px on frame 9,350. Dark green marks on the roof fall at
x = 114 px, 122 px, 130 px, **142 px**, 150 px and 158 px. The 12 px
gap interrupts the usual 8 px spacing. The left part still uses zero
fine scroll. The right part agrees with the low three bits of `$12`,
which reads 68. Frames 9,349 and 9,351 have regular spacing.

Across 7,341 in-play pictures, a single phase set by that row’s `$12`
predicts all of y = 72 px on 7,325 pictures. It misses 16 pictures.
At y = 200 px the first 8 px agree on all 7,341 pictures. These samples
show why a single scroll for the entire image would fail. The images
alone do not time the CPU read of the sprite-zero flag.

## Check the traces and the pixels

Use the two [pinned Game A traces](../Physics.md#compare-predicted-movement-with-the-two-recordings).
Set `FAST_RGBA` to the original `frames.rgba` from the
[full capture](../film/README.md#check-the-public-pictures-against-a-fresh-capture).
The picture and the RAM sample both use one-based movie rows. The sample
after row *f* predicts the bar on picture *f + 1*.

```sh
lake build Lemurs.NES.Games.KungFu.Physics.Check
check=Lemurs/NES/Games/KungFu/Physics/Check.lean
lake env lean --run "$check" onyx "$SLOW_PADS" "$SLOW_RAM"
lake env lean --run "$check" skim "$FAST_PADS" "$FAST_RAM" --pixels "$FAST_RGBA"
```

| Post-frame RAM check | 3:30.836 run | 3:30.287 run |
| --- | ---: | ---: |
| Successful bar uploads | 2,869 uploads | 2,869 uploads |
| Prepared bars with only the sprite sent | 59 updates | 60 updates |
| Pictures with both layers known | 7,334 pictures | 7,331 pictures |

Both runs include 55 lists where a zero ends the stream before the
bar command. The checker follows the command boundaries. Looking at the
last nine bytes alone would count those writes. The model starts each
floor at the first successful bar upload, leaving 10 initial pictures
per recording outside the pixel prediction.

| Opponent in the 3:30.287 run | First negative health byte | First empty picture | Delay |
| --- | ---: | ---: | ---: |
| Staff fighter | Frame 1,769 | Frame 1,771 | 2 frames |
| Boomerang thrower | Frame 4,309 | Frame 4,312 | 3 frames |
| Giant | Frame 7,340 | Frame 7,343 | 3 frames |
| Wizard | Frame 9,888 | Frame 9,890 | 2 frames |
| Mr. X | Frame 12,961 | Frame 12,966 | 5 frames |

For the faster run, `checkPixels` matched all **2,815,104 pixels** of
the known bars. Omitting the sprite missed 207 pictures. Redrawing both
layers each frame from the previous health byte missed 19 pictures.
Changing just the selector on row 12,961 from 5 to 0 in a private test
failed on frame 12,962 at x = 64 px, y = 56 px. The model expected a
red channel of 140 and saw 237.

The model takes the phase, health and selected list from RAM. It proves
the bar geometry and the stated conditional sequence. It does not prove
the CPU scheduling, PPU timing or the arrival of those jobs from power-on.
The layer and roof measurements above are separate cartridge and image
checks. [ghostdogtm’s Japanese labels](https://github.com/ghostdogtm/spartan_x_disassembly/blob/e415392a46b6f1b99a60e24d2a9d1f627fdc7ca0/tools/labels/rom.txt)
identify the player tile jobs and the wait for sprite zero. All addresses
above refer to the [US image](../cartridge.json).
