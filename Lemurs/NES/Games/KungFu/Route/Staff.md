# Kung Fu · Wait 27 frames on floor 1 to save 11 frames at the next load

**TL;DR** Jump into the knife on the first stair to start the bonus 16 frames sooner and load floor 2 on frame 2,874 instead of frame 2,885.

## Take the high knife as the stairs start

Use the [3:30.287 recording](../Tools.md). Count input rows from 1.

1. Keep the original inputs through frame 1,934. Release all buttons for
   27 frames, from frame 1,935 through frame 1,961.
2. Hold Left from frame 1,962 through frame 1,996. Add Up on frames
   1,966 and 1,967, then add B on frames 1,988 and 1,989.
3. Leave the controller neutral through frame 2,874. Continue with
   the original recording from frame 2,886, skipping 11 rows.

The knife thrower winds up on frame 1,982. On frame 1,996 the game
starts the stairs and applies lethal damage in the same update. Thomas
ends the frame at x = 84 px, y = 116 px, with a health byte of 255.
He keeps his life. The deadly hit clears the edge counter, so subtraction
wraps through 254. Scrolling takes 128 steps instead of 56.

| Input | Stairs | Automatic walk | Bonus | Floor 2 load |
| --- | ---: | ---: | ---: | ---: |
| Original | Frame 1,969 | Frame 2,072 | Frame 2,366 | Frame 2,885 |
| Wait 27 frames and kick | Frame 1,996 | Frame 2,177 | Frame 2,350 | Frame 2,874 |
| Same jump without B | Frame 1,996 | Frame 2,177 | Frame 2,398 | Frame 2,918 |
| Stay grounded | Frame 1,996 | Frame 2,177 | Frame 2,422 | Frame 2,951 |

The automatic walk starts 105 frames later. Knockback puts Thomas closer
to the screen threshold for climbing and starting high removes two rises
compared with the same jump without B. Each rise costs 24 frames.
Moving the Up inputs to frames 1,978 and 1,979 without pressing B also
loads floor 2 on frame 2,874. Waiting 26 frames instead of 27 with the
original jump and kick loads floor 2 on frame 2,918. Waiting 28 costs
a life on frame 2,213.

The headless sweep tried 65 delays, 41 jump times per delay and six
kick choices. Of 15,990 combinations, 5,622 reached death or left play
before the jump. Of the remaining 10,368 attempts, 74 loaded floor 2 on
frame 2,874. A full rendered replay of the kick route alone cleared
Game A on frame 13,114, 11 frames ahead of the original. Combining it
with the [floor 3 knife](EarlyGiant.md) finished on frame 13,092,
**3:29.738** from frame 487. The [3:29.372 run](../Search.md#turn-right-in-the-floor-3-jump)
keeps the no-kick jump on frame 1,978 and saves another 22 frames on
floor 3.

## Trace the shove on floor 1

Keep the [3:30.287 run](../README.md) through frame 1,757. Hold B alone
on frames 1,758 through 1,763. Then hold Left, adding B on frames 1,775
and 1,776. Watch the slot 5 health byte at `$04A5`. The pictures can lag
behind the game state.

| Completed input | Thomas | Staff fighter | Gap | Staff health |
| --- | ---: | ---: | ---: | ---: |
| Frame 1,777 | 306 px | 281 px | 25 px | 6 HP |
| Frame 1,778 | 306 px | 267 px | 39 px | 6 HP |

HP means health points. Positions use the world X bytes before subtracting
the walking fraction. The [handler at `$CFA0`](../Decomp/Source/kungfu.s#L9109)
sees a hit while the staff fighter is on step 3. It moves him 14 px toward
the stairs and clamps his position to at least 112 px. Thomas stays on
the same side of him.

## Follow slot 5 off screen

The object loop at [`$AD15`](../Decomp/Source/kungfu.s#L4486) reads the
type. Type 3 skips the offscreen removal test at `$AD4D`. The small-object
collision handler at [`$C336`](../Decomp/Source/kungfu.s#L7495) returns
immediately for types below 10. Neither path frees the staff fighter.
The [walking check](../Decomp/Source/kungfu.s#L3493) still sees type 3
even if the sprite has left the picture.

We forked 27 checkpoints, starting each edit 4 frames after the preceding
one from frame 1,662 through frame 1,766. For each of the 36 legal
inputs, try four rules.

1. Hold the input.
2. Hold it and shake off any grab.
3. Hold it for 60 frames. Then hold Left and shake off grabs.
4. Hold it for 6 frames. Then shake off grabs or hold Left and try jump
   kicks on a 41-frame cycle.

The [example](../crates/search/examples/staff.rs) gives the exact button
order. It stops at the first knockout or after frame 2,280. Seven schedules
beat the staff fighter, Thomas fell in 3,855 and 26 ended with both still
alive. The closest measured gap was 7 px. We counted 12 shoves across
the schedules. Of 488,837 updates with both fighters alive, 48,601 ended
with the staff fighter off screen. In 10,113 of those, his screen X bytes
would pass the generic removal test. This last count uses end-of-frame
samples and does not claim that the program executed that test.

## Change the grip inputs

Keep the opening through frame 1,752. Change all three inputs on frames
1,753 through 1,755. The [escape routine](../Decomp/Source/kungfu.s#L3374)
needs 4 changes of input while grabbed.

| Shake count on frame 1,755 | Controller sequences |
| ---: | ---: |
| 0 | 4 |
| 1 | 3,084 |
| 2 | 36,904 |
| 3 | 6,664 |

All 46,656 sequences left Thomas grabbed with zero saved walking input.
He cannot move on frame 1,756. From x = 309 px and a fraction of 224/256
he needs at least 204 more updates to attempt x = 79 px. Even with a
clear path, the earliest ordinary stairs are on frame 1,960. An earlier
floor load needs frame 1,959 or sooner under the
[ordinary timing rules](AttackWindows.lean).

The [longer search](EmulatedWindows.rs) varies every input from frame
1,735 through frame 1,756. All 36²² sequences led to the same position.
The calculation concerns this fixed opening. Earlier changes and unusual
movement remain open. The separate 3,888 schedules above sample approaches
and cannot exclude every route past a living boss.

## Repeat the checks

Use the US cartridge and the two-frame turn input from
[the search guide](../Tools.md). Input rows start at 1 after the two
neutral startup pictures. Port 2 stays neutral.

```sh
cargo test --locked -p lemurs-nes-kungfu-search --example staff
cargo run --release --locked -p lemurs-nes-kungfu-search --example staff -- "$ROM" "$MOVIE"
```

The unchanged input beats the staff fighter on frame 1,769 and reaches
the stairs on frame 1,969. The example checks the three-row histogram and seven stair controls,
then reports the sampled schedules. It stops on the first unexpected
slot loss, crossing or shove distance.
