# Kung Fu · Skim and Onyx reach the final stairs in 145 updates

**TL;DR** Skim already leads Onyx by 33 frames when Thomas starts the final walk, and both runs take 145 frames to enter the stairs.

| QuickNES, from power-on | Onyx | Skim |
| --- | ---: | ---: |
| Ready to walk left at x = 242 px | frame 13,011 | frame 12,978 |
| Reach x = 80 px | frame 13,155 | frame 13,122 |
| Attempt the next pixel and enter the stairs | frame 13,156 | frame 13,123 |

The [visible finish](Search.md) follows stair entry by 2 frames.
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
  six slots even in a jump. In Onyx at frame 4,313, a kind 4 actor stops
  Thomas at a distance byte of 7. At 8 the test would pass. On floor 2
  an actor at Thomas’s exact position counts as being on the left.
- **An ordinary hit.** On floor 4 of Onyx, Thomas lands as he takes a hit on
  frame 9,121 and moves again 3 frames later. A grounded hit on frame 9,922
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

## Start a jump kick

1. Count the first airborne frame as frame 0.
2. For an early kick, tap B for 1 frame on frame 10 or frame 11.
3. For a later kick, release B on frame 12 and tap B for 1 frame
   between frame 13 and frame 23 inclusive.

On frame 12 the animation changes step. The game skips the attack handler,
but the controller poll still clears a released button. The [window](Physics/Jump.lean)
assumes an uninterrupted jump with no hit, grab or active attack. A kick can miss.

## Check the model

```sh
lake build Lemurs.NES.Games.KungFu.Physics.Check
lake env lean --run infra/ProofAudit.lean
```

The [trace checker](Physics/Check.lean) also accepts two private QuickNES
recordings of [NTSC Game A](cartridge.json). Each has 14,256 port-one bytes
(A in bit 0, Right in bit 7), an idle second port and 2,048 bytes of RAM
after each frame. The checker pins both SHA-256 digests per route.

```sh
check=Lemurs/NES/Games/KungFu/Physics/Check.lean
lake env lean --run "$check" onyx "$ONYX_PADS" "$ONYX_RAM"
lake env lean --run "$check" skim "$SKIM_PADS" "$SKIM_RAM"
```

| Matched observations | Onyx | Skim |
| --- | ---: | ---: |
| Predicted walking fraction | 7,344 steps | 7,341 steps |
| World position while still playing | 7,339 steps | 7,336 steps |
| Floor 2 actor side | 3,726 checks | 3,722 checks |
| Button state on skipped calls | 1,487 checks | 1,481 checks |
| Airborne attacks inside the window | 32 attacks | 31 attacks |

The prototype’s separation notes swapped the limits for kinds 6 and 7.
Using 18 and 13 respectively gives 10 wrong predictions per route, first
on frame 9,871 in Onyx and frame 9,838 in Skim. Using 13 and 18 agrees
with the cartridge table at `$9BA7` and both traces.

The original `lemurs-proto` experiment at revision `48b72d7b`
(`phase2/longplay/decomp/kungfu/input-proof`) tried 256,935 single-frame
input changes on Skim. All 8,825 airborne attack starts fell in the window.
The table here checks only the two saved runs.
