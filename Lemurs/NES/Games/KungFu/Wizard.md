# Kung Fu · The Wizard needs at least 1,706 frames to summon his double

**TL;DR** On floor 4, the ordinary boss timer keeps the double out of play for at least 1,706 frames after activation, while our 3:30.287 run takes the stairs after 352 frames.

## The countdown starts when the Wizard approaches the screen

The [US floor setup](Decomp/Source/kungfu.s#L1236) sets the boss flag
(`$7E`) to 2. The Wizard starts at world x = 1,568 px. The
[slot 5 handler](Decomp/Source/kungfu.s#L4462) waits for an odd flag.

The [activation test](Decomp/Source/kungfu.s#L3914) accepts screen x from
−48 px through 303 px. The [coordinate conversion](Decomp/Source/kungfu.s#L10090)
stores world x minus scroll plus 256 px. Thus the first accepted position
needs at least 1,265 px of scroll. With the [ordinary camera](Decomp/Pixel.md),
Thomas must already have reached x = 1,393 px. A pending pose redraw can
delay activation. The check reads the **cached** screen position.

| Frame of the 3:30.287 run | Thomas | Boss flag | Wait at `$3C` | Clock phase at `$20` |
| --- | ---: | ---: | ---: | ---: |
| Frame 9,732 | 1,393 px | 2 | 0 ticks | 2 frames |
| Frame 9,733 | 1,393 px | 1 | 156 ticks | 1 frame |
| Frame 9,734 | 1,393 px | 1 | 156 ticks | 0 frames |
| Frame 9,735 | 1,393 px | 1 | 155 ticks | 10 frames |

These are post-frame RAM readings on the one-based [input clock](Decomp/Coverage.md).
At [activation](Decomp/Source/kungfu.s#L3937), the game writes 156 to
`$3C`. The [timer loop](Decomp/Source/kungfu.s#L848) has already run.
If the phase is 0, the first decrement comes on the next frame. Each
of the 155 later decrements needs 11 frames. The earliest possible zero
therefore comes after **1 + 155 × 11 = 1,706 frames**. With phase 1 in
this run, the timer can first reach zero on frame 11,440. Thomas already
defeats the Wizard on frame 9,888 and enters the stairs on frame 10,085.

This bound assumes continuous Game A play, the normal timer and slot
indices, and no other writes to either byte. The other direct stores
to `$3C` belong to double dismissal at `$D23C` and Mr. X at `$D357` and
`$D428`. The other direct stores to `$20` outside the timer loop are in
the demo and run setup. A static list of direct stores cannot exclude
an unintended indexed or mirrored RAM write.

## Vanishing leaves the walking barrier in place

The [walk check](Decomp/Source/kungfu.s#L3499) reads the object type,
side and distance. Hiding the Wizard [sets bit 3 of his state](Decomp/Source/kungfu.s#L10508)
but leaves type 6 intact. He still stops a walk from up to 13 px ahead.
The [projected distance](Physics/Geometry.lean) accounts for the
one-pixel difference between the gap and the stored distance.

Before any double swaps, the Wizard faces left. His ordinary approach
at [`$D505`](Decomp/Source/kungfu.s#L9929) needs a gap of at least 65 px.
His [retreat](Decomp/Source/kungfu.s#L9993) stops at x = 1,680 px.
The [vanish routine](Decomp/Source/kungfu.s#L10527) skips relocation on
world page 4. Otherwise, a left-facing Wizard returns 28 px to the right
of Thomas, capped at x = 1,680 px. With Thomas still to his left, this
keeps a blocker between Thomas and the stairs at x = 1,712 px.

## Delay the approach to see a real double

Use the [3:30.287 input](Decomp/Coverage.md) with P1 digest beginning
`24e620e4`. Keep the first 9,788 movie frames unchanged. Hold Left for
235 frames, through frame 10,023. Release every button for 1,390 frames.
Hold Right from frame 11,414. In the event-driven Lemurs emulator,
Thomas waits at x = 1,188 px while the Wizard stops at x = 1,279 px.

On frame 11,471, Thomas stands at x = 1,239 px. The Wizard
[creates the double](Decomp/Source/kungfu.s#L9423) at x = 1,199 px.
The [swap check](Decomp/Source/kungfu.s#L10627) leaves the Wizard on the
right on frame 11,512. Thomas takes lethal damage on frame 11,692.

## Wait 50 more frames to put the Wizard behind Thomas

Keep the same 235 frames of Left. Now wait 1,440 frames, through frame
11,463. Hold Right for 730 frames. On frame 11,562, bit 0 of `$19` is
set. The [swap](Decomp/Source/kungfu.s#L10632) exchanges the two figures’
facing directions and world positions. The real Wizard stays in slot 5
and has all 48 health points. His double occupies slot 3.

| Post-frame event | Thomas | Wizard | Double |
| --- | ---: | ---: | ---: |
| Frame 11,521 · double allocated | 1,239 px | 1,279 px | 1,199 px |
| Frame 11,562 · swap | 1,239 px | 1,199 px | 1,279 px |
| Frame 11,566 · walking right | 1,243 px | 1,199 px | 1,283 px |
| Frame 11,920 · Wizard offscreen | 1,642 px | 1,444 px | 1,680 px |
| Frame 12,000 · double blocks Thomas | 1,667 px | 1,504 px | 1,680 px |
| Frame 12,120 · Wizard closes in | 1,667 px | 1,594 px | 1,680 px |
| Frame 12,134 · swap back | 1,667 px | 1,680 px | 1,603 px |
| Frame 12,138 · double vanishing | 1,667 px | 1,680 px | 1,603 px |
| Frame 12,168 · double gone | 1,667 px | 1,680 px | — |

All positions use world x. The [double](Decomp/Source/kungfu.s#L9546)
tracks 40 px ahead while Thomas walks, until it reaches the cap at
1,680 px. It has the same 13 px stopping distance as the Wizard. A
[normal strike](Decomp/Source/kungfu.s#L7398) skips its damage routine.
Thomas stops 45 px short of the stairs.

There is a tempting exception. [Dismissal](Decomp/Source/kungfu.s#L10656)
compares only the low screen bytes. On frame 11,920 the Wizard is at
screen x = −28 px and the double is at x = 208 px. The Wizard’s low byte
reads 228. If dismissal chose then, the Wizard would stay behind Thomas.
The delay at `$38` has expired, but the [range flag](Decomp/Source/kungfu.s#L10674)
is clear. On frame 12,133 the Wizard is back in range at screen x = 131 px.
The double at 208 px is farther right. The Wizard takes its place on
the next update.

This is a reachable exception to the claim that slot 5 always stays
ahead. Thomas still stops short of the stairs. The
[geometry proof](Physics/StairGate.lean) assumes a positive tracking
offset and current screen coordinates. At dismissal, the theorem
`visible_dismissal` derives the shared screen page when the Wizard is
on screen, the camera is legal, and the double stays within 127 px
of Thomas and between world positions 1,024 px and 1,680 px.
The [timer proof](Physics/WizardClock.lean) does not need those assumptions
for a fast run. Even allowing immediate stair entry when the wait ends,
`double_cost` requires at least 12,704 frames under its ordinary movement
and bonus assumptions. That is 66 frames slower than 12,638 frames.

## Repeat the swapped run

From the repository root, set `ROM` to your US image and `MOVIE` to the
verified movie or its P1 stream with the neutral tail used for coverage.

```sh
cargo run --release --locked -p lemurs-nes-kungfu-search --bin wizard -- "$ROM" "$MOVIE"
```

The [checker](crates/search/src/bin/wizard.rs) verifies the cartridge,
the source input and the edited input before replaying from power-on.
It checks the timer, the live boss, both swaps and all 642 steps between
consecutive frames with a double present. The Wizard led on 69 steps,
the double led on 571 steps and the pair swapped twice. These checks
cover post-frame positions. A picture can show the old positions after
the program has moved the figures.
