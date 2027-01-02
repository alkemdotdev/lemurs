# Kung Fu · The last two punches against the Wizard can land 8 frames apart

**TL;DR** Thomas survives an extra fireball with an 8-frame finishing combination, but the repaired route takes 3:30.470, 11 frames longer than the 3:30.287 run.

| Frame 9,860 | Frame 9,871 | Frame 9,893 |
| --- | --- | --- |
| ![Thomas fights the Wizard at the right end of the hall.](../frames/still-9860.webp) | ![Thomas is in front of the Wizard before the third punch.](../frames/still-9871.webp) | ![The Wizard has fallen.](../frames/still-9893.webp) |

These are the original [fourth-floor pictures](../README.md).
The second picture marks the punch input to delay after taking the fireball.

## Change three inputs

Use the 3:30.287 recording with the two-frame turn after the staff fight.
All frames count completed controller rows from 1. Use NTSC Game A, one
player, neutral port 2 and the original input through frame 9,783.

| Frame | Original | Take the fireball |
| --- | --- | --- |
| Frame 9,784 | Right | Up + Right |
| Frame 9,789 | Up | Right |
| Frame 9,812 | Right + B | Right |

The fireball takes 18 health points on frame 9,817. On frame 9,832 both
routes place Thomas at x = 1,498⅜ px. Both have the same pose and a
Wizard with 48 health points. Thomas has 37 health points in the original
and 19 after the hit. Other state can still differ.

Keep the original fight and both runs defeat the Wizard on frame 9,888.
The next hit leaves Thomas with 1 health point in the original. In the
alternate run his health byte wraps to 255 on frame 9,889 and he loses
a life on frame 10,098.

To survive, move three presses one frame later. Move Down + A from
frame 9,871 to frame 9,872, Down from frame 9,873 to frame 9,874 and
Down + A from frame 9,875 to frame 9,876. Leave the vacated frames
neutral. Keep the final Down + A on frame 9,887. Hold Right from
frame 9,889 until the stairs, then release it.

| Observation | Original | Take the fireball and retime the punch |
| --- | ---: | ---: |
| First punch | Frame 9,844 | Frame 9,844 |
| Second punch | Frame 9,860 | Frame 9,860 |
| Third punch | Frame 9,878 | Frame 9,880 |
| Final punch | Frame 9,888 | Frame 9,888 |
| Gap from third hit to knockout | 10 frames | 8 frames |
| Enter the stairs | Frame 10,085 | Frame 10,094 |
| Health at entry | 1 point | 1 point |
| Load floor 5 | Frame 11,501 | Frame 11,512 |

The third hit moves 2 frames later, and both fourth hits land on the
same frame. The repaired route is an example where the last gap falls
below 10 frames.
The [Lean calculation](../Physics/Contact.lean) explains the exception.
Only the first two gaps must let the 16-update counter expire. A lethal
punch skips that test. Both fights take 44 frames from first hit to last.
A bound of 42 frames still follows *if* the last gap takes at least
10 frames, as [the earlier calculation](../Physics.md) assumed.

## Replay the complete clear

