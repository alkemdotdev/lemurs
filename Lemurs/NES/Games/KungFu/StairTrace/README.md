# Kung Fu · Thomas enters the stairs 20,721 CPU cycles before the lethal hit

**TL;DR** On frame 7,568 of the delayed floor 3 exit, Thomas takes the stairs at x = 80 px with 1 health point before a knife knocks him back to x = 84 px.

## Read the writes in order

After the knife on frame 7,384, hold Left. In the 3:30.653 run Thomas
enters the stairs on frame 7,551 with 1 health point. Now release Left
for 17 frames starting on frame 7,510. He enters on frame 7,568 with
the same health and position. Both runs defeated the Giant on frame 7,369.

The [CPU probe](Trace.rs) records watched writes in execution order.
It rebuilds working RAM from CPU writes and checks all 2,048 bytes
against the scalar engine after each picture. These
five writes occur within frame 7,568 of the [delayed run](../Search.md#floor-3--taking-the-knife-at-the-stairs-costs-55-frames).
The CPU clock counts elapsed cycles from boot, including reset and DMA.
X is Thomas’s world coordinate at the write.

| CPU clock | Instruction | Change | X |
| ---: | --- | --- | ---: |
| 225,410,393 cycles | [`$A706`](../Decomp/Source/kungfu.s#L3560) | The increment writes the old mode 2 back to `$51`. | 80 px |
| 225,410,394 cycles | `$A706` | Mode 2 becomes mode 3. The stair sequence has started. | 80 px |
| 225,431,115 cycles | [`$C476`](../Decomp/Source/kungfu.s#L7675) | The knife subtracts 12 points from 1. The health byte wraps to 245. | 80 px |
| 225,431,255 cycles | [`$C52E`](../Decomp/Source/kungfu.s#L7774) | After knockback the game writes 255 to the health byte. | 84 px |
| 225,431,263 cycles | [`$C534`](../Decomp/Source/kungfu.s#L7776) | The knockout flag changes from 0 to 255. | 84 px |

An end-of-frame sample hides both the position at entry and the brief
value 245. The knockout flag alone does not spend a life. The life
counter increases from 3 to 4 on frame 8,327. Floor 4 loads on frame
8,521, **55 frames later** than in the uninterrupted run.

## What stood between Thomas and the stairs

We traced the 3:30.287 run, the 3:30.653 run and the delayed exit.
All **15 stair entries** occurred after the boss’s last damage write.
At every entry, the boss health byte held 246, 253 or 255. The active
flag at `$7E`, the state of object slot 5 at `$85` and its type at
`$8C` were all zero. No run lost a life.

Each run wrote to `$55`, `$58`, `$59` and `$5F` a total of 28 times.
Of the 11 writes to `$5F`, the first cleared RAM during startup.
The [load instruction](../Decomp/Source/kungfu.s#L1149) made the
other 10 writes, twice per floor. Only four of those copies changed
the active floor. Across all three runs, the 15 boss damage events,
15 entries and 12 room changes matched the recorded frames.

## The saved floor reaches 5 for 14 CPU cycles

Floor indices start at 0. On frame 13,859 of the 3:30.287 run, the
[bonus handler](../Decomp/Source/kungfu.s#L2183) increments player 1’s
saved index at `$58` from 4 to 5 at 412,758,453 CPU cycles. It resets
the index to 0 at 412,758,467 CPU cycles and selects mode 6 at
412,758,481 CPU cycles. The active floor at `$5F` stays at 4. A frame
comparison sees only 4 changing to 0 in the saved copy.

## Repeat the audit

Use Python 3.10 or later and the repository’s Rust toolchain. The first
command needs no cartridge. It builds eight tiny NROM programs and runs
them on the scalar CPU. At each of `$005F`, `$085F`, `$105F` and `$185F`,
one program writes 2 over 0 and another increments twice. Both end with
2 in the same RAM cell. The second must emit both writes of each
increment. A store to `$205F` must stay outside the RAM log.

```sh
audit=Lemurs/NES/Games/KungFu/StairTrace/audit.py
python3 -B "$audit"
```

Set `ROM` to the [US cartridge](../cartridge.json). Set `PRIVATE` to
the directory containing the [raw one-byte controller rows](../Decomp/Coverage.md#repeat-with-a-local-cartridge)
for the three [pinned inputs](../splits.json). Their IDs in command order
are `Skim`, `Lapis` and `Ghost`. Each starts from power-on in a fresh
process with two neutral pictures before row 1. Port 2 stays neutral.

```sh
python3 -B "$audit" "$ROM" "$PRIVATE/skim.pads" "$PRIVATE/lapis.pads" "$PRIVATE/ghost.pads"
```

Use `--writes` to list all watched writes. Use `--indices` to see
per-instruction ranges. The [driver](audit.py) checks the one-player
input rules, identifies known recordings by SHA-256 and compares the
observed damage, entry and load frames with those recordings. It accepts
unlisted legal inputs for investigation and labels them as candidates.
It never grades a finish.

## Scope

The probe wraps the [scalar bus](../../../crates/accelerator/src/bus.rs)
in a temporary build. It observes writes after reset, including repeated
values, interrupt entry and RAM mirrors. It checks boss health at `$04A5`
separately from game mode. The boss damage instruction must move a
nonnegative byte into the negative range in play mode, with slot 5
holding that floor’s boss type. Exactly 0 health still survives.

We repeated each recording from power-on. The stair entries, boss
damage and floor changes agreed on both passes. We also checked the
[index limits](../FloorWrites.md) at 155 instruction addresses per
recording. All 2,972,920 writes across one pass met the limits.

| Recording | Indexed writes checked |
| --- | ---: |
| Two-frame turn · 3:30.287 | 990,514 writes |
| Uninterrupted exit · 3:30.653 | 987,432 writes |
| Delayed exit · frame 7,568 | 994,974 writes |

These are observed ranges. Unexecuted instructions and untested inputs
could behave differently.
