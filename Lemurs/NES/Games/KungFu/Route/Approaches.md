# Kung Fu · A faster staff knockout and an earlier step toward Mr. X both miss the exit

**TL;DR** Beating the staff fighter 2 frames earlier left Thomas too far from the stairs, and holding Left one frame earlier on floor 5 made the first kick miss Mr. X.

Both tests use [US Game A](../Baseline.md), one player and an idle second
controller. The comparison is the [3:30.287 recording](../Tools.md).
Only the floor 5 test changes a single input.

## Floor 1 · A jump to the right loses 15¼ px

The alternate input breaks a grab on frame 1,757. Thomas faces left,
but travels to the right as he jumps. His kick connects earlier,
taking him farther from the left exit.

| Observation | Original | Earlier hit |
| --- | ---: | ---: |
| First kick connects | Frame 1,741 | Frame 1,733 |
| Landing | Frame 1,751 | Frame 1,745 |
| Second kick knocks out the staff fighter | Frame 1,769 | Frame 1,767 |
| Thomas’s position at the knockout | 293½ px | 308¾ px |
| Remaining health | 13 points | 13 points |
| Stairs | Frame 1,969 | Missed |

Give the second route an empty hallway and ignore the landing. Thomas
still needs to move from 308¾ px past 80 px. [The speed limit](../Route.lean)
gives a minimum of 205 frames to attempt x = 79 px. The earliest possible
entry under that rule is frame 1,972, already 3 frames behind the original.
In the actual test we held Left until frame 2,100, released everything
and lost a life on frame 2,257.

This was a targeted search over 136 saved approaches. We varied the jump
on frames 1,701 through 1,721 and the kick through frame 1,743. We kept
446 different landing inputs. Of those, 203 landed before frame 1,751.
From 10 early landings with 14 health points, we tried 5,280 ways to
reverse direction, escape the grab and jump. We found 78 knockouts by
frame 1,773 across 8 distinct input prefixes. None could reach the
stairs before frame 1,972 under the movement bound. Early filtering used
selected RAM values, so the result applies only to those branches.

QuickNES and Lemurs confirmed the two knockout frames and positions
from power-on. The alternate 1,767-row input prefix is private.
Its SHA-256 is `84306deab0ca98619705cd7b6ec75bbf33639bb2736ce3974e9cfd7a1f452197`.

## Floor 5 · Release Left on frame 12,804

Keep the two-frame turn recording through frame 12,803. Hold Left on
frame 12,804 instead of releasing it. Keep the rest of the recording.
On frame 12,904 Thomas reaches x = 287 px with Mr. X at x = 263 px.
In the original he reaches that same separation one frame later.

| Observation | Release Left | Hold Left |
| --- | --- | --- |
| Mr. X at the matched positions | Standing, phase 3 | Ducking, phase 4 |
| Mr. X on frame 12,907 | 23 health points | 48 health points |
| Mr. X on frame 12,961 | Defeated | 48 health points |
| Frame 13,125 | Exit clears | Mr. X has 25 health points |
| Frame 13,617 | Rescue sequence | Thomas loses a life |

The kick reaches down to y = 152 px. When Mr. X ducks, the top of
[his target area](../Physics/Boss.lean) is at y = 161 px. The attack
passes over him. To reproduce the two branches, run the [grid](../Tools.md)
with and without the extra Left press. The first branch stops at the
stairs. Use the movie replay for the visible finish.

```sh
target/release/search "$ROM" "$MOVIE" grid 13617 12804:64
```

## Test 588 ways to time the kick after each release

1. Keep the original inputs through frame 12,803. Release all buttons
   for 0 to 5 frames, then hold Left through frame 12,920.
2. Start a 2-frame Up + Left jump on any frame from 12,857 through
   12,898. Start a 3-frame Left + B kick on any frame from 12,899
   through 12,912. The kick overrides a jump if they overlap.
3. Record the first drop below 48 in the boss health byte between
   frames 12,899 and 12,920, including both ends.

| Neutral frames before walking | Hit on frame 12,907 | Hit on frame 12,909 | Hit on frame 12,911 | Miss |
| --- | ---: | ---: | ---: | ---: |
| 0 frames | 0 | 0 | 0 | 588 |
| 1 frame | 90 | 29 | 30 | 439 |
| 2 frames | 0 | 0 | 0 | 588 |
| 3 frames | 0 | 0 | 0 | 588 |
| 4 frames | 0 | 0 | 90 | 498 |
| 5 frames | 0 | 0 | 88 | 500 |

QuickNES and the [fast Lemurs engine](https://github.com/alkemdotdev/lemurs/pull/96)
agreed on the 327 hits in 3,528 schedules, including repeated inputs.
The original holds Up and B longer, so we checked it separately. The duck
explains the single-change control. Of the 588 schedules that held Left
immediately, 420 showed phase 4 on frame 12,904 and 168 showed phase 0.
The first-hit test leaves later attacks and other approaches open.

## A new approach changes the release that works

[Six jumps facing right](Runup.md) bring Thomas to the same position
on frame 12,803 with a different walking animation. Move the release to
frame 12,800 to tie the 3:30.287 run. Leaving it on frame 12,804 on this
route makes Mr. X duck. The input register reads a neutral pad, but the
animation change skips the movement handler.

[The attack timing check](Phase.md) covers the 325 jump hits and 2
grounded hits in the table. After the first hit, [the retreat proof](Retreat.md)
puts the earliest visible exit at frame 13,117 under the ordinary movement
and timer assumptions. The opening through that hit needs to change to
break 3:30.000 under those rules.
