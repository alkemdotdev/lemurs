# Kung Fu · Read the US program in assembly and C

**TL;DR** The [assembly](Source/kungfu.s) and [C translation](Source/kungfu.c) cover the same 8,355 mapped instructions and share 451 address-specific comments.

Start with the [routine index](Source/Index.md) to compare an instruction
in both languages, or use the [RAM index](Source/Memory.md) to find which
instructions read and write each field. The [source guide](Source/README.md)
explains how to edit the notes, check a standalone split and regenerate
the listings from your US cartridge.

This directory is a Git subtree. It includes the US source, address map,
measurement summaries, proof templates and research notes. The original
graphics, audio data, recordings, RAM dumps and rebuilt image stay local.
The C retains registers and stack operations. We have not recovered the
original development sources or proved every game state equivalent.

Run `python3 check_source.py --compile` from this directory to check the
listings with blank assets. Use `python3 check_source.py --rom "$ROM"`
to compare all 40,976 bytes with your US image. The remaining commands
in this guide use the full Lemurs checkout.

## Follow a frame through the program

The [US map](Map.md) accounts for all 32,768 program bytes.
The [assembler](Disassemble.md), [C translation](Lift.md),
[execution coverage](Coverage.md) and [C replay](ReplayC/README.md)
check different claims. Use the articles and notes below to trace a
particular result back to its source.

| Mechanism | What we checked |
| --- | --- |
| [Game modes](Modes.md) | Menu choices, preparation, play, death, floor changes and the second loop. |
| [Display](Display.md) | Thomas’s background tiles, sprites, queued jobs and the five-picture delay at Mr. X’s health bar. |
| [Controller](Dispatch.md) | When the input handler runs and how releasing B clears a latch even on a skipped update. |
| [Jump](Arc.md) | Uninterrupted arcs, the pause for a strike and early landings caused by hits. |
| [Enemy groups](Spawns.md) | Random state, formation delay, slot reuse and arrival order. |
| [Knife](Knife.md) | Collision before movement, hits on release and the lethal hit on the stairs. |
| [Bosses](Boss.md) | Attack reach, repeated contacts and the nine points added to the Giant’s kick. |
| [Score](Score.md) | Decimal carries, bonus payouts and the extra life. |
| [Camera](Pixel.md) | The per-pixel calls, position at the edge and the stair decision. |

### Compare the two stopping distances

With current measurements and a saved direction, the Lean proof reduces
the six-slot scan to a distance test. An enemy blocks Thomas when it is
**strictly ahead** and the gap is **at most its stopping distance**. At a
gap of 18 px the Giant lets Thomas walk and Mr. X stops him. A tie blocks
neither direction.

| Enemy | Kind | Last gap that blocks |
| --- | --- | ---: |
| Knife thrower, staff fighter, boomerang thrower | 2, 3, 4 | 8 px |
| Giant | 5 | 10 px |
| Wizard and double | 6, 8 | 13 px |
| Mr. X | 7 | 18 px |

