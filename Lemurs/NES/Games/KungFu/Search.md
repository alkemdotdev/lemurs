# Kung Fu · The first four floors account for all 165 frames saved

**TL;DR** Our three fastest Game A runs finish in 12,638 frames (3:30.287), 165 frames ahead of our replay of TASVideos 6908M.

We timed [tool-assisted NTSC replays](Baseline.md) from the first picture
without READY to the first picture without enemies at the final stairs
after Mr. X. We checked the rescue separately. Count completed QuickNES
frames from power-on, starting at 1. Every run below starts on frame 487.

## Floor 1 saves 77 of the 165 frames

Compared with [6908M by eien86 and Phil](https://tasvideos.org/6908M), the
fastest runs save 77 frames on floor 1, 22 frames on floor 2, 55 frames on
floor 3 and 11 frames on floor 4. Floor 5 ties at 1,465 frames. Each of
the first four splits includes the bonus and ends when READY disappears
on the next floor.

Each row compares a complete run with the row above. Some runs combine edits.

| What changed | Elapsed | Change |
| --- | ---: | ---: |
| In 6908M, [trade health for a shorter bonus](https://tasvideos.org/10077S). Five rows hold Left and Right together. | 12,803 frames | Reference only |
| Retime grabs and boss attacks through floor 4. Replay the original last floor. | 12,748 frames | Saved 55 frames |
| Take a third hit on floor 2. Thomas survives with 0 health. | 12,726 frames | Saved 22 frames |
| Take three knives on floor 1. | 12,704 frames | Saved 22 frames |
| Release the D-pad for 3 frames to catch an earlier stair update. | 12,693 frames | Saved 11 frames |
| Finish the staff fight 40 frames earlier and leave with 1 health point. | 12,671 frames | Saved 22 frames |
| Take a knife from behind after beating the Giant. | 12,660 frames | Saved 11 frames |
| Jump left earlier against the Giant. Three different inputs tie. | 12,649 frames | Saved 11 frames |
| Hold Right for 2 frames after the staff fight. Shift the remaining floors 11 frames earlier. | 12,638 frames | Saved 11 frames |
| [Turn for 1 frame or start the turn 43 frames later](Tools.md). | 12,638 frames | Tied |

## Check the next floor before keeping a faster split

1. **Count the health bonus.** Taking the third hit on floor 2 delays
   stair entry by 2 frames. Counting 12 fewer health points brings floor 3
   forward by 22 frames. Keeping the old input timing costs lives.
2. **Keep fractional position.** Two runs reach the floor 3 stairs on
   frame 7,611 with 12 health points. With an actor fraction of 192, the
   next floor loads on frame 8,554. Kicking earlier leaves a fraction of
   64. The first step comes 1 frame later, missing an update. Floor 4
   loads on frame 8,565. See the [bonus model](Model.lean).
3. **Check the last step.** After the staff fight, hold Right on frames 1,799 and 1,800.
   The last approach reaches 80⅛ pixels and crosses the stair trigger on
   frame 1,969. Holding Left instead leaves Thomas at 79¾ pixels beside
   the knife thrower for 33 frames. See the [movement model](Physics.md).
4. **Keep playing after the knockout.** Three runs beat Mr. X on frame
   12,983. In the run that avoids all damage on floor 5, Thomas stands
   3⅜ pixels farther from the exit at the knockout and finishes 3 frames
   behind the other two.

### Floor 3 · Taking the knife at the stairs costs 55 frames

[Joecurr’s video](https://www.youtube.com/watch?v=yenPEP7UOTw) suggested
taking damage from behind. We approximated the inputs, then took two grab
ticks, two Giant hits and one knife. Compared with the 12,671-frame run,
Thomas reaches the stairs 17 frames later with 1 health point instead of 12.
The bonus starts 11 frames later and spends 22 fewer frames counting health.

After the knife hits on frame 7,384, hold Left. Try one release lasting from 1 frame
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

### Jump left before kicking the Giant to save 11 frames

In the 12,649-frame run, jump left on frame 7,340, kick on frame 7,351 and
take the knife on frame 7,367. Thomas enters the stairs on frame 7,540.
A different turn and a later jump leave Thomas ¼ pixel farther from the
stairs when the kick lands. He arrives 1 frame later and waits 10 more
frames. That run ties the earlier 12,660-frame finish.

## Repeat the searches and check the finish

[Run the turn and knife searches](Tools.md) or [compare the floor splits](splits.json).
Our search uses one player and a neutral second controller. It excludes
resets, pauses, opposed directions and lost lives. We use 6908M only as a
timing reference.

<details>
<summary>From the first synchronized replay to the knife search</summary>

The archive paths refer to `lemurs-proto` at `48b72d7b` and local experiments
through December 29, 2026. The timing receipts are in
`phase2/longplay/games/kung-clock/`.

| Archive path | Method and result |
| --- | --- |
| `crates/kungfu` and `phase2/crates/kungfu` | On a desynced TetaNES run, 40 greedy edits delayed the first life loss by 33 frames. Unshifted QuickNES reproduced 6908M. Neither 250 single-row deletions nor 136 truncations brought the ending forward. |
| `phase2/fu-finale`, `fu-speed` | Shift two to five button presses together. All 38 survivors of 1,024 paired edits tied at rescue. All 32,256 longer combinations forcing an earlier final Up failed the filter. |
| `phase2/kung-chain` | Vary Start, grips, direction releases and jump kicks, then join floors. Change the Giant and Wizard fights, replace two jumps with a walk on floor 5, escape grabs on floor 1 and retime the Giant fight. |
| `phase2/kung-new` | Vary two presses against Mr. X. Of 10,404 schedules, 151 survived and tied at rescue on frame 13,997. Eight apparent early health counter resets all led to a lost life. |
| `phase2/campaign/games/kungfu` | Five rounds swapped floors, repaired grabs and stairs, and compared scores, movie ends and rescues. Restoring the original last floor brought stair entry forward by 6 frames but delayed the rescue by 11 frames. |
| `phase2/longplay/games/kung-dragon` | Try 23,424 jump and strike schedules from a second-floor checkpoint, including duplicates. Of these, 21,876 loaded floor 3 before frame 5,986. A full replay confirmed the 22-frame saving. |
| `kung-inverse`, `kung-knife` | Work back from a target bonus cycle. The Giant search tried 10,000 edits, screened 1,070 knockouts and continued 13 candidates. Repeating the staff approach search for the 12,671-frame run diverged on frame 801. The retained input still replayed. |

</details>

<details>
<summary>Brute-force tests on 6908M and the local routes</summary>

Each row covers one input family. A tied checkpoint can still lead to a
different finish.

| Input | Archive tool | Search | Result |
| --- | --- | --- | --- |
| 6908M | `floor-search`, `fu-route`, `fu-refine` | Swap buttons on floor 1, shift attacks on floor 2 and replace two rows on floor 4. | No earlier transition in 861, 274 and 416 edits respectively. |
| 6908M | `fu-idle-cut`, `fu-idle-repair` | Shorten the wait before floor 5, then retime attacks. | Neither 192 cuts nor 416 repairs yielded a final knockout by frame 14,256. |
| 12,748 frames | `advance82` | 2,800 single-row and 1,917 paired edits against the Wizard | No earlier floor 5 load. |
| 12,748 frames | `touchdown` | Try all 36 legal button combinations on each of 3 landing frames. Jump for the stairs 1 frame earlier. | All 46,656 triples missed exit mode by frame 13,250. |
| 12,748 frames | `speed227` | Retime the second jump, kick and final Up. | Of 28,320 schedules, 180 tied the stair entry on frame 13,233. None beat it. |
| 12,649 frames | `chain68/wizard69` | Vary the jump, low strikes and recovery. | Of 12,735 schedules, 390 reached the stairs. The best prediction tied the floor 5 load on frame 11,512. A cold replay confirmed that split. |
| 12,649 frames | `chain68/mrx69` | Remove the crouch kick and vary the next jump and attack. | Among 20,610 schedules, none entered the stairs before frame 13,134. |
| 12,638 frames and 12,649 frames | `chain68/step69` | Change the first reversal and one later action. | No earlier predicted load in 12,480 legal schedules per route. We excluded 960 Up + Down trials per route. |

</details>

<details>
<summary>None of 18 searches brought the rescue message forward</summary>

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

### 404 inputs tied at the final stairs

In the private `chain68` experiments, `rush` kept 1,151 staff knockouts.
`surpass` tried different jumps and turns around the final knife. Six
approaches loaded floor 2 on frame 2,885. The two-frame turn kept that
lead through the rescue.

The `rolling` search combined segments across 124 completed batches. The
next batch was incomplete. In 975 floor 3 checks, stair entries ranged
from frame 7,524 to frame 7,529.
Every one loaded floor 4 on frame 8,444. All 1,949 combinations that reached
the final stairs entered on frame 13,123. Their 404 distinct input streams
stop 2 frames later. The search did not check the exit pictures or rescue
for each stream, so these are checkpoint ties.

Breaking 3:30.000 takes at most 12,620 frames on this clock. The fastest
runs need 18 fewer frames. Saving one 11-frame cycle would leave 7 frames
to find.
