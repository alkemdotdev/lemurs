# Kung Fu skips the input handler when the pose or step changes

**TL;DR** If two intervening calls return and preserve the inhibit byte, the US game calls the input handler exactly when both animation bytes match their saved values and that byte started at zero.

The game still polls the controller on skipped frames. Releasing an attack
button can therefore clear its latch before the next call. In the
[3:30.287 run](../Physics.md#compare-predicted-movement-with-the-two-recordings),
frame 7,294 sets the A latch. Frame 7,295 releases A and clears the latch
even though the game skips the handler.

## Follow the US CPU through the decision

The [proof](Dispatch.lean.inc) uses the [shared CPU](../../../../Hardware/MOS6502/Step.lean)
and the [local cartridge check](README.md#check-the-actual-cartridge-instructions).
Each range includes both endpoints. Assume ordinary RAM, a running CPU
at the named instruction boundary and no intervening interrupt.

| US range | What Lean checks |
| --- | --- |
| `$87B5–$87C4` | `save_exact` keeps the previous pose and step in X and Y. It copies the current pair from `$69` and `$68` to `$036F` and `$036E`. |
| `$87C5–$87D1` | `compare_exact` sets `$038F` to 1 on either mismatch. A match leaves the byte unchanged. |
| `$87D2–$87D7` | `walkCall` and `secondCall` verify the calls to `$A696` and `$ACDF` separately. The proof stops at each entry. |
| `$87D8–$87DF` | `dispatch_exact` connects the comparison to [Jump.dispatch](../Physics/Jump.lean). Resuming at `$87D8` with the same inhibit byte, the CPU calls `$A482` or skips to `$87E0`. |

## Check whether the attack is new

At `$9019–$9022`, `poll_exact` checks the normal latch update for either
controller. With Y selecting port 0 or 1 and X twice Y, the new latch
is the old latch AND the two high bits of the button sample.
The test starts after the game has read the controller.

For an attack that reaches `$A587–$A58F`, X selects the port.
`attack_exact` checks that the accumulator holds the bits in `$02` that
were clear in the latch. An empty result branches to `$A542`. Otherwise
the CPU continues at `$A590`. If the polled latch survives and `$02`
equals the sample masked with `$C0` (its low six bits must be zero),
`fresh_exact` proves [Jump.fresh](../Physics/Jump.lean)
for each bit. These tests leave attack eligibility and the later animation open.

## Check the prediction against the recording

In the two matching private instruction logs for the faster run, the
previous frame’s RAM predicted all 5,860 calls and 1,481 skips across
7,341 gameplay frames. Ignoring the pose predicted 35 extra calls,
starting on frame 1,327. Ignoring the step predicted 1,294 extra calls,
starting on frame 489. The inhibit byte began at zero in every example,
so the nonzero case rests on the proof.

The latch cleared on 25 skipped frames. Use the recorded input for
that check. On frame 7,294 the recording holds A + Right and the handler
sees both buttons in `$6A`, but the frame ends with only Right in `$15`.
An end-of-frame read cannot establish what the poll saw earlier.
