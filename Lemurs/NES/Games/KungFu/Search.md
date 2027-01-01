# Kung Fu · Skim gains 165 frames on the first four floors

**TL;DR** On the visible Game A clock, Skim takes 12,638 frames (3:30.287), 165 frames fewer than our replay of TASVideos 6908M.

The [category and sources](Baseline.md) distinguish human runs from tool-assisted
play. The prototype timed NTSC replays from the first picture without READY to
the first picture without enemies at the final stairs after Mr. X. It checked
the rescue separately. Frame numbers count completed QuickNES frames from
power-on, starting at 1. Every run in the table starts the clock on frame 487.

## Floor 1 saves 77 of the 165 frames

Each saving compares complete runs with the row above. Some runs combine edits.

| Route | Elapsed | Change | What carried through the exit |
| --- | ---: | ---: | --- |
| [6908M · eien86 and Phil](https://tasvideos.org/6908M) | 12,803 frames | Reference only | [Trade health for a shorter bonus](https://tasvideos.org/10077S). Five rows hold Left and Right together. |
| Swift | 12,748 frames | Saved 55 frames | Use Next through floor 4, then replay the original last floor. |
| Ember | 12,726 frames | Saved 22 frames | Take a third hit on floor 2. Thomas survives with 0 health. |
| Sable | 12,704 frames | Saved 22 frames | Take three knives on floor 1. |
| Jade | 12,693 frames | Saved 11 frames | Release the D-pad for 3 frames to catch an earlier stair update. |
| Onyx | 12,671 frames | Saved 22 frames | Finish the staff fight 40 frames earlier and leave with 1 health point. |
| Lapis | 12,660 frames | Saved 11 frames | Take the knife behind Thomas after beating the Giant. |
| Hinge, Kestrel and Relay | 12,649 frames | Saved 11 frames | Jump left earlier against the Giant. Three different inputs tie. |
| Skim | 12,638 frames | Saved 11 frames | Hold Right for 2 frames after the staff fight, then keep Relay from floor 2. |
| [Tap and LateTurn](Tools.md) | 12,638 frames | Tied | Tap Right for 1 frame or move the turn 43 frames later. |

Compared with 6908M, Skim saves 77 frames on floor 1, 22 frames on floor 2,
55 frames on floor 3 and 11 frames on floor 4. Floor 5 ties at 1,465 frames.
Each of the first four splits includes the bonus and ends when READY disappears
on the next floor.

## Check the next floor before keeping a faster split

1. **Time the next floor.** Ember reaches the floor 2 stairs 2 frames later
   than Swift. Counting 12 fewer health points brings floor 3 forward by
   22 frames. Reusing the old inputs without moving them earlier costs lives.
2. **Keep fractional position.** Next and its earlier kick both reach the
   stairs on frame 7,611 with 12 health points. The actor's fractional byte
   is 192 in Next and 64 in the other run. The first step comes 1 frame
   later in the other run, missing an update. Floor 4 loads on frame 8,565
   instead of frame 8,554. See the [bonus model](Model.lean).
3. **Check the last step.** In Skim, hold Right on frames 1,799 and 1,800.
   The last approach reaches 80⅛ pixels and crosses the stair trigger on
   frame 1,969. Holding Left instead leaves Thomas at 79¾ pixels beside
   the knife thrower for 33 frames. See the [movement model](Physics.md).
4. **Keep playing after the knockout.** Lapis, Guard and Clear all beat
   Mr. X on frame 12,983. Clear avoids all damage on floor 5 but stands
   3⅜ pixels farther from the exit at the knockout. It finishes 3 frames
   behind the other two.

### Floor 3 · Taking the knife at the stairs costs 55 frames

A runner's video suggested taking damage from behind. We approximated its
inputs. Lapis takes two grab ticks, two Giant hits and one knife. It reaches
the stairs 17 frames behind Onyx with 1 health point instead of 12. The
bonus starts 11 frames later and spends 22 fewer frames counting health.

After frame 7,384 of Lapis, hold Left. Try one release lasting from 1 frame
to 24 frames starting on any frame from 7,385 through 7,551. Include the
unchanged input.

| Release on frame 7,510 | Stairs | Health byte | Outcome |
| --- | ---: | ---: | --- |
| No release | frame 7,551 | 1 | Floor 4 loads on frame 8,466. |
| 16 frames | frame 7,567 | 1 | Floor 4 loads on frame 8,488. |
| 17 frames | frame 7,568 | 255 | The hit coincides with entry. Floor 4 loads on frame 8,521. |
| 18 frames | Missed | — | Thomas loses a life on frame 7,772. |

All 3,436 ordinary entries matched the stair model, including 58 ties.
All 72 simultaneous hits cost 55 frames. The other 501 trials lost a life.
That accounts for all 4,009 cases. The byte 255 falls outside the ordinary
health model. One complete replay of that branch took 12,715 frames.

Kestrel found the earlier cycle by changing the fight. Jump left on frame
7,340, kick on frame 7,351 and take the knife on frame 7,367. Kestrel enters
the stairs on frame 7,540. In the Late control, a different turn and a later
jump leave Thomas ¼ pixel farther from the stairs when the kick lands.
He arrives 1 frame later and waits 10 more frames. Late ties Lapis.

## Search tools and limits

Paths below refer to `lemurs-proto` at `48b72d7b` and the local experiments
through December 29, 2026. The clock tables come from
`phase2/longplay/games/kung-clock/` in `probe.json`, `floor3.json`,
`floor5.json` and `kestrel.json`. Our search uses one player and a neutral second controller. It excludes
resets, pauses, opposed directions and lost lives. We retained 6908M only
as a timing reference.

<details>
<summary>From the first synchronized replay to the knife search</summary>

| Archive path | Method and result |
| --- | --- |
| `crates/kungfu` and `phase2/crates/kungfu` | On a desynced TetaNES run, 40 greedy edits delayed the first life loss by 33 frames. Unshifted QuickNES reproduced 6908M. Neither 250 single-row deletions nor 136 truncations brought the ending forward. |
| `phase2/fu-finale`, `fu-speed` | Shift two to five button presses together. All 38 survivors of 1,024 paired edits tied at rescue. All 32,256 longer combinations forcing an earlier final Up failed the filter. |
| `phase2/kung-chain` | Vary Start, grips, direction releases and jump kicks, then join floors. Lunge changed the Giant, the original Relay changed the Wizard, Stride changed floor 5, Rise changed floor 1 and Next retimed the Giant. The later Relay in the table uses Kestrel. |
| `phase2/kung-new` | Vary two pulses against Mr. X. Of 10,404 schedules, 151 survived and tied the original Relay at rescue. Eight sampled early health wraps all led to a lost life. |
| `phase2/campaign/games/kungfu` | Five rounds swapped floors, repaired grabs and stairs, and compared scores, movie ends and rescues. Swift takes the final stairs 6 frames before Next but shows the rescue 11 frames later. |
| `phase2/longplay/games/kung-dragon` | Enumerate 23,424 jump and strike schedules from a second-floor checkpoint, including duplicates. Of these, 21,876 loaded floor 3 before Swift. Replay the shifted continuation to check Ember. |
| `kung-inverse`, `kung-knife` | Work back from a target bonus cycle. Keep several approaches, refine boss inputs and test the next load. The Giant search tried 10,000 edits, screened 1,070 knockouts and continued 13 candidates. Repeating the Onyx approach search diverged on frame 801. The retained input still replayed. |

</details>

<details>
<summary>Brute-force tests on 6908M and the local routes</summary>

Each row covers one input family. A tied checkpoint can still lead to a
different finish.

| Input | Archive tool | Search | Result |
| --- | --- | --- | --- |
| 6908M | `floor-search`, `fu-route`, `fu-refine` | Swap buttons on floor 1, shift attacks on floor 2 and replace two rows on floor 4. | No earlier transition in 861, 274 and 416 edits respectively. |
| 6908M | `fu-idle-cut`, `fu-idle-repair` | Shorten the wait before floor 5, then retime attacks. | Neither 192 cuts nor 416 repairs yielded a final knockout by frame 14,256. |
| Swift | `next/advance82` | 2,800 single-row and 1,917 paired edits against the Wizard | No earlier floor 5 load. |
| Swift | `next/timing` · touchdown | Try all 36 legal button combinations on each of 3 landing frames. Jump for the stairs 1 frame earlier. | All 46,656 triples missed exit mode by frame 13,250. |
| Swift | `speed227` | Retime the second jump, kick and final Up. | Of 28,320 schedules, 180 tied the stair entry on frame 13,233. None beat it. |
| Later Relay | `chain68/wizard69` | Vary the jump, low strikes and recovery. | Of 12,735 schedules, 390 reached the stairs. The best prediction tied the floor 5 load on frame 11,512. A cold replay confirmed that split. |
| Later Relay | `chain68/mrx69` | Remove the crouch kick and vary the next jump and attack. | Among 20,610 schedules, none entered the stairs before frame 13,134. |
| Skim and later Relay | `chain68/step69` | Change the first reversal and one later action. | No earlier predicted load in 12,480 legal schedules per route. Exclude 960 Up + Down trials per route. |

</details>

<details>
<summary>Earlier searches against Next · 18 experiments and their limits</summary>

These tools in `phase2/longplay/games/` tested for rescue text before
frame 13,964. None found an earlier match. Some branches stopped at a
checkpoint. The image tests could miss matches before frame 13,001.
Counts come from each tool's `result.json` or `deep-result.json`.
Schedules can overlap across rows. A match still needs a fresh replay.

| Tool | What varied | Distinct schedules | Image matches |
| --- | --- | ---: | ---: |
| `kungfu` | Extra airborne attacks | 3,153 | 1,922 |
| `kungfu/route` | Shift approaches and realign later inputs | 2,760 | 2 |
| `kungfu/chain` | Coordinate attacks against the Giant | 43,524 | 6 |
| `kungfu/chain` · deep | Retiming after a knockout and on floor 2 | 11,662 | 125 |
| `kungfu-floors` | Early jumps, turns and boss attacks | 6,869 | 18 |
| `kungfu-recover` | Repair encounters after advancing inputs | 15,436 | 0 |
| `kungfu-enemies` | Keep several repairs every 160 rows | 14,397 | 380 |
| `kungfu-contact` | Vary jump and strike cadence | 42,828 | 579 |
| `kungfu-rhythm` | Combine edits on floors 2 and 3 | 16,473 | 924 |
| `kungfu-stairs` | Steer near the last failure | 20,778 | 844 |
| `kungfu-global` | Accumulate damage and repair floor 5 | 39,837 | 2,006 |
| `kungfu-arrival` | Change the opening or final approach | 20,235 | 834 |
| `kungfu-cross` | Take damage and move the next floor's inputs | 40,666 | 956 |
| `kung-escape` | Escape at low health with alternating directions | 96,277 | 0 |
| `kungfu-patterns` | Retain different damage states | 85,994 | 1,770 |
| `kungfu-survive` | Invite grabs and vary escape inputs | 180,936 | 2,008 |
| `kungfu-wave` | Carry early contact through later repairs | 217,268 | 1,346 |
| `kungfu-mix` | Branch across the full route every 160 rows | 246,473 | 2,222 |

The stairs study disagreed on 23 repeated inputs because an earlier floor
could set the tally flag. Only the image results survive that check. The
rhythm study required the final floor and boss defeat before reading the tally.

</details>

### After Skim · 404 inputs tied at the stairs

In the private `chain68` experiments, `rush` kept 1,151 staff knockouts.
`surpass` tried different jumps and turns around the final knife. Six
approaches loaded floor 2 on frame 2,885. Skim carries one through the rescue.

The `rolling` search combined segments across 124 completed batches. The
next batch was incomplete. In 975
floor 3 checks, stair entries ranged from frame 7,524 to frame 7,529.
Every one loaded floor 4 on frame 8,444. All 1,949 combinations that reached
the final stairs entered on frame 13,123. Their 404 distinct input streams
stop 2 frames later. The search did not check the exit pictures or rescue
for each stream, so these are checkpoint ties.

Breaking 3:30.000 takes at most 12,620 frames on this clock. Skim needs
18 fewer frames. One earlier 11-frame cycle alone would leave 7 frames
to find.
