# Kung Fu saves the next floor before it loads the room

**TL;DR** In Skim, the US game saves floor 1 of the second loop on frame 13,859, loads it on frame 14,712 and enters play on frame 14,870.

After the final tally, look at the two copies of the floor number.
The saved index for player 1 (`$58`) is already 0. The loaded index
(`$5F`) stays at 4 through all three rescue stages. The same distinction
explains why the game can spend 500 frames between floors 2 and 3.

The [Lean model](../Physics/Modes.lean) checks the dispatch decisions.
The [timing rule](../Timing.lean) uses visible events. Both use one-based
movie frames, with RAM read after the frame. The tables below give
**frame numbers**. Floors in prose start at 1 and RAM indices start at 0.

## Follow one update

The US reset vector points to `$8258`. After initialization the CPU waits
at `$82D3`. The non-maskable interrupt (NMI) at `$82D6` transfers the
previous display commands, services timers, reads both controllers and
calls `$8392`. The game keeps two sets of handlers.

- With `$50 = 0`, the game blanks rendering. While `$35` is nonzero,
  `$83D9` uses `$6F` to clear the screen once. When `$35` expires,
  `$83B8` uses `$51` to look up a script pointer at `$800E`. It reads
  the old `$4F`, increments that byte and runs the corresponding step.
  Each script ends at `$8718`, setting `$50 = 1` and clearing `$4F`,
  `$20` and `$49`.
- With `$50 = 1`, `$83A1` uses `$51` to select a handler from `$8000`.
  The first play update follows the READY handler that writes mode 2.
  The update that enters mode 3 still finishes the play handler.

| `$51` | Active handler | Script used on the ordinary path | What moves play on |
| --- | --- | --- | --- |
| 0 | Title `$8466` | `$801C`, 4 steps | Start or title timeout selects mode 1. |
| 1 | READY `$8723` | `$8024`, 16 steps | Introduction, automatic movement and READY delay finish. |
| 2 | Play `$8786` | Direct entry | An exit starts mode 3. Losing a life leads to mode 1 or 4. |
| 3 | Stairs `$8AA7` | Direct entry | The payout selects mode 1, 5 or 6. |
| 4 | Game over `$8914` | Direct entry | The other player starts or the title returns. |
| 5 | Intermission `$897A` | `$8044`, 5 steps | When the scene ends, prepare mode 1. |
| 6 | Rescue `$8CC1` | `$804E`, 4 steps | After the third stage, prepare mode 1 with a longer delay. |

At `$8319`, either a pause (`$0366`) or a lock (`$0367`) skips timer
service. Otherwise `$49` advances modulo 256 and each positive timer
in `$21–$34` loses 1. When `$20` starts at zero, it reloads to 10 and
each positive timer in `$35–$48` also loses 1. On other updates `$20`
loses 1. The slow bank therefore ticks immediately after `$8718` and
every 11 running frames thereafter.

For modes 2 through 6, `$88CE` handles Start **after** timer service.
It skips demos and game over with no surviving player. A fresh press
toggles `$0366` and sets a 40-frame lock. Until the lock clears,
`$0369` cannot register a release. The mode handler still runs.
For example, stairs skip their subroutine while either pause byte is set.

## Release Start before pressing it on the title

The title script sets `$053B = 24`. Release both Start and Select to
clear it. With the latch clear, Select takes priority over Start. It cycles
`$54` through 1P A, 1P B, 2P A and 2P B and resets `$36` to 56 slow
ticks. Start copies bit 0 to `$53` and starts player 1 with 3 lives.
Bit 1 gives player 2 another 3 lives. With an idle second controller,
the game still takes turns in two-player mode.

A zero `$36` takes priority over both buttons. The demo sets `$0537 = 15`,
uses `$6B = 1` and reads actions at `$8184` with durations at `$81EE`.
In ordinary play `$6B` follows `$53`. A new Start or Select press
during the demo requests the title at `$836C`. Unattended, the tested
demo falls before its script terminator.

Both pinned runs activate the title on frame 7, clear the latch on
frame 8 and start on frame 9. The game runs the first floor script
from frame 30 through frame 45. Step 1 at `$8522` copies the active
player's saved lap and floor to `$5E/$5F`. Step 14 repeats the copy.
Step 7 at `$8563` initializes both health bars to 48 and selects the
floor direction from the low bit of the index. Step 12 at `$86A8`
starts a 28-tick introduction once per game, tracked by `$053C`.

The first introduction timer `$3A` expires on frame 343. With the low
scroll byte `$12` at zero, READY keeps setting `$37` to 8 slow ticks
and requests automatic movement. When `$12` first reads nonzero,
frame 401 sets `$053B = 15`. Frame 486 enters play as `$37` expires.
The first blank READY picture appears on frame 487.

## Separate walking, climbing and tallying

