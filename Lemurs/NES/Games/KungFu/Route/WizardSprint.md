# Kung Fu · Skip the Wizard by running right through his last spell

**TL;DR** A midair turn on floor 3 cuts 22 frames from the 3:59.206 run and brings the same Wizard skip to 3:58.840.

## Start the same pass 22 frames earlier

The search below used the 3:59.206 opening. For the faster run, use the
[floor 3 turn](https://github.com/alkemdotdev/lemurs/pull/119) through
frame 8,389. Resume the old recording at frame 8,412 and append 22 neutral
frames. That moves every floor 4 and floor 5 event in the right column
22 frames earlier. The last jump now falls on frame 11,769.

Check the [jump](../Book/Inputs/swift-wizard.csv) and
[earlier run without a jump](../Book/Inputs/swift-early.csv) against the
[timing proof](../Physics/SkipTime.md). Both reach the visible exit on
frame 14,841 with the Wizard at 48 HP.

## Compare the two ways past the Wizard

| First clear on NTSC Game A | Earlier left turn | New right turn |
| --- | ---: | ---: |
| READY disappears on floor 1 | Frame 487 | Frame 487 |
| Floor 4 loads | Frame 8,444 | Frame 8,411 |
| The Wizard creates a double | Frame 11,454 | Frame 11,412 |
| The double disappears | Frame 11,833 | Frame 11,790 |
| Thomas enters the stairs | Frame 12,337 | Frame 11,890 |
| Floor 5 loads | Frame 13,745 | Frame 13,239 |
| Mr. X falls | Frame 15,205 | Frame 14,699 |
| Enemies disappear at the final stairs | Frame 15,369 | Frame 14,863 |
| Rescue message | Frame 16,109 | Frame 15,603 |
| Elapsed | 14,882 frames | 14,376 frames |

The [earlier pass](../Book/pass.astro) walked left to put the front
figure beyond the right edge of the screen. This time we put the rear
figure beyond the **left** edge. Thomas takes the stairs with 1 health
point, four lives and an undefeated Wizard with 48 health points.
Both routes skip a knockout. Keep them separate from the standard
five-knockout comparison.

## Catch the first countdown window

Use the [two knife jumps](../articles/air-stairs.astro) for the first
three floors. The Wizard starts at x = 1,568 px. His screen position
reaches 303 px on frame 9,699. Until then the game has kept his slot
inactive. On frame 9,700 it activates him and sets his delay to 156 ticks.
The previous value was already zero, but the Wizard could not act then.

The first tick comes 2 frames later. The others take 11 frames each.
The counter reaches zero on frame **9,700 + 2 + 155 × 11 = 11,407**.
Creating a double starts a second wait of 32 ticks, on the same grid.
Any allocation from frame 11,407 through frame 11,417 can end that wait
on frame 11,759. The next window costs another 11 frames.

A spell lasts 32 updates and the double appears over 41 more. On this
opening, the low bit of the random byte at `$19` permits the initial
swap on just four of those first eleven possible schedules.

| Start the spell | Create the double | Swap |
| --- | --- | --- |
| Frame 11,376 | Frame 11,408 | Frame 11,449 |
| Frame 11,377 | Frame 11,409 | Frame 11,450 |
| **Frame 11,380** | **Frame 11,412** | **Frame 11,453** |
| Frame 11,384 | Frame 11,416 | Frame 11,457 |

The bit only selects a side. The spell, spacing and free actor slot
still have to line up. Walking left for 105 frames from frame 11,140
puts Thomas at x = 1,373 px as the Wizard reaches x = 1,437 px.
That 64 px gap starts the spell on frame 11,380. Walk right for 6 frames
and left for 26 frames. Hold Right from frame 11,413 through frame 11,615,
then leave the pad neutral through frame 11,728.

## Let the left figure leave the screen

On frame 11,728 the Wizard begins another spell at x = 1,470 px.
Thomas stands at x = 1,534 px. Press Right on frame 11,729.
The game keeps the earlier range decision until the spell ends.
The 32-tick wait expires on frame 11,759. The spell delays the first
dismissal check until frame 11,760.

On frame 11,787 the camera starts at x = 1,471 px. The rear figure is at
screen x = −1 px, which reads as 255. The front figure is at screen
x = 183 px. The [comparison at `$D9E7`](../Decomp/Source/kungfu.s#L10654)
uses these saved bytes on frame 11,788. It puts the real Wizard behind
Thomas. The camera stops at x = 1,472 px. The final comparison sees
254 against 182 and keeps the Wizard behind. The double disappears on
frame 11,790.

## Trade a hit now for a jump later

Release Down on frames 9,851 through 9,880. On frame 9,870 Thomas takes
18 damage and has 1 health point left. The recovery fits inside the first
wait. Now hold Right through the last spell. Add Up for one frame on
frame 11,791. The missile passes beneath Thomas. Without Up it deals
lethal damage on frame 11,793.

| First missile on frame 9,870 | Up on frame 11,791 | Floor 4 stairs | Outcome |
| --- | --- | --- | --- |
| Stand and take it | Press | Frame 11,890 | Floor 5 loads on frame 13,239. |
| Stand and take it | Release | Missed | Thomas loses a life on frame 12,001. |
| Crouch to avoid it | Press | Frame 11,890 | With 19 health points, floor 5 loads on frame 13,272. |
| Crouch to avoid it | Release | Frame 11,900 | The late hit leaves 1 health point. Floor 5 loads on frame 13,250. |

The [Lean bound](../Physics/SkipTime.lean) grants the normal timer,
camera, movement, bonus and a single cast between the range measurement
and dismissal. It fixes floor 4 READY at frame 8,570 and the final floor
at 1,465 frames. Under those assumptions this route reaches the earliest
floor 5 load. A different opening, interrupted cast or shorter final
floor could change the result.

## Rebuild the input and search the last turn

Use the pinned [US cartridge](../cartridge.json) and the 14,256-row P1
download from the [two-knife article](https://lemurs.alkem.dev/nes/games/kungfu/articles/air-stairs/#double-inputs).
Set `ROM` and `TWO` to their local paths. From the Lemurs root, run
these commands in Bash with a C++17 compiler and the
[headless build requirements](../Headless/README.md).

```sh
g=Lemurs/NES/Games/KungFu
mkdir -p .local
out=$(mktemp -d .local/wizard.XXXXXX)
python3 -B "$g/Headless/build.py" "$out" --check
libs=()
if [ "$(uname -s)" != Darwin ]; then libs=(-lcrypto); fi
c++ -std=c++17 -O3 -I"$g/Headless" "$g/Route/WizardSprint.cpp" \
  "$out/libkungfu.a" "${libs[@]}" -o "$out/sprint"
"$out/sprint" "$ROM" "$TWO" "$out/wizard.pads"
```

The [tool](WizardSprint.cpp) checks the original input digest, keeps
frames 1 through 9,755, replaces the encounter and resumes the two-knife
input at its frame 11,469 after the new load. The [complete schedule](../Book/Inputs/fast-wizard.csv)
has 16,027 rows. The rebuilt P1 SHA-256 is
`57a818c5cc6c26d2c88f80cc86469865da21692c48b6e6b4e5b536f57d949026`.
Omit the final argument to skip the file write. Only a fresh rendered
replay can confirm the visible exit and rescue.

The tool replays from reset, checks the live Wizard and critical events,
then forks two checkpoints. Start Right on any frame from 11,725 through
11,733. Add Up for one frame from 11,787 through 11,795 or never press it.
Run all 90 schedules with each early-hit choice. Stop at the first life
loss or floor change. The following counts include the unchanged sprint.

| Early hit | Load on frame 13,239 | Frame 13,250 | Frame 13,261 | Frame 13,272 | Frame 13,283 | Life lost |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Take it | 22 | 1 | 0 | 0 | 0 | 67 |
| Avoid it | 0 | 17 | 10 | 22 | 1 | 40 |

All 180 trials resolved. We repeated the same input grid from reset
with the event-driven NES engine. Every branch agreed on the stair
entry, stop frame, remaining lives and floor index. These are floor-load
counts. Only the selected sprint was checked through the visible finish
in this comparison.

The original exploratory search also varied the retreat before the first
spell, the change of direction during that spell and the stop before
the second. The tool fixes those earlier choices and exhausts the final
turn only.
