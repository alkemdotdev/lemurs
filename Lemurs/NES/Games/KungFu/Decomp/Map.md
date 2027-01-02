# Kung Fu · Ten replays reached 7,329 of the 8,355 mapped US instructions

**TL;DR** Every observed instruction starts inside the US code map, and seven proposed instructions remain outside the paths we can trace from the known entry points.

The [map](Map.json) divides the 32,768 program bytes into 57 contiguous
ranges. Addresses are decimal integers. Each range includes `start` and
stops before `end`. Subtract `$8000` from a CPU address for its offset in
the program, then add 16 bytes for its position in the pinned
[cartridge file](../cartridge.json).

| Classification | Bytes | Independent check |
| --- | ---: | --- |
| 8,355 instructions | 17,437 bytes | Decode the documented opcodes, check every direct target and compare execution records. |
| 244 address pairs | 488 bytes | Resolve the two-byte little-endian words by label. |
| 117 split addresses | 234 bytes | Combine corresponding low and high bytes from six tables. |
| Ordinary data | 6,437 bytes | Check the PPU job format and preserve original spans. |
| Opaque audio regions | 8,148 bytes | Preserve original spans. The classification does not restrict reads to audio code. |
| Fill | 24 bytes | Verify the repeated byte in each of three spans. |

The [assembler](Disassemble.md) and [C translator](Lift.md) share the map.
All 361 symbolic addresses resolve. The generated C handles 2,544 blocks.
Read [the replay checks](ReplayC/README.md) for the difference between
checking a block and following its calls through the game.

## Reproduce the static and dynamic checks

Run this from the repository root with the US image. For the second
command, save the [ten-case address graph](Coverage.md) under `GRAPH`.
The third command compares the aggregate visit counts used by the
article’s [address book](../Book/Index.astro). It emits no game bytes.

```sh
study=Lemurs/NES/Games/KungFu/Decomp
python3 -B "$study/check_map.py" "$ROM"
python3 -B "$study/check_map.py" "$ROM" --graph "$GRAPH"
python3 -B "$study/check_map.py" "$ROM" --graph "$GRAPH" --index | cmp - "$study/Visits.json"
```

The [checker](check_map.py) starts with reset at `$8258`, the non-maskable
interrupt at `$82D6` and 66 distinct destinations from the game’s dispatch
tables. It follows branches, calls, jumps and return continuations to
8,348 starts. The IRQ vector points to `$FFF0` inside data. We left it
out of the roots. No decoded instruction clears the interrupt mask with
`CLI`. This observation alone cannot rule out another way to change the
processor status.

| Indirect jump | US table | Distinct destinations | Observed from this jump |
| --- | --- | ---: | ---: |
| `$83D6` | `$8000` and `$801C` | 25 | 25 |
| `$8AE5` | `$813E` | 7 | 7 |
| `$A844` | `$9B61` | 3 | 3 |
| `$A93B` | `$80F8` | 3 | 3 |
| `$ADE7` | `$9BAE` | 18 | 16 |
| `$AE9E` | `$A162` | 5 | 5 |
| `$D325` | `$CEC9` | 5 | 4 |

Across the five recordings and five menu controls, all 8,443 observed
edges agree with the map. We saw 63 of the 66 predicted jump pairs.
The object dispatcher never jumped to `$AC29` or `$D23F` in this sample.
A different path reached `$AC29`. Mr. X’s dispatcher never jumped to
`$D475` in those ten cases. We kept the three pairs in the map.
One [additional B press](Coverage.md#a-single-b-press-reaches-mr-xs-missing-block)
then reached `$D475` on frame 12,913. The later experiment brings the
combined count to 7,568 starts and 64 distinct jump pairs.

## Why seven instructions are provisional

Two no-ops at `$BA34–$BA35` follow a jump. Five instructions at
`$D59F–$D5A8` follow a return. They decode cleanly and match the shape of
code in the Japanese release. Neither static traversal nor the ten
recordings entered them. They account for 12 bytes. Another 1,019
instruction starts lie on the static paths but went unobserved.

At `$F87F` a branch could fall through to data at `$F881`. Its one known
predecessor sets a nonzero register, which takes the branch. All 963
visits in the sample reached `$F85A`. This says nothing about an
unobserved entry with a different processor status.

The picture data contains 70 distinct cartridge-backed PPU jobs. Two
share suffixes. Four identical bytes at `$9B05–$9B08` look like fill
after the last job. We count them as ordinary data because nothing in
the replay establishes their purpose. The palette copy at `$8536` even
reads one byte from `$DC00` in the region labeled audio.

## Relocating the Japanese symbols

We used [GhostDog’s symbol files](https://github.com/ghostdogtm/spartan_x_disassembly/tree/e415392a46b6f1b99a60e24d2a9d1f627fdc7ca0/tools/labels)
as a starting point. The [upstream credits](https://github.com/ghostdogtm/spartan_x_disassembly/blob/e415392a46b6f1b99a60e24d2a9d1f627fdc7ca0/README.md#credits-and-legal)
and [license](GhostDog.LICENSE) apply to the adapted names. The game
itself remains the property of its rights holders. We matched dispatch
tables, call targets and neighboring code boundaries on the US image.

| Anchor | Japanese | US | Shift |
| --- | --- | --- | ---: |
| Reset | `$8258` | `$8258` | 0 bytes |
| Non-maskable interrupt | `$82D8` | `$82D6` | −2 bytes |
| Game mode dispatch | `$8396` | `$8392` | −4 bytes |
| Title handler | `$8440` | `$8466` | +38 bytes |
| Read one controller | `$8FB7` | `$8FD9` | +34 bytes |
| Floor attributes | `$96E9` | `$9703` | +26 bytes |
| Object handlers | `$9B90` | `$9BAE` | +30 bytes |
| Player update | `$A47D` | `$A482` | +5 bytes |
| Knife thrower | `$BDE1` | `$BDEB` | +10 bytes |
| Award points | `$C548` | `$C547` | −1 byte |
| Boss phase table | `$CEBC` | `$CEC9` | +13 bytes |
| Mr. X walks | `$D31F` | `$D328` | +9 bytes |
| Object disappears | `$D8E9` | `$D8F0` | +7 bytes |
| PPU string writer | `$DB34` | `$DB3E` | +10 bytes |

The US index names 378 instruction starts, 271 working-memory locations
and 397 data or table locations. A label is a proposed interpretation.
The [instruction proofs](README.md#check-the-actual-cartridge-instructions)
and individual replay experiments say which interpretations have been checked.
