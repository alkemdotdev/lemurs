# Kung Fu · An enemy can take a falling fighter’s slot on the same frame

**TL;DR** On floor 3, four occupied slots delay a group for 94 attempts before a new fighter takes slot 3 on frame 6,664 of the faster run.

On frame 6,569, the game queues four fighters. It first tries to place one
on frame 6,570. On every attempt through frame 6,663, all four ordinary
slots are still full. The [Lean model](../Physics/Spawns.lean) checks
which slots can open **before** the game tries again.

| Skim · frame | Remaining | Slot used | New world X |
| ---: | ---: | ---: | ---: |
| 6,569 | 4 fighters | None | — |
| 6,664 | 3 fighters | 3 | 1,132 px |
| 6,693 | 2 fighters | 2 | 1,099 px |
| 6,762 | 1 fighter | 0 | 1,027 px |
| 7,004 | 0 fighters | 3 | 757 px |

On frame 6,663, the fighter in slot 3 has fallen to y = 215 px. The
US routine at `$AD6F` advances the fall before comparing Y with 216 px.
At terminal speed, adding 4 px gives 219 px and releases the slot.
We infer this intermediate value from the routine. The next RAM sample
already shows the replacement at y = 135 px. Slot 2 is also free.
The scan at `$ACD4` checks slots in descending order, so slot 3 wins.
The status byte for slot 3 reads 1 in both samples.

## Two timers govern the first group

The first group starts on frame 487 of both recordings. Three fighters
enter from the left on frames 488, 508 and 556. The third arrival sets
a gap of 64 ticks and a rest of 120 ticks.

| Frame | Gap at `$33` | Rest at `$4A` | Event |
| ---: | ---: | ---: | --- |
| 556 | 64 ticks | 120 ticks | Last fighter enters |
| 620 | 0 ticks | 119 ticks | Final gap tick also removes the first rest tick |
| 739 | 0 ticks | 0 ticks | Rest ends |
| 740 | 0 ticks | 0 ticks | Game queues three more fighters |
| 741 | 32 ticks | 0 ticks | First fighter of the new group enters |

The game decrements the gap before calling the group routine. A nearby
boss or the inhibit flag at `$039B` can suspend the rest. For any initial
timers, [`no_early_decision`](../Physics/Spawns.lean) proves that at least
`max(gap − 1, 0) + rest` calls must pass without a decision.
`uninterrupted` proves that the next call reaches a decision if the gate
stays open. A decision can queue a group or leave the queue waiting for
a slot. `full` and `highest` prove when the four-slot scan fails and
which vacancy it selects. These proofs cover the model.

## How the US game chooses a fighter

The trace check takes the previous group state and the current player
facing, camera position, sector and sector timer. The cartridge supplies
the layout and delay tables. These addresses refer to the
[US NTSC revision](../cartridge.json).

1. **Advance the random state.** At `$833B`, shift `$18–$1F` right as
   one 64-bit number, most significant byte first. The new high bit is
   the exclusive OR of bit 1 of the old first two bytes. The routine
   at `$84E1` seeds each byte with 6 during ordinary game initialization.
2. **Queue a group.** At `$A9CA`, an empty queue reads the current
   sector at `$74`. Each floor has 74 entries starting at `$A2F6`.
   Bit 2 inhibits a new group. Bits 3 through 5 select a side pattern.
   The low two bits select a delay family by testing for zero. Bits 2
   and 3 of the **updated** `$1B` select a row in that family. The first
   two floors queue three fighters each time. The others queue four.
3. **Choose an edge.** On a later call at `$A9FE`, the pattern, remaining
   count and Thomas’s facing select the preferred side. The game tests
   the opposite side if needed. It checks the camera limits, the knife
   mask and whether the last arrival still waits outside the screen.
   An expired sector timer selects pattern 2 and a gap of 56 ticks.
   All 141 arrivals in these recordings used a live sector timer.
4. **Place the fighter.** For left arrivals, read the current sector.
   For right arrivals, advance the index by one. The game caps this
   index at 74. The high two bits choose kind 0, kind 1 or the low bit
   of the random byte for the selected slot. Enter at y = 135 px,
   either 10 px left of the camera origin or 266 px to its right.
5. **Reload the timers.** The game reads the gap at `$A2B4` using the
   selected delay row and the count left after this arrival. On the last
   arrival, the rest comes from the floor table at `$A2A0` plus 48 ticks
   on this difficulty.
6. **Check the knife counter.** The counters at `$037E` and `$037F`
   count arrivals separately on the right and left. At expiry, kind 2
   replaces the ordinary fighter. Floor 5 skips this step below a scroll
   of 512 px. In both runs the twelfth left arrival on floor 1 gives a
   knife thrower on frame 1,287. On floor 3 the eleventh right arrival
   gives one on frame 7,164 in Skim and frame 7,387 in Onyx.

## Check both recordings

Use the [pinned controller and post-frame RAM streams](../splits.json).
Frames count from 1 on each recording’s clock. From the repository root
run the following with the original US file and the four private inputs.

```sh
lake build Lemurs.NES.Games.KungFu.Physics.Check
check=Lemurs/NES/Games/KungFu/Physics/Check.lean
lake env lean --run "$check" skim "$FAST_PADS" "$FAST_RAM" --rom "$ROM"
lake env lean --run "$check" onyx "$SLOW_PADS" "$SLOW_RAM" --rom "$ROM"
```

| Checked with US tables | Skim | Onyx |
| --- | ---: | ---: |
| Active random updates | 7,341 updates | 7,344 updates |
| Ordinary group decisions and waits | 5,846 calls | 5,849 calls |
| Groups queued | 20 groups | 21 groups |
| Arrivals, including knife throwers | 70 arrivals | 71 arrivals |
| Occupied slot reused in one frame | 9 arrivals | 7 arrivals |
| Wrong delay choice with the previous random byte | 15 groups | 15 groups |

With the cartridge, every predicted group state, arrival, side, kind,
slot and position matched. Without `--rom`, the check still tests the
random updates, waits, counts, chosen slots, edge legality, knife
replacements and positions. Only the cartridge check predicts the
full delay, group selection, preferred edge and ordinary kind.

We changed one rule at a time in temporary copies of the model.

| Wrong rule | First difference in Skim |
| --- | --- |
| Choose the delay before shifting the random state | Frame 487 predicts index 24 at `$76`. The game stores 20. |
| Consume the last gap tick without testing for an arrival | Frame 508 predicts 2 fighters waiting. The game has 1 fighter waiting. |
| Scan the previous frame’s occupied slots | Frame 6,138 predicts slot 1. The game uses slot 3. |

## Where the comparison stops

The ordinary routine starts at `$A93E`. Floors 2 and 4 first dispatch to
`$AB3F` and `$AC2A` respectively. In Skim they switch to ordinary groups
on frames 3,736 and 9,404. The first group calls follow one frame later.
We check the random state during the other 1,495 active updates per run,
but leave the two special hazard generators outside this model.

The trace adapter projects slot releases from the previous sample.
It checks the terminal fall index when a falling fighter approaches the
removal height. It also accounts for ordinary enemies and spent floor 4
hazards leaving the screen. Other actor transitions, hits and changes to
the knife mask can affect a different run. The check starts each prediction
from recorded state. It does not generate the entire fight from controller
input or prove equivalence to the 6502 routine.
