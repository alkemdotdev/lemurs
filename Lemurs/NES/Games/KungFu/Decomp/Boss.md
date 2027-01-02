# Kung Fu · A spent punch adds 9 points to the Giant’s kick

**TL;DR** In the 3:30.287 run, turning left during a punch costs Thomas 9 extra health points and brings the floor 4 load forward by 22 frames.

On frame 7,301, release Left for just 1 frame and keep the rest of the
[Skim recording](../splits.json). Both runs beat the Giant on frame 7,340
and enter the stairs on frame 7,529. The [bonus](../Model.lean) counts
down Thomas’s remaining health. More health makes the next floor load later.

| Checkpoint | Original Left | No buttons on frame 7,301 |
| --- | ---: | ---: |
| Damage waiting on frame 7,302 | 9 points | 0 points |
| Thomas after the kick on frame 7,309 | 25 HP | 34 HP |
| Thomas after the same kick on frame 7,315 | 13 HP | 22 HP |
| Thomas at the stairs | 1 HP | 10 HP |
| Floor 4 loads | frame 8,444 | frame 8,466 |

HP means health points. All frames count from movie frame 1 and report
post-frame RAM. A picture can lag behind the hit. See the
[side-by-side pictures](../Book/bosses.astro) and the
[executable model](../Physics/Boss.lean).

## How Thomas pays for his own punch

The [US game](../cartridge.json) checks melee in one direction at a time.
At `$881D`, an even `$49` gives Thomas a turn. An odd value gives the
staff fighter, Giant or Mr. X a turn. Projectiles have their own checks.
The counter advances at `$8336` outside freezes. Movie frame parity alone
cannot tell you whose turn it is.

1. **Frame 7,298.** Thomas punches right. His punch knocks out the fighter
   in slot 3 and sets `$04B6`, the flag for an attack that already hit.
2. **Frames 7,301–7,302.** Left turns Thomas toward the Giant. The punch
   spans x = 110 px to 118 px. The Giant spans x = 110 px to 116 px.
   The damage lookup at `$C322` writes 9 to `$037A`. Only then does
   `$C295` test `$04B6`. It skips the subtraction and the cleanup at
   `$C541`. The Giant keeps all 24 HP.
3. **Frame 7,304.** The punch leaves its active step. The routine at
   `$C218` clears `$04B6` and leaves `$037A` alone.
4. **Frame 7,309.** The Giant’s low attack adds 12 points to `$037A` at
   `$C931`. Thomas loses 21 HP from his 46 HP. The subtraction clears
   `$037A` on return. Mr. X instead replaces the waiting value at `$CDAE`.

The Lean theorems `spent_punch`, `giant_counter` and `turn_punch` check
the order of these operations in the model. They assume no other writes
to the waiting value. Another fighter can change it before the Giant hits.

We also isolated the addition in a temporary emulator input. Keep all
buttons and replace the absolute `ADC` at `$C931` with an absolute `BIT`
on the same address. This preserves the read and instruction length and
leaves the accumulator at 12. Against a fresh unmodified run, the first
RAM difference came on frame 7,309. Only Thomas’s health at `$04A6`
changed, from 25 HP to 34 HP. This diagnostic uses a modified program
and has no standing as a route.

## How one kick hits twice

In the first loop of Game A, the Giant’s reaction to a jump hit starts
on the following update. His stage counter `$7A` counts down when
`$30` expires. The stage 2 delay depends on the low two bits of `$1A`
at the transition. The four choices in order are 19, 20, 22 and 21
updates. See `nextPhase` and `giant_windup`, from `$D0E6`, `$CFFD`
and `$CE6E`.

| Stage after the hit on frame 7,282 | First frame | Duration |
| --- | ---: | ---: |
| 3 · React | frame 7,283 | 7 frames |
| 2 · Wind up | frame 7,290 | 19 frames |
| 1 · Attack | frame 7,309 | 9 frames |
| 0 · Recover | frame 7,318 | 8 frames |

During stage 1, action 3, the Giant strikes from 8 px to 28 px right of
his X at y = 160 px through 168 px. The first hit sets `$04B5`. As long
as the attack keeps touching Thomas, this flag prevents a second hit.

Press Up on frame 7,313. The input handler at `$A513` writes jump step 10.
Before animation changes it to 9, `$C0D7` reads past both ten-entry height
tables. It gets a top of 178 px and a bottom of 4 px. The comparison at
`$C0F3` takes the bounds in that order. The kick ends above the new top,
so it misses and clears `$04B5`. On frame 7,315 the game tests jump step 9
with bounds of 143 px and 178 px. The kick hits again for 12 HP.