The US table supplies the seven distances. Enemy names follow the
[Spartan X labels](https://github.com/ghostdogtm/spartan_x_disassembly/blob/e415392a46b6f1b99a60e24d2a9d1f627fdc7ca0/tools/labels/const.txt).
The two recorded bosses occupy slot 5. Kind 8 does not appear in our
faster replay. Other kinds can still hurt Thomas or grab him.

## Change the opponent and keep the same gap

From the repository root, run the [executable model](../Main.lean)
without a cartridge. Left requests negative movement.

```sh
echo '{"version":1,"check":"walk","prior":"left","playerX":299,"fraction":224,"actors":[{"kind":5,"x":281}]}' | lake exe kungfu-model
echo '{"version":1,"check":"walk","prior":"left","playerX":299,"fraction":224,"actors":[{"kind":7,"x":281}]}' | lake exe kungfu-model
```

The first example requests 2 px left and resets the fraction to 0.
The second requests 0 px and keeps 224. Both examples use the Giant’s
position. The [actual comparison](../articles/spacing.astro) uses the
same gap at different positions. The command accepts up to six actors,
`left`, `right` or `idle`, X positions from 0 px through 32,767 px and
a walking fraction from 0 through 255.

## The game stores different numbers for the same gap

The [distance rule](../Physics/Geometry.lean) takes the 16-bit difference
between the actor’s X and Thomas’s X. For an actor on the left the game
complements the difference. For an actor on the right it subtracts 1
from the low byte alone. A tie uses that second calculation.

| Actor relative to Thomas | Stored value | Can block a step toward it? |
| --- | ---: | --- |
| 18 px left or right | 17 | Only at a limit of 18 px |
| Same position | 255 | No |
| 256 px left | 255 | No |
| 256 px right | 511 | No |

The discrepancy at a multiple of 256 px never changes this decision.
Both possible values exceed every limit. Within 18 px and away from a
tie, the stored value is the gap minus 1. Testing that value against a
strict limit gives the inclusive distance rule above.

## Both ends of the tower use the same stair test

During play, Thomas’s world X equals the camera scroll plus 128 px
minus a signed offset. While the camera scrolls, that offset stays at
zero. When the background stops, the offset accounts for the rest of
the walk. On rightward floors, reflect X across the tower by subtracting
it from 1,792 px. All five exits then sit at x = 80 px.

| In the 3:30.287 run | Floor 3, leftward | Floor 4, rightward |
| --- | ---: | ---: |
| Scroll at the stairs | 64 px | 1,472 px |
| Final offset | 112 px | −112 px |
| Actual world X | 80 px | 1,712 px |
| First frame at the edge | frame 7,529 | frame 10,084 |
| First frame on the stairs | frame 7,529 | frame 10,085 |

The [camera model](../Physics/Camera.lean) moves one pixel at a time.
`recover` proves that a legal camera state is determined by X.
`step_eq` reduces any sequence of pixels in one direction to a clamped
position and one comparison. The [route theorem](../Route.lean)
`stairs_equiv` proves that trying to pass x = 80 px gives the same
stair signal on both floor orientations. A two-pixel request from
x = 81 px reaches the edge with its first pixel and triggers the stairs
with its second. A one-pixel request needs another attempt.

## Check the actual cartridge instructions

Use Lean from `lean-toolchain` and set `ROM` to the local
[US NTSC cartridge](../cartridge.json). Run from the repository root.

```sh
lake build Lemurs.NES.Games.KungFu.Decomp.Verify Lemurs.NES.Games.KungFu.Physics Lemurs.Hardware.MOS6502.Step
lake env lean --run Lemurs/NES/Games/KungFu/Decomp/Verify.lean "$ROM"
```

[Verify.lean](Verify.lean) checks the file and payload digests, then reads
the regions below from the 32 KiB program after the 16-byte header.
It combines the [movement](Proof.lean.inc), [input](Dispatch.lean.inc)
and [camera](Pixel.lean.inc) templates, supplies the selected bytes
to that temporary source, compiles it, checks the theorem
dependencies and runs `leanchecker --fresh`. The temporary directory
is private and removed after the check. The public tree contains no
cartridge bytes. The ordinary repository audit checks the reusable
[arithmetic](../Physics/Bytes.lean) and geometry without the private proof.

| US CPU range, inclusive | What the kernel checks |
| --- | --- |
| `$B9DA–$BA08` | `distance_exact` checks the two distance bytes for one loop iteration, for each slot from 0 through 5 and every pair of 16-bit positions. |
| `$BA0F–$BA35` | `side_exact` checks that the flag is 1 exactly when Thomas’s X is at least the actor’s X, for the same six slots. |
| `$A696–$A6D0` and `$9BA7–$9BAD` | `gate_cached` checks the scan against the stored fields. `gate_exact` connects those fields to the geometric decision. |
| `$A6D1–$A6E2` | `walk_exact` checks the fraction and both pixel counters. `request_exact` connects a permitted step to the entry at `$A6D1` and the result at `$A6E3`. |
| `$A7E9–$A7F4` and `$9B7A–$9B7C` | `probe_exact` checks that reaching the threshold writes the direction code to the probe. A miss leaves its previous value alone. |
| `$A6F6–$A707` | `stairs_exact` checks the mode change, direction reset and first slot reset. `exit_join` links the two tests to [the progression model](../Physics/Progress.lean) given a cleared probe, its preserved result and an unchanged floor direction. |
| `$A6E3–$A6F5`, `$A797–$A825` and `$9B6E–$9B7F` | [Pixel.walk_to_stairs](Pixel.md) follows a permitted step from the scan at `$A696` through the stack calls, pixel loop and final stair decision. |
| `$87B5–$87DF`, `$9019–$9022` and `$A587–$A58F` | [Dispatch](Dispatch.md) checks the input comparisons, polling latch and fresh attack bits at the stated boundaries. |

The proof executes [the shared NES CPU](../../../../Hardware/MOS6502/Step.lean)
on straight-line blocks and checks both sides of the conditional branches.
`core_rfl` submits a reflexivity term whose type the kernel must check
by reducing the instruction fetches. The scan stops on its first exit.
It selects `$A734` for idle, `$A76B` for a block or `$A6D1` for a walk.
Slot 5 comes first. The order changes which blocker the game encounters
first, but the yes-or-no answer depends only on whether any slot blocks.

On 1 January 2027 the combined private check audited 348 theorem declarations
with Lean 4.33.1. We changed one byte at a time in temporary proof inputs
after checking the original cartridge. Each change broke its proof.

| Changed value | First failed check |
| --- | --- |
| Mr. X limit from 18 px to 17 px | `lowCheck` |
| Fraction increment from 32 to 33 | `toCarry` |
| Branch target in the side comparison | `chooseByte` |
| Left edge offset from 112 px to 113 px | `edgeBranch` |
| Branch target in the stair decision | `probeDirection` |

### Where the proof stops

- The comparison starts at the named instruction boundaries. It assumes
  ordinary RAM and no interrupt service during the selected instructions.
  It does not compare cycle counts, PPU effects or whole console states.
- The saved direction must encode idle, right or left. To use coordinates
  directly, every X must be below 32,768 px and the cached measurements
  for nonzero kinds must still agree with the positions. The theorem
  using cached fields alone does not require that geometry assumption.
- A permitted walk from a valid camera state now has a connected proof.
  At `$A6F6` it compares world X, scroll, offset, fraction and stair signal.
  At `$A708` or `$A716` it compares the branch, mode, direction and first
  slot. Entering the stairs means incrementing mode 2 to mode 3.
  The stair comparisons read no boss flag. This leaves open whether
  Thomas can reach the edge before the boss falls.
- We have not proved the caller establishes each precondition, the full
  frame produces a particular image, or the whole game follows the
  ordinary route. The C replay checks concrete executions.

## The two runs check where these assumptions hold

The [pinned trace check](../Physics.md#compare-predicted-movement-with-the-two-recordings)
compares 48,294 active actor measurements in two full Game A runs.
All 14,675 next-position checks that stayed in play matched, including
34 blocks. The camera model matched all 14,685 updates including the
10 that entered the stairs. It predicted scroll, signed offset, world X
and the resulting mode on each update.
These are observations at frame boundaries. A machine proof of the caller
must also account for changes inside each frame.

On floor 3, Thomas stays at x = 299 px for 25 updates. The Giant is
18 px away and no slot blocks a left step. The saved direction is idle
for all 25 checks even though the recording holds Left on 7 frames.
The first left step comes on frame 7,318. This shifts the search to how
the game saves a direction after a landing, hit or attack.

The prototype’s two instruction logs for this run agree. The game polls
the controller on all 25 frames and calls the input handler on 15.
Here are the 7 frames with Left held. The logs describe this input only.

| Frame | What happened |
| --- | --- |
| 7,301 | The handler ran during a punch. The saved direction stayed idle. |
| 7,307, 7,309, 7,314 and 7,316 | The game skipped the handler. |
| 7,315 | The handler ran its airborne path. The saved direction stayed idle. |
| 7,317 | The handler saved Left for the next step. |

## Earlier reverse engineering

The prototype at `48b72d7b` contains bonus, floor-order, jump-input,
separation and stair studies under `phase2/longplay/decomp/kungfu`.
Additional walk, collision, geometry, timing and execution-trace studies
survive in the local prototype checkout. Those studies identified the
routine boundaries. Matching a trace establishes only the states visited.
The old separation notes also reversed the limits for kinds 6 and 7.

[ghostdogtm’s disassembly](https://github.com/ghostdogtm/spartan_x_disassembly/tree/e415392a46b6f1b99a60e24d2a9d1f627fdc7ca0)
reports an exact rebuild of the Japanese release. The author distinguishes
[tested labels from inferences](https://github.com/ghostdogtm/spartan_x_disassembly/blob/e415392a46b6f1b99a60e24d2a9d1f627fdc7ca0/docs/STATUS.md).
We used the [symbol map](https://github.com/ghostdogtm/spartan_x_disassembly/blob/e415392a46b6f1b99a60e24d2a9d1f627fdc7ca0/tools/labels/rom.txt)
as a cross-check and read the US cartridge independently. We did not rebuild
the Japanese image.

| Routine or table | Japanese label address | US address |
| --- | --- | --- |
| Enemy stopping distances | `$9B89` | `$9BA7` |
| Player input handler | `$A47D` | `$A482` |
| Floor movement | `$A691` | `$A696` |
| Distance loop, including setup | `$B9D3` | `$B9D8` |
| Side loop, including setup | `$BA08` | `$BA0D` |

The table moves by 30 bytes and the listed routines by 5 bytes. A single
offset would misidentify the limits. For other starting points see
[eien86’s US RAM map](https://tasvideos.org/UserFiles/Info/638218289888024660)
and [Puffweet’s mode and memory notes](https://www.puffweet.com/2026/06/14/reing-kung-fu-for-nes-part-3/).
