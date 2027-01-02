# Mike Tyson's Punch-Out!! · Time all 14 fights from work RAM

**TL;DR** Replay a recording from power-on and the judge reports every bell, knockdown and clock reading from Glass Joe to Mike Tyson.

Two goals pull in different directions, so each has its own category.
The clock stops while the referee counts. A slower punch can cost clock
time and still finish the game sooner.

| Recording | Last knockdown | Real time | Sum of the 14 fight times |
| --- | ---: | ---: | ---: |
| [danielx, M100292](https://toolassisted.run/runs/M100292/) | row 62,785 | **17:24.696** | 13:36.58 |
| [cycle-perfect](https://github.com/jfulfo/cycle-perfect/tree/13d74759b5727d87d5353c1ca34cc9ef5b368758/punch-out), from McHazard's run | row 63,169 | 17:31.085 | 13:22.36 |
| [McHazard, 4226M](https://tasvideos.org/4226M) | row 63,585 | 17:38.007 | **12:55.73** |

Row n is line n of the BizHawk recording. Real time runs from power-on to
Mike Tyson's last knockdown. The [source survey](Baseline.md) has the rules,
the other recordings and the gaps.

![The 14 fight times of both leaders. danielx takes 21.02s longer on Piston Honda II's clock and ties seven fights.](fight-clocks.svg)

## Find where a run gains time

Both leaders ring the first eight bells on the same rows. The gap opens in
three fights. Each number is how far danielx leads McHazard at that bell.

| Bell | McHazard | danielx | Lead | What changed in the fight before |
| --- | ---: | ---: | ---: | --- |
| Piston Honda II | row 30,583 | row 30,583 | Tied | |
| Soda Popinski | row 34,237 | row 33,917 | 320 frames | One knockdown at 1:00.99 replaces three by 0:39.97. |
| Don Flamenco II | row 42,683 | row 42,363 | 320 frames | |
| Mr. Sandman | row 47,084 | row 46,492 | 592 frames | He rises on 3 and 2. Against McHazard he rises on 8 both times. |
| Super Macho Man | row 54,775 | row 53,975 | 800 frames | Little Mac stays on his feet. |
| Mike Tyson | row 59,978 | row 59,178 | 800 frames | |

[splits.csv](splits.csv) lists every bell, fall, rise and win in the three
recordings. Times are in hundredths of a second.

## Study one fight

Use your own [262,160-byte cartridge](cartridge.json) and a NesHawk BK2. The command
plays from power-on and stops when that fight is won. Then it prints the
fight's events and its buttons from the bell to the last knockdown.

```sh
lake exe nes-punchout "$ROM" --movie "$MOVIE" --fight 14 --engine event-driven --headless
```

| Mike Tyson in 4226M | Row | After the bell | Clock frame | Clock in memory |
| --- | ---: | ---: | ---: | ---: |
| Bell | 59,978 | 0 frames | 0 | 0:00.00 |
| First knockdown, rises on 2 | 61,083 | 1,105 frames | 1,045 | 0:51.96 |
| Second knockdown, rises on 2 | 62,317 | 2,339 frames | 1,682 | 1:23.64 |
| Third knockdown | 63,585 | 3,607 frames | 2,383 | 1:58.49 |

A clock frame is a picture on which the clock moved. All three recordings
knock Tyson down on these same clock frames. Add `--splits NAME` in place of
`--fight 14` to print the rows of `splits.csv`.

## The clock runs at four speeds

The program adds a fixed amount to the clock on each clock frame. The amount
depends on the opponent. We checked it on every picture of all 14 fights.

| Opponents | Added per clock frame |
| --- | ---: |
| Mr. Sandman | 954 / 256 hundredths |
| Bald Bull, Super Macho Man | 1,091 / 256 hundredths |
| Glass Joe to Great Tiger, Piston Honda II, Bald Bull II, Mike Tyson | 1,273 / 256 hundredths |
| Soda Popinski, Don Flamenco II | 1,528 / 256 hundredths |

- **Some moves finish the second.** They set the hundredths to 100, so the
  next clock frame starts a new second. We saw it against Glass Joe, Super
  Macho Man and Piston Honda II, when he lives to 1:00.
- **The result screen rounds.** It can only draw .00, .25, .48, .61, .82, .97
  or .99, one for each 16 hundredths in memory. Tyson's 1:58.49 becomes
  1:58.61. One clock frame sooner reads 1:58.44 and becomes 1:58.48.

[Clock.lean](Clock.lean) holds this model. It predicts all 271 readings in
`splits.csv`. With one shared speed it would miss 45 of the 107 knockdowns.

```console
$ cargo lemurs check nes/punchout
nes/punchout: 12 cases passed
```

## Luck decides how long a boxer stays down

The byte at `$18` is the game's random number. The program makes a new one
from the frame counter, the buttons and a running sum that the buttons feed.
Pressing a button early can change a later decision.

The [disassembly](https://github.com/nmikstas/mike-tysons-punch-out-disassembly/tree/60b2fa0e61d57b10b5fadc04be96241d25755d25/source_files)
shows who reads `$18`. [Mechanics.md](Mechanics.md) tests the first three rows on the
cartridge. We only read the last two.

| Routine | What it picks |
| --- | --- |
| `$B342` | The opponent's refill after a knockdown, one of six entries, unless Little Mac's health fixes it |
| `$B37A` | The count he rises on, when the refill leaves it open |
| `$AEAB`, `$B1E1`, `$B210` | Branches in the opponent's fight script |
| `$A809` | The health Little Mac gets for pressing Select between rounds |
| `$BBE4` | Messages between rounds |

Where the recordings reach the same knockdown, the count differs only against
Don Flamenco II. His first fall shows the cost.

| First knockdown of Don Flamenco II | Rises on | Time down | Health |
| --- | ---: | ---: | ---: |
| McHazard | 8 | 789 frames | 64 |
| danielx and cycle-perfect | 3 | 594 frames | 72 |

The shorter count saves 195 frames of real time and none on the game's clock.
Each row is one of eight equally likely results of the random byte. Whenever
he rises with 64 points here, he takes a count of 8. [How the game decides a
fight](Mechanics.md) explains why, and gives the odds for Mike Tyson.

## Grade a recording

```sh
mkdir -p .local/punchout
cargo lemurs grade nes/punchout --category real-time --rom "$ROM" --input "$MOVIE" \
  --engine event-driven --headless > .local/punchout/grade.json
```

Choose `real-time` or `game-clock`. The judge reads work RAM after every
picture and stops with the movie row when something breaks the rules.

- It expects the 14 opponents in order, so a password start fails.
- Every clock change must match the model for that fight's speed.
- Each win needs the opponent on the floor at 0 health when the fight ends.
- It accepts round 1 wins only. No known recording needs round 2.
- `game-clock` rejects a clock that stands still for more than 120 pictures
  with both boxers up. McHazard's clock-stop run reaches 742 pictures.

[TimingTests.lean](TimingTests.lean) covers a recording that ends after
Tyson falls but before the win, a run of 13 wins and a skipped clock frame.
`cargo lemurs submit` records real-time grades after a full Lean replay. We
have not run one yet, so the run table is empty. It has no unit for a summed
game clock. Both sets of results live here and in the survey.
