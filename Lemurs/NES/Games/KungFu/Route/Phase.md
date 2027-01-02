# Kung Fu · Reaching Mr. X 3 frames earlier leaves the same opening for a jump kick

**TL;DR** In the floor 5 model, gaining 7 steps before the fight is the first change that can shorten Mr. X’s wait by 11 frames.

In the [3:30.287 run](../README.md), Thomas jumps toward Mr. X with
Left held. The jump kick first reaches him on frame 12,905. Mr. X notices
it, then takes 25 health points of damage on frame 12,907.

The [timing check](../crates/search/src/bin/mrx_phase.rs) varies when
Thomas reaches the fight. These are **hypothetical** advances, measured in
extra forward steps at full speed. A row allows the kick to overlap
whenever the timing works. Reaching that position with legal inputs and
timing the jump still need separate checks.

| Extra steps by frame 12,855 | Mr. X chooses | Earliest jump hit in the model | Retreat timer reaches zero |
| --- | --- | --- | --- |
| 0 steps · recorded approach | Phase 3 on frame 12,905 | Frame 12,907 | Frame 12,957 |
| 1 step | Ducks on frame 12,904 | No hit | — |
| 2 steps | Ducks on frame 12,903 | No hit | — |
| 3 steps | Phase 3 on frame 12,902 | Frame 12,907 | Frame 12,957 |
| 4–6 steps | Ducks between frames 12,899 and 12,901 | No hit | — |
| 7 steps | Phase 3 on frame 12,898 | Frame 12,901 | Frame 12,946 |
| 8 steps | Ducks on frame 12,897 | No hit | — |
| 9 steps | Phase 3 on frame 12,896 | Frame 12,899 | Frame 12,946 |

“No hit” means the opening pose or guard prevents the modeled kick. It leaves other moves open. An earlier timer expiry alone does not
guarantee an earlier knockout or stair entry.

## Three checks decide the first hit

1. **Approach.** On frame 12,855 Thomas has x = 344 px and a walking
   fraction of 224/256. Mr. X waits at x = 256 px. Thomas needs 49 steps
   of 9/8 px to reach a gap of 32 px. The [range check at
   `$D505`](../Decomp/Source/kungfu.s#L9929) sees that gap on the next
   update. Advancing the approach by one full step advances this check
   by 1 frame if both actors otherwise follow the same movement rules.
2. **Pose.** The [floor setup at `$84CF`](../Decomp/Source/kungfu.s#L1089)
   resets the random state on frame 11,515. The [shift at
   `$833B`](../Decomp/Source/kungfu.s#L864) advances it once per update.
   In Game A on the first loop, [`$D5CE`](../Decomp/Source/kungfu.s#L10061)
   chooses phase 2 for a roll below 84, phase 3 for 84 through 167 or 255,
   and phase 4 otherwise. In phase 4 the target starts at y = 161 px.
   The jump kick ends at y = 152 px.
3. **Guard.** [`$C26A`](../Decomp/Source/kungfu.s#L7378) spends Thomas’s
   first overlap alerting Mr. X. On this clock, Thomas attacks on odd
   rows. Both the next update and the following Thomas turn must pass
   the [guard check at `$D38A`](../Decomp/Source/kungfu.s#L9687).
   For a jump kick against phase 2 or 3, both rolls at `$1C` must exceed
   78. An alert on frame 12,903 fails on frame 12,904 with a roll of 11.
   An alert on frame 12,905 passes with rolls of 194 and 97.

The table tries every alert from attack selection through 8 frames later.
It assumes continuous play, an active jump kick through the second overlap
and the same opening attack phase. It makes no claim about a later
attack, a different clock or another way to damage Mr. X.

## Missing a tick costs 11 frames

On the next update after a hit, [`$D307`](../Decomp/Source/kungfu.s#L9608)
loads a 7-update reaction. When it expires, [`$D426`](../Decomp/Source/kungfu.s#L9786)
loads 4 slow ticks **after** the [timer loop](../Decomp/Source/kungfu.s#L848).
On the recorded route the new timer misses frame 12,913. The four ticks
fall on frames 12,924, 12,935, 12,946 and 12,957. A hit on frame 12,901
would reload on frame 12,909 and catch the earlier tick. This assumes
no timer reset, pause or [separation that clears the wait](../Decomp/Source/kungfu.s#L9646).

## Repeat the legal input sweep

Run the first command without a game image. The second needs the pinned
US cartridge and [two-frame turn recording](../Tools.md).

```sh
cargo run --release --locked -p lemurs-nes-kungfu-search --bin mrx_phase
cargo run --release --locked -p lemurs-nes-kungfu-search --bin mrx_phase -- "$ROM" "$MOVIE"
```

The checker confirms the original approach and all four timer decrements.
It then reuses the state after frame 12,803. Hold no buttons for 0 through
5 frames, then hold Left. Add Up for 2 frames starting on any frame from
12,857 through 12,898. Hold Left + B for 3 frames starting on any frame
from 12,899 through 12,912, overriding Up on any overlap.

As a control, [keep holding Left on frame 12,804](Approaches.md#floor-5--release-left-on-frame-12804).
The attack shifts to frame 12,904 and the jump kick misses the ducking
target. That run loses a life. The larger advances in the table are
model inputs. We did not establish how to reach them.

Across 3,528 schedules, 2,899 entered an attack phase by frame 12,920.
There were 325 first hits from jump kicks and 2 from grounded kicks.
Of the jump hits, 149 left Mr. X at 23 health points and 176 left him at
24 after [regeneration](../Decomp/Source/kungfu.s#L8146). All 325 fit the
modeled guard and timer rules. With a 1-frame release we found 147 jump
hits, with a 4-frame release 90 and with a 5-frame release 88. The other
three delays produced none. The earliest jump hit remained frame 12,907.
