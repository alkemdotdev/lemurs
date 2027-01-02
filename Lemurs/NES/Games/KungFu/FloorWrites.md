# Kung Fu · The tally advances the saved floor before the room changes

**TL;DR** In 655,360 isolated calls to the US tally routine, the game advanced the selected record only when both timers were zero and always left the loaded floor alone.

At the end of floor 2 in the [3:30.287 run](README.md), the saved floor
changes on frame 5,375. The room changes on frame 5,898. The 523 frames
between them include an intermission. Counting a transition when the
first number changes makes the next room look available too early.

## Follow one player through five floors

The game stores a floor as an index from 0 to 4. `$55` selects the player.
`$58` and `$59` hold the two saved indices. `$5F` selects the room in play.
The [CPU write trace](StairTrace/audit.py) includes writes that repeat
the old value. Movie frames start at 1 after two neutral pictures.

| Destination | Saved at `$8C44` | Loaded at `$8532` | Same room copied again |
| --- | ---: | ---: | ---: |
| Floor 2 | frame 2,862 | frame 2,885 | frame 2,898 |
| Floor 3 | frame 5,375 | frame 5,898 | frame 5,911 |
| Floor 4 | frame 8,421 | frame 8,444 | frame 8,457 |
| Floor 5 | frame 10,978 | frame 11,501 | frame 11,514 |

The [entrance script](Decomp/Source/kungfu.s#L498) calls the
[copy routine](Decomp/Source/kungfu.s#L1138) twice, 13 frames apart
in each of these rooms. The first copy sets the new room. Neither
copy increments it.

The [stair table](Decomp/Source/kungfu.s#L718) sends steps 5 and 9
to [the same routine](Decomp/Source/kungfu.s#L2177). It waits for
`$38` and `$39` to clear. The 6502 then increments the active saved
floor, writing the old byte before the new byte. After floor 5, it
writes **4, then 5, then 0** to the same address in a single call.
On frame 13,859 the CPU writes 5 on cycle 412,758,453 and 0 on cycle
412,758,467. The 5 lasts **14 CPU cycles**. The loaded room stays at
index 4 as the routine increments the lap and starts the rescue. See the
[second loop](Decomp/Modes.md) for the later load.

## Account for other writers

The [scanner](check_floor.py) decodes all 8,355 mapped US instructions.
Of 1,877 memory store or modify sites, 236 can touch at least one
of the four watched bytes if we give them arbitrary indices and pointers.
The scan includes wrap at 256 for zero-page indexing, wrap at 65,536
for absolute indexing and all four CPU RAM mirrors below `$2000`.
Stack pushes stay on page 1.

| Addressing | Sites | Condition used to narrow the set |
| --- | ---: | --- |
| Direct | 6 sites | No assumption about index registers. |
| Zero page plus X | 217 sites | X is 0 or 1 for player records, at most 39 at `$8331`, at least 240 at `$8367` and at most 21 at the remaining 210 sites. |
| Absolute plus Y | 9 sites | Y is at least 96 at `$84F4` and at most 81 at eight hitbox stores. |
| Indirect plus Y | 4 sites | Enter the [reset](Decomp/Source/kungfu.s#L755) and [room](Decomp/Source/kungfu.s#L1106) clear loops normally with no interruption or pointer corruption. |

These are sufficient bounds on each write. For example, the eight
hitbox stores use bases 0 through 3. Even 3 + 81 stops one byte short
of `$55`. With X = 22, a store at base `$3F` could already hit `$55`.
The [timer loop](Decomp/Source/kungfu.s#L847) starts at 19 or 39
and counts down. The [demo loop](Decomp/Source/kungfu.s#L886) clears
`$F0` through `$FF`.

The [knife hit on frame 7,568](Search.md#floor-3--taking-the-knife-at-the-stairs-costs-55-frames)
puts those limits to a harder test. That recording reached 155 of the
226 indexed sites. All 994,974 writes stayed within their bounds,
including repeated writes by modify instructions. Across 141 of the
210 ordinary zero-page sites, the largest observed X was 16. The
eight hitbox stores used Y = 4. The remaining 71 indexed sites
did not execute in that run.

Under those bounds only eight instruction addresses can write the four
fields after reset. The reset loop itself clears all four at `$8277`.

| Instruction | Effect |
| --- | --- |
| [`$8436`, `$8438` and `$8440`](Decomp/Source/kungfu.s#L998) | Title setup resets both saved records and selects player 1. |
| [`$8532`](Decomp/Source/kungfu.s#L1149) | Copy the active saved index to `$5F`. |
| [`$88B5`](Decomp/Source/kungfu.s#L1626) | After a nonfinal life loss in two-player mode, switch if the other player has lives. |
| [`$8949`](Decomp/Source/kungfu.s#L1720) | After game over, switch if a player survives. Otherwise return to the title. |
| [`$8C44` and `$8C4E`](Decomp/Source/kungfu.s#L2183) | Increment the active saved floor, then reset it if the new index is at least 5. |

On a normal one-player retry the game reloads the same record. In
two-player mode the room can change because the players reached
different floors. Neither switch advances a saved record.

## Break one assumption

Inject 7 into the player selector in a test state. Set both timers
to zero and the loaded floor to index 2. Now `$58 + 7 = $5F`.
The same increment changes the loaded room to index 3 and leaves
both saved records alone. This is a synthetic control. We have no
input that sets the player number to 7.

## Check the US routines

From the repository root, set `ROM` to the [US image](cartridge.json).
The checker needs Python 3.10 or newer and the project's Rust toolchain.

```sh
python3 -B Lemurs/NES/Games/KungFu/check_floor.py "$ROM" --list
```

The [CPU harness](FloorWrites.rs) uses the scalar NES instructions on
synthetic RAM with no interrupts or DMA. It tests the warm and cold
clear branches, room clear and invalid selector. It runs the load through
`$8532` for 2 players × 5 floors × 256 lap values. It runs the tally from
`$8C3C` to the return instruction for 2 players × 5 floors × 65,536 timer
pairs, holding other RAM fixed. Only 10 calls write a watched field.
Each writes the expected sequence and selects the expected mode.

For the timing table, set `PADS` to the 14,256-row input stream for the
two-frame turn in [the pinned splits](splits.json). For the index check,
set `KNIFE` to the recording with health byte 255 at the third stairs.
Both commands run the full emulator with two neutral startup pictures and a neutral second pad.

```sh
python3 -B Lemurs/NES/Games/KungFu/StairTrace/audit.py "$ROM" "$PADS" --writes
python3 -B Lemurs/NES/Games/KungFu/StairTrace/audit.py "$ROM" "$KNIFE" --indices
```

[Lean proves the model rules](Physics/Modes.lean#L306) for the
handoff and wait. The CPU checks exercise the corresponding cartridge
paths. A full reachability proof still needs to show that every legal
input preserves the index bounds, enters the loops normally and reaches
the tally only after a valid stair entry. The floor writes alone cannot
rule out climbing past a living boss.