At `$A6F6` a matching [camera probe](README.md#both-ends-of-the-tower-use-the-same-stair-test)
increments the mode and sets `$38` to 5 slow ticks. On later updates
`$8AD6` indexes the table at `$813E` with `$60`.

| `$60` | US handler | Transition |
| --- | --- | --- |
| 0 | `$8AE8` | Wait for `$38 = 0`. Floor 5 goes directly to 6. The others go to 1. |
| 1 | `$8B43` | Select the background by direction, then enter 2. |
| 2 or 6 | `$8B4D` | Move the signed offset `$64` toward zero by 2 px per update. At zero set `$38 = 4` and enter 3 or 7. |
| 3 | `$8B88` | Walk until the previous projected X (`$94`) is below 92 px or at least 164 px. Set `$053B = 1` and `$21 = 4`. Then alternate the climbing pose every 12 frames. On the upward pose, subtract 8 px from Y if Y is at least 64 px. Otherwise enter 4. |
| 7 | `$8C6B` | When `$38` expires, arrange the rescue pose and enter 8. |
| 4 or 8 | `$8BF5` | Entry raises zero health to 1 and starts a 24-tick wait. Afterward, spend health every 2 frames until the result is negative. Set `$053B = 1`, then spend up to 8 timer units per frame. Underflow starts a 5-tick wait and advances to 5 or 9. |
| 5 or 9 | `$8C3C` | Wait for both `$38` and `$39` to clear, then advance the saved floor. |

See the [bonus model](../Model.lean) for the half-pixel walk and
[score model](../Physics/Score.lean) for the payout. A batch ending
**exactly at zero** needs another call. On Skim floor 1, the timer
reaches zero on frame 2,815. The game enters step 5 on frame 2,816.

| Run and floor | Enter stairs | Enter 4 or 8 | Enter 5 or 9 | Save floor | Load floor |
| --- | ---: | ---: | ---: | ---: | ---: |
| Skim 1 | 1,969 | 2,366 | 2,816 | 2,862 | 2,885 |
| Onyx 1 | 1,976 | 2,377 | 2,826 | 2,873 | 2,896 |
| Skim 2 | 4,481 | 4,877 | 5,330 | 5,375 | 5,898 |
| Onyx 2 | 4,494 | 4,888 | 5,341 | 5,386 | 5,909 |
| Skim 3 | 7,529 | 7,925 | 8,375 | 8,421 | 8,444 |
| Onyx 3 | 7,534 | 7,936 | 8,408 | 8,454 | 8,477 |
| Skim 4 | 10,085 | 10,480 | 10,932 | 10,978 | 11,501 |
| Onyx 4 | 10,118 | 10,513 | 10,965 | 11,011 | 11,534 |
| Skim 5 | 13,123 | 13,276 | 13,806 | 13,859 | 14,712¹ |
| Onyx 5 | 13,156 | 13,309 | 13,837 | 13,892 | 14,745¹ |

¹ These two loads use neutral input beyond the 14,256 recorded rows.

Saving index 2 or 4 selects the intermission. Its setup loads 44 slow
ticks into `$39`. Animation can return before the expiry check at `$89FC`.
On both runs each intermission adds 500 frames to the usual 23-frame
delay between saving and loading.

## The rescue cards lead into a second game loop

Clearing floor 5 resets the saved index and increments the active
player's lap byte. Rescue setup starts without the usual two-tick
delay. It loads `$39` with 27 slow ticks. After setup, the first tick
comes on the next update. This gives 287 frames before `$03A0` first
changes and 264 frames for each subsequent stage of 24 ticks.
At the end `$35` takes 3 slow ticks before the next floor script.

| Event | Skim | Onyx |
| --- | ---: | ---: |
| Timed finish, enemies disappear | 13,125 | 13,158 |
| Rescue handler active | 13,863 | 13,896 |
| First confirmed card picture | 13,865 | 13,898 |
| Stage 1 | 14,150 | 14,183 |
| Stage 2, neutral continuation | 14,414 | 14,447 |
| Begin floor preparation | 14,678 | 14,711 |
| Enter play in loop 2 | 14,870 | 14,903 |

The [pixel checks](../Replay.lean) supply the visible finish and
card times. The control model alone cannot certify a visible change.

## Zero health still leaves time to exit

In Skim, Thomas enters the second stairs with 0 health and 3 lives.
As a control, press Start on frame 9 and leave both controllers idle
afterward. Health reaches 0 on frame 857 and wraps to 255 on frame 862.
The game still shows 3 lives in RAM.

The negative-health actor path at `$AD6F` updates the fall. At `$ADC9`
it tests Y against 216 px. On frame 897, Y reaches 219 px. The player
branch at `$B253` sets `$0388` and `$36` to 16 and clears slot 6.
At `$8852`, a pending death needs both `$86` and `$36` clear before
`$8882` decrements the active life count. That happens on frame 1,069.
Demos take the title branch instead.

The saved records use `$55` to select player 1 or 2. Lap bytes are
`$56/$57`, floors are `$58/$59` and lives are `$5C/$5D`. After a loss
with lives remaining, a live second player gets the next turn.
Losing the last life enters mode 4 with `$36 = 36`. If another player
survives, that player takes over after the timeout. Otherwise a fresh
Start press can end the display early.

## Reproduce the checks

Use the [US cartridge identity](../cartridge.json) and the two
[pinned recordings and RAM digests](../splits.json). Run the
[private trace commands](../Physics.md#compare-predicted-movement-with-the-two-recordings).
The checker starts from the reset observation on frame 3 and predicts
every subsequent control update.

| Trace | Predictions | Mode changes | Updates starting on stairs |
| --- | ---: | ---: | ---: |
| Skim | 14,253 updates | 18 changes | 4,308 updates |
| Onyx | 14,253 updates | 18 changes | 4,338 updates |

For a second check, start the [native worker](../../../crates/accelerator/src/main.rs)
with `--frames-v1 --event-driven`. Send the US iNES image, then two
neutral startup frames outside the movie clock. Each request has three bytes,
tag 3, the port-one movie byte and 0 for port two. Read the 19-byte
header and 2,048 RAM bytes after each request. Send tag 0 to finish.
Repeat in a fresh process with `--frames-v1` and tag 2 to render full
pictures internally. For the two recordings append 844 neutral frames
to reach 15,100 frames. Frames 2 through 14,256 matched all 2,048 bytes
of each pinned trace. The first frame differed during startup.

These additional cold starts use only the listed one-frame presses,
except where a hold or recording is specified. All frame counts exclude
the two startup frames. To check these variants, pass the two raw byte
arrays to `Modes.checkTrace` directly. The pinned route checker expects
the original hashes.

| Input | Length | Observation |
| --- | ---: | --- |
| No input | 5,000 frames | Demo selected on frame 613, play on frame 784, title requested on frame 1,939. |
| Start on frame 796 | 1,400 frames | The running demo requests the title immediately. |
| Start on frame 9 | 12,000 frames | The third loss enters mode 4 on frame 2,597. Title setup starts on frame 2,993. |
| Start on frames 9 and 2,600 | 3,000 frames | The second press dismisses game over on frame 2,600. |
| Hold Start from frame 1 through frame 12, release for 1 frame, press again on frame 14 | 1,200 frames | Start succeeds only on frame 14. Play still starts on frame 486. |
| Select + Start on frame 9, Start on frames 10 and 12 | 1,200 frames | Select wins, the held Start fails and frame 12 starts Game B. |
| Select on frame 9, Start on frame 11 | 12,000 frames | Game B loses the first life on frame 981. |
| Select on frames 9 and 11, Start on frame 13 | 6,000 frames | Game A switches players on frame 1,069. Player 1 runs out on frame 4,125. Player 2 takes over on frame 4,521. |
| Select on frames 9, 11 and 13, Start on frame 15 | 24,000 frames | Game B switches players on frame 981. Mode 4 runs from frame 3,685 until the switch on frame 4,081. |
| Same two-player Game B start, plus Start on frames 3,700, 3,750 and 4,900 | 5,800 frames | The pause postpones the switch until frame 4,171. Once both players are out, Start dismisses mode 4 on frame 4,900. |
| Start on frames 9, 500 and 560 | 1,200 frames | The frame counter stays at 199 from frame 500 through frame 600. |
| Skim through frame 1,969, Start on frames 1,990 and 2,050 | 3,500 frames | Floor 2 loads on frame 2,985, 100 frames later than Skim. |

On 1 January 2027 the two worker paths agreed on every RAM byte across
these 14 runs, including the two extensions. The model matched 106,458
control updates. This compares two configurations of the same emulator.
The 28,506 pinned predictions overlap the extended runs.

Changing only Skim's frame 8 input to Start fails the latch check there.
Five separate single-byte edits to copies of the trace also failed at the
edited frame. They kept the payout running on frame 2,816, loaded floor 3
on frame 5,375, selected ordinary stairs on frame 13,177, dropped the lap
increment on frame 13,859 or advanced the first card on frame 14,149.

### What the Lean statements cover

`floor_handoff` assumes a legal stored index and the call that commits
the next floor. It checks the saved index, lap byte, opponent, loaded
state and mode choices. `payout_wait` rules out advancing with a pending
timer. `next_loop` checks the last card and subsequent load given the
intervening dispatches. `pass_turn` assumes two players and at least 2
lives before the loss. `title_controls` checks button priority and timeout.

The executable comparison projects mode and setup bytes, the two records,
clocks, pause and menu flags, card and stair steps. Boolean fields compare
zero with nonzero. The model reads previous actor, camera, animation,
timer, demo and health fields. It accepts the updated player Y and
ten-thousands score digit as inputs to the fall and extra-life tests.
It assumes one dispatch per sampled frame, ordinary walking and no
competing writes to the modeled timers. For example, `$D215` can reuse
`$38` during enemy action. Simultaneous death and exit, arbitrary
interruption, controller-two movement and later loops remain unchecked.
These are model laws and replay observations. A proof that the entire
US interrupt handler implements this model remains open.