The `rearm` theorem checks both paths. In a separate replay, removing
only Up on frame 7,313 kept the flag set through frame 7,318. Thomas
still had 25 HP on frame 7,315. The Giant still had 24 HP on frame 7,340.

## Which moves reach the boss?

The attack builder at `$C65B` reflects the horizontal offsets for Left.
The target at `$C169` extends from the boss’s X to 6 px to its right.
These widths depend on slot 5. Height depends on the boss and stance.
Contact includes both endpoints. A grounded attack needs animation step 1.
The damage columns show points per accepted hit from `$C322`.

| Move | Reach ahead | Screen Y | Staff | Boomerang | Giant | Wizard | Mr. X |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| Punch | 10–18 px | 150–160 px | 13 HP | 13 HP | 9 HP | Deflect | 13 HP |
| Kick | 14–22 px | 150–160 px | 9 HP | 13 HP | 7 HP | Deflect | 9 HP |
| Low punch | 10–18 px | 160–163 px | 13 HP | 13 HP | 9 HP | 13 HP | 13 HP |
| Low kick | 14–22 px | 176–184 px | 9 HP | 13 HP | 7 HP | Deflect | 9 HP |
| Jump punch | 10–18 px | 120–128 px | 0 HP | 0 HP | 0 HP | Deflect | 0 HP |
| Jump kick | 12–23 px | 135–152 px | 25 HP | 25 HP | 25 HP | Deflect | 25 HP |

Theorems `jump_kick_left` and `jump_kick_right` turn box overlap into a
distance rule at the recorded height. The Giant is 29 px left on frame
7,282 and 12 px left on frame 7,340. These are the two limits. Toward
the right, the boomerang thrower can be 6 px to 23 px away. A damage
entry alone does not establish that a move can reach its target.

The Giant starts with 48 HP. The first kick costs 25 HP, but the health
routine at `$C7AB` restores 1 HP on that same frame. It reloads `$3E`
with 13 slow ticks. The second kick takes him from 24 HP to −1 HP.
The `knockout` theorem checks that only a negative result is lethal.
Exactly 0 HP can regenerate.

## Why Mr. X needs two checks

The first overlapping check sets `$038C` at `$C26A` and returns. Later
checks can hit if that flag remains set and the action at `$7B` is below 5.
In Game A’s first loop, action 3 against a jump kick, the guard decision
at `$D38A` compares `$1C` with 78. Values through 78 trigger the guard.

| First contact | Next two values of `$1C` | Damage |
| --- | --- | --- |
| frame 12,905 | 194, 97 | 25 HP on frame 12,907 |
| frame 12,959 | 216, 108 | 25 HP on frame 12,961 |

The low kick on frame 12,929 meets action 1 instead. With a stored
distance below 32, `$D33A` takes the direct response on frame 12,930.
Action 5 blocks the next contact on frame 12,931. At stage 2 on frame
12,932 Mr. X hits Thomas for 12 HP.

## Check the scope

Run the [two pinned trace checks](../Physics.md#compare-predicted-movement-with-the-two-recordings).
In each of ten fights, `Boss.checkTrace` checks 80 updates ending at the
listed knockout. It checks boss health and the regeneration timer on all
800 updates. It also checks 25 accepted hits, 18 repeated contacts, 19
incoming melee updates, 97 Giant stage and timer pairs and 10 Mr. X
response decisions. Corrupting the waiting value on frame 7,302,
Thomas’s health on frame 7,309 or the guard roll on frame 12,907 made the
checker reject the changed frame.

The checker samples both sides of a frame. It uses the screen positions
and random bytes from the current row and the previous action as a proxy
for the target’s posture. It reconstructs the transient input pose from
the two rows and the launch input. It does not derive those values from
a controller stream alone. Assume ordinary visible actors, no arithmetic
wrap except the signed health result and no competing writes during the
modeled subsequence. Boss movement, projectiles, other fighters, score,
sound and the full decision tree remain outside this model. The theorems
check the mathematical transitions. Instruction-level equivalence remains
open.

For the button and instruction controls, we used fresh processes with
`lemurs-nes-accelerator --frames-v1 --event-driven`, two neutral startup pictures,
an idle second port and the Skim input through each test. In the unchanged
run all 2,048 RAM bytes matched the archived QuickNES rows from frame 2
through frame 7,341. The power-on row differed.
