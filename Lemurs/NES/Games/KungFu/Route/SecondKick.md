# Kung Fu · The second jump kick reaches the floor 5 limit on this route

**TL;DR** After Thomas hits Mr. X on frame 12,907 of the 3:30.287 recording, the ordinary two-kick model puts the earliest visible finish at frame 13,125, exactly where the recording finishes.

The [retreat bound](Retreat.md) grants instant defeat after one more hit.
Here we keep the second jump kick, the final blocking check and two landing
stops. The [Lean proof](SecondKick.lean) assumes the timing and movement
conditions below. It does not require every possible route to use them.

## The 33-frame gain happens before Mr. X

We aligned the original recording and the faster route at the first
picture without READY on floor 5. The [17 fields](Retreat.md#the-first-12-input-rows-lead-to-the-same-coordinates)
matched at every one of 1,464 paired rows through the stair trigger.

| Event | Original 3:30.287 run | Earlier floors |
| --- | ---: | ---: |
| READY disappears | Frame 11,660 | Frame 11,627 |
| First kick | Frame 12,907 | Frame 12,874 |
| Mr. X falls | Frame 12,961 | Frame 12,928 |
| Stair entry | Frame 13,123 | Frame 13,090 |
| Visible finish | Frame 13,125 | Frame 13,092 |

The comparison checks positions, fractions, action and timer fields.
It does not compare every byte or establish that the two machines can
share the rest of the run. The proof below uses the original clock.
Read the visible finish from the [replay grader](../Replay.lean).

## The last retreat has to end before the second kick

1. On frame 12,915, Mr. X stands at x = 254 px with 64/256 px in his
   walking accumulator. His four-tick wait expires on frame 12,957.
   If the attack starts later, call the last slow update at or before
   that attack `T`. The ordinary clock gives `T = 12,957 + 11 × delay`.
2. Every block takes at least 14 updates and starts a new four-tick
   wait. The last block therefore finishes at least 34 frames before
   `T`. Every completed jump takes 22 updates. Both actions set the
   [retreat timer](../Decomp/Source/kungfu.s#L9799) to 1 after the
   current timer update. They must finish before `T`.
3. Count only the rows after frame 12,915 and before `T` for backward
   motion. On the expired [retreat tick](../Decomp/Source/kungfu.s#L9993)
   Mr. X leaves retreat. An ordinary approach can move him toward Thomas.
   Assume no further backward motion before the hit.
4. On the first available attack row, frame 12,957, the random byte at
   `$19` is 206. The [phase rule](Phase.md) selects a duck. The kick
   cannot overlap on that row. Mr. X notices the kick on an odd row,
   no earlier than frame 12,959. The next damaging overlap is at least
   2 frames later. This is `firstWindow` in Lean.

## One jump leaves at most 17 backward walking updates

Consider the first window with one jump and no blocks. There are 41
updates before the timer expires. The jump consumes 22. It starts on
an even row after Thomas alerts Mr. X. A 22-update interval starting
on an even row must leave at least one of these pairs completely free.

- Frames 12,924 and 12,925
- Frames 12,946 and 12,947

The model assumes a free pair first ends the retreat, then runs the
approach check. Neither update moves Mr. X backward. In the recording
he jumps on frame 12,930 and lands on frame 12,951. The first pair
costs him both updates.

That leaves **41 − 22 − 2 = 17 updates**. Even with full backward speed
he adds at most 17 × 85/256 px to his starting 64/256 px. This gives
5 whole pixels. Including the jump’s 9 px displacement, Mr. X stays at
x = 240 px or farther right. Lean also considers other counts of blocks,
jumps and later timer ticks.

## Thomas is 33 movement units short of an earlier finish

An ordinary leftward step needs a gap of at least 19 px. The walk check
uses the old boss position once more on frame 12,962. Under the
[blocking rule](../Physics/Geometry.lean), the most favorable last step
starts at x = 259 px with a fraction of 255/256 px and advances 288
units of 1/256 px. This leaves at least 45,537 units to the stair trigger.

An entry on frame 13,122 would allow 160 more updates after frame 12,962.
Two [landing stops](Freeze.lean) leave 158 moving updates. At most
158 × 288 = 45,504 units fit. The observed run uses the following update
and finishes 2 pictures later. A different first hit, a different way to
kill Mr. X, a missing blocker or a canceled landing needs a fresh argument.

## Repeat the check

Use the [US cartridge](../cartridge.json), the original two-frame turn
recording and the 14,256-row controller stream with SHA-256
`97dce51ecbafd4dc807ff930daf20d704e9387c184af5834993299a56f59918f`.
The Lean proof needs no recording.

```sh
lean -DwarningAsError=true Lemurs/NES/Games/KungFu/Route/SecondKick.lean
cargo run --locked --release -p lemurs-nes-kungfu-search --bin mrx_runup -- "$ROM" "$MOVIE" compare "$EARLIER"
```
