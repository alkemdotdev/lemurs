# Kung Fu · The last 162 pixels and stair entry take 145 frames

**TL;DR** Both runs take 145 frames to enter the stairs after Thomas starts walking left at x = 242 px.

| QuickNES, from power-on | 3:30.836 run | 3:30.287 run |
| --- | ---: | ---: |
| Ready to walk left at x = 242 px | frame 13,011 | frame 12,978 |
| Reach x = 80 px | frame 13,155 | frame 13,122 |
| Attempt the next pixel and enter the stairs | frame 13,156 | frame 13,123 |

In the first run, Thomas leaves floor 3 with 12 health points. In the
second, he turns right for 2 frames after the staff fight and leaves floor 3
with 1 health point. The [visible finish](Search.md) follows stair entry by 2 frames.
Both walks start with 32 in the player’s fractional byte (`$049E`).
Each permitted update adds 32 and moves Thomas 1 px, or 2 px if the
addition carries. Eight updates move him 9 px and restore the fraction.

[Walk.last_walk](Physics/Walk.lean) uses the shared NES CPU’s addition
with carry clear. After 144 uninterrupted updates, Thomas has covered
162 px. The next pixel attempt triggers the exit. This assumes no other
displacement. The [stair animation](Model.lean) uses a different fraction
(`$049D`).

## Enemies can block a step or interrupt the walk

- **An actor ahead.** Movement uses the previous direction and checks
  six slots even in a jump. On frame 4,313 of the slower run, a kind 4 actor stops
  Thomas at a distance byte of 7. At 8 the test would pass. On floor 2
  an actor at Thomas’s exact position counts as being on the left.
- **An ordinary hit.** On floor 4 of the slower run, Thomas takes a hit as
  he lands on frame 9,121 and moves again 3 frames later. A grounded hit on frame 9,922
  sets a 10-tick counter and costs 13 frames before movement resumes.
  The grab on frame 9,766 also costs health but leaves the counter at zero.
- **The Wizard’s counter.** In the [four-punch model](Physics/Contact.lean),
  avoid a counter by leaving 16 unfrozen updates between nonlethal punches.
  A lethal fourth punch skips the check. If the final gap takes at least
  10 frames and there are no stalls, the minimum span is 42 frames.
  The last gap is an assumption.

The [separation proof](Physics/Contact.lean) assumes limits on both Thomas
and the boss. The [floor-order proof](Physics/Progress.lean) assumes ordinary
exits, one advance per tally and a fifth-floor rescue gate. Neither rules
out skips in the game. The exit test itself never checks boss health.

## Press B on airborne frame 10 or 11 for an early jump kick

1. Count the first airborne frame as frame 0.
2. For an early kick, tap B for 1 frame on frame 10 or frame 11.
3. For a later kick, release B on frame 12 and tap B for 1 frame
   between frame 13 and frame 23 inclusive.

On frame 12 the animation changes step. The game skips the attack handler,
but the controller poll still clears a released button. The [window](Physics/Jump.lean)
assumes an uninterrupted jump with no hit, grab or active attack. A kick can miss.

## Compare predicted movement with the two recordings

```sh
lake build Lemurs.NES.Games.KungFu.Physics.Check
lake env lean --run infra/ProofAudit.lean
```

The [trace checker](Physics/Check.lean) also accepts two private QuickNES
recordings of [NTSC Game A](cartridge.json). Each has 14,256 port-one bytes
(A in bit 0, Right in bit 7), an idle second port and 2,048 bytes of RAM
after each frame. The checker pins both [SHA-256 digests](splits.json)
per route. Set the `SLOW_` variables to the input and trace for the
3:30.836 run and the `FAST_` variables to those for the 3:30.287 run.
The first argument after the script path selects the recording.

```sh
check=Lemurs/NES/Games/KungFu/Physics/Check.lean
lake env lean --run "$check" onyx "$SLOW_PADS" "$SLOW_RAM"
lake env lean --run "$check" skim "$FAST_PADS" "$FAST_RAM"
```

| Matched observations | 3:30.836 run | 3:30.287 run |
| --- | ---: | ---: |
| Predicted walking fraction | 7,344 steps | 7,341 steps |
| World position while still playing | 7,339 steps | 7,336 steps |
| Floor 2 actor side | 3,726 checks | 3,722 checks |
| Button state on skipped calls | 1,487 checks | 1,481 checks |
| Airborne attacks inside the window | 32 attacks | 31 attacks |

The cartridge table at `$9BA7` gives separation limits of 13 for kind 6
and 18 for kind 7. Both traces agree. Swapping the limits gives 10 wrong
predictions per run, starting on frame 9,871 in the slower run and frame
9,838 in the faster one.

An earlier search tried 256,935 single-frame input changes in the faster
run. All 8,825 airborne attack starts fell in the window. The table here
checks only the two saved runs. The search counts come from
`phase2/longplay/decomp/kungfu/input-proof` in `lemurs-proto` at `48b72d7b`.
