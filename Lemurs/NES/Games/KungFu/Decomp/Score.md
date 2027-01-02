# Kung Fu pays 10 points per clock tick after the health bonus

**TL;DR** Both runs earn a fourth life during the floor 3 time bonus and collect their final points after the timed finish.

| US 1P Game A, QuickNES | 3:30.836 run | 3:30.287 run |
| --- | ---: | ---: |
| Score from 31 combat awards | 32,300 points | 31,500 points |
| Health and time across five floors | 82,420 points | 81,430 points |
| Fourth life | frame 8,275 | frame 8,267 |
| [Timed finish](../Search.md) | frame 13,158 | frame 13,125 |
| Last bonus saved | frame 13,837 | frame 13,806 |
| Saved score | 114,720 points | 112,930 points |

These are RAM observations from the [two recordings](../Physics.md#compare-predicted-movement-with-the-two-recordings).
The table uses one-based frames from power-on. The displayed time measures
play from the first ready edge. Neither score is a maximum claim.

## Follow the first 200 points

Both runs hit the same enemy type with a jump kick. The game updates four
copies at different times. This example uses the faster run.

| Frame | What changes | Why |
| --- | --- | --- |
| frame 821 | Pending award at `$0520` becomes 200 points | The hit arrives after the usual score update. |
| frame 822 | Live score at `$0530` becomes 200 points | The next addition consumes the pending award and clears it. |
| frame 824 | Game A high score at `$0510` becomes 200 points | The HUD takes its score turn at `$8E69`. |
| frame 2,816 | Player 1 save at `$0500` becomes 17,940 points | Floor 1 pays out all remaining health and time. |

At `$C547`, the actor type and attack select a payout tier. Add the
chain offset at `$04D5 + slot`. Types 13 and 15 also add the low two bits
of `$1A`. Each award increments `$03B1`. If type 0 brings it to exactly
12, the game resets that counter. A jump kick on this contact replaces
the usual payment with 5,000 points. Demo mode skips the deposit.

[Score.award](../Physics/Score.lean) groups tiers by payment. To check it
against the [US image](../cartridge.json), combine the low and high
pointers at `$BCCB` and `$BCDD` for each actor type. Read the attack entry,
apply the adjustments above and use the resulting index at `$BD2B`. Its
value selects a record relative to `$BD45`. The first byte gives a digit
position in its high half and an amount in its low half. A local comparison
covered 5,064 in-range combinations of types 0–17, attacks 0–5, offsets
0–5, random values 0–3 and counter values 1 and 12. The remaining
120 combinations exceeded the index range. Lean rejects those combinations.
This test leaves reachability open.

## Check the decimal carry

At `$CBA4` the game adds seven bytes from right to left, one digit per
byte. It subtracts ten once from each low column that reaches ten and
carries one into the next column. The leftmost byte keeps the raw sum.
The HUD at `$CBCF` copies only the six low bytes.

[Score.nes_column](../Physics/Score.lean) uses the shared NES CPU's
addition and subtraction to prove the digit and carry for two decimal
digits and either input carry. `cascade_eq` proves that repeating this rule
adds the represented numbers. `visible_add` gives the low six digits.
The correspondence assumes normalized inputs and no high-byte overflow.
A pending column of 10 or more falls outside this check. These arithmetic
proofs do not execute the cartridge's instruction loop.

## Count the last payment

At `$8BD4`, zero health becomes 1 health point. Once the delay ends,
`$CC9D` decrements health every other update. Each nonnegative result
pays 100 points, or 1,000 points when `$03B2` is set. Both runs use the
lower rate. The decrement from zero to 255 pays nothing and selects time
for the next update.

At `$CCC7` the game makes up to eight attempts per call. Every successful
clock decrement adds 10 points and compares the high score immediately.
Only an attempt below zero ends the tally. On the faster run, frame 2,815
pays for the final 8 ticks. The game saves the score on frame 2,816.
On floor 2, the final 6 ticks and the save share frame 5,330.
`time_accounted` proves that the payment plus the remaining value equals
the starting value for every batch.

## Keep the fourth life across a retry

Start clears the saved scores and sets 3 lives at `$8492`. The HUD at
`$CC6B` shows the reserves, so it starts at 2 lives. The check at
`$CCE8` reads just the ten-thousands digit at `$0532`. A value of 5 or
more grants one life and sets `$052D` for player 1. This first becomes
possible at 50,000 points. With the flag still clear, a hypothetical
100,000 points would miss the test. Demo mode blocks it.

Ordinary gameplay checks after adding the score. Floor clear checks after
the time payments but before adding a pending health payment. On death,
`$886C` saves the live score and consumes one life. Zero lives enters game
over. Otherwise player 1 retries the floor with the saved score and the
same extra-life flag. `first_award`, `once` and `retry_preserves_award`
cover this one-player stock model. Both traces are deathless.

## Check the observations

Run the [private trace checker](../Physics/Check.lean) with the
[recording digests](../splits.json). `Score.checkTrace` checks each digit
of the pending, live, high and saved scores, plus lives and the award flag,
from frame 2 through frame 14,256 per run. Frame 1 precedes initialization.

New popup timers identify contact events. The model reads their type,
attack, chain and random state, plus the mode, HUD turn and bonus timers.
It assumes one visible timer start per awarded slot and normalized
pending digits. It predicts the payments, not which attacks connect or
which pixels appear. Changing one digit at a time in copies of frames 821,
822, 824 and 2,815, or changing lives on frame 8,267, produced the first
mismatch on the altered frame in every case.