Use the [grid command](../Tools.md#combine-button-changes-on-several-frames)
and the original two-frame turn recording. All nine edited rows have two
choices, so trial 511 selects all nine changes. Keep walking right through
frame 10,094 and release the controller until floor 5 loads. Start the
original floor 5 inputs 11 frames later. The script pads the private BK2
input to the 14,256-row comparison length and checks the resulting digest.

```sh
cargo build --locked --release -p lemurs-nes-kungfu-search --bin search
umask 077
mkdir -p .local
out=$(mktemp -d .local/wizard.XXXXXX)
target/release/search "$ROM" "$MOVIE" grid 9876   9784:144 9789:128 9812:128 9871:0 9872:33 9873:0 9874:32 9875:0 9876:33   --save 511 "$out/hits.pads"
python3 - "$out" <<'PY'
from hashlib import sha256
from pathlib import Path
import sys
d = Path(sys.argv[1])
rows = (d / "hits.pads").read_bytes()
play = rows[:10086] + bytes([128]) * 8 + bytes(11512 - 10094)
full = (play + rows[11501:]).ljust(14256, bytes(1))[:14256]
assert sha256(full).hexdigest() == "1a9d94535e4fab92167991fae071c7efe44d25561be5fd2e58fc80ed05659559"
with (d / "eight.pads").open("xb") as f:
    f.write(full)
PY
cargo lemurs replay nes/kungfu --rom "$ROM" --movie "$out/eight.pads" --engine native
```

Two fresh QuickNES processes agreed on every row, with RAM SHA-256
`a7d73a3f0fa302e91e698bcbf0dfea64dad5750b10e55ad6988405791fd7efe9`.
A cold event-driven Lemurs replay matched all 2,048 bytes on rows 2
through 14,256. Row 1 differed at startup. Lemurs requested full video on
the measured edges and state output in between. The [movie grader](../Replay.lean)
also checked the whole run from power-on in full-video native mode and
in event-driven mode with the needed scanlines. All agreed on these events.

| Event | Frame |
| --- | ---: |
| First READY disappears | Frame 487 |
| Floor 5 READY disappears | Frame 11,671 |
| Mr. X falls | Frame 12,972 |
| Enter final stairs | Frame 13,134 |
| Enemies disappear | Frame 13,136 |
| Rescue message appears | Frame 13,876 |

The final exit rectangle contains 720 foreground pixels on frame
13,135 and none on frames 13,136 through 13,138. The rescue text
matches the reference for 43 consecutive pictures through frame 13,918.
The route loses no lives. Its 12,649 frames (3:30.470) tie a slower
recorded time and cost 11 frames against the original 3:30.287.

## Repeat the timing search

After each approach, apply these one-frame commands in order. All ranges
include both endpoints. Hold Right through frame d − 2. Leave unspecified
frames neutral until the final walk. These frames use the same origin as
the table above.

1. Choose d from frame 9,834 through frame 9,844. Press Down + A on
   frames d and d + 2. Keep the state after frame d + 6 only if the
   Wizard has 35 or 36 health points.
2. Choose b from d + 14 through d + 23. Press A on frame b. After
   frame b + 4 require 22 or 23 Wizard health points and a zero
   disappearance phase (`$7D`).
3. Choose j from b + 8 through b + 13 and c from b + 15 through b + 19.
   Require c > j + 2 and c − 4 ≠ j. Press Up on frame j, Down + A on
   frames c − 4 and c, and Down on frame c − 2. After frame c + 4
   require 9 or 10 Wizard health points and zero disappearance phase.
4. Choose e from c + 8 through c + 15. Press Down + A on frame e.
   Hold Right from e + 2. Require a Wizard health byte of at least 240
   on frame e + 4. Continue through frame 10,125, stopping when Thomas’s
   health byte exceeds 48 or when mode 3 marks stairs. For checks of the
   next floor, send neutral inputs after stair entry and wait for `$5F = 4`.

The original timing uses d = 9,839, b = 9,858, j = 9,869, c = 9,875 and
e = 9,887. The repair changes c to 9,876. Both controls were present.

| Stage | Original approach | Hit on frame 9,817 |
| --- | ---: | ---: |
| First timings retained | 7 of 11 | 7 of 11 |
| Second timings retained | 13 of 70 | 13 of 70 |
| Jump and third timings retained | 55 of 338 | 55 of 338 |
| Knockouts at the last check | 163 of 440 | 163 of 440 |
| Reached stairs before health wrapped | 163 of 163 | 79 of 163 |
| Best stair entry with 1 health point | 8 ties at frame 10,085 | 4 ties at frame 10,094 |

There are 26 allowed pairs of j and c offsets. Before filtering, each
approach defines 22,880 schedules. The early checks reject whole groups,
so the search reached the fourth input for 440 schedules per approach.
It made no assumptions about the two approaches sharing their state.

The search stepped QuickNES 89,518 times including the shared prefix and
five continuations to the floor load. It restored snapshots at each
branch without deduplicating RAM. The ordinary bonus model predicted
each survivor’s next load. We measured three original-approach loads
on frames 11,512, 11,501 and 11,501, and two alternate loads on frame
11,512. All five matched the predictions. No candidates reached the
earlier stair window, which closes on frame 10,075 for 1 health point
with the original opening and ordinary clocks.

The timing filters leave other attacks, counterattacks, late knockouts
and simultaneous stair hits open. These are floor splits. The full
replay above checks the repaired route separately.

## No 40-frame combination survived the timing checks

A separate instrumented replay logged the first set `$0495` flag inside
each of the four attack windows. It counted the same 163 knockouts for
each approach. Of these, 27 per approach had an 8-frame final gap. Each
followed a 20-frame second gap. The first gap took 16 frames for 12 of
them, 18 frames for another 12 and 20 frames for 3. The shortest
first-to-last span in the tested family was 44 frames. Two distinct
patterns reached it, 16 + 18 + 10 frames and 16 + 20 + 8 frames.

To test the missing 16 + 16 combination, retain only first and second
hits separated by 16 frames. Expand j to b + 7 through b + 13 or omit
Up. Expand c to b + 12 through b + 20. Require c > j + 2 when jumping.
At c − 4 and c − 2, try the original pair, only Down on c − 2, or
neither press. Do not send Up and Down on the same frame. Always press
Down + A on c. Keep the same third-hit checks. Each approach produced
1,080 third-action tests, including overlap with the earlier search.
Only 84 per approach passed, and none had a 16-frame second gap. The
instrumented runs used 120,869 emulated steps including the repeated
main timing search. This result leaves other approaches and button
sequences open.

The US image is [pinned here](../cartridge.json). We used the QuickNES
libretro build with SHA-256
`a882b263178645b0741beeea76384cc4756123f9d580f45d51a6746e968cf945`.
The two-frame turn recording has the input identity in the [search guide](../Tools.md).
