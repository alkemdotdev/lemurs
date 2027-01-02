# Kung Fu · Two jump kicks cannot save an 11-frame cycle against the stationary boomerang thrower

**TL;DR** Even with free passage through the hazards on floor 2, two uninterrupted jump kicks against a stationary thrower put Thomas at the stairs no earlier than frame 4,462, one frame too late for a faster ordinary load.

| Frame 4,258 · Before the first jump | Frame 4,289 · First hit registered | Frame 4,312 · Knockout registered |
| --- | --- | --- |
| ![Thomas faces the thrower](../frames/still-4258.webp) | ![Thomas attacks from the air](../frames/still-4289.webp) | ![The boomerang thrower falls](../frames/still-4312.webp) |

The pictures come from the [3:30.287 recording](../README.md). Hits use
the earlier health change in memory. Count input rows from 1 on NTSC
Game A. READY disappears on frame 3,044. Thomas has through
[frame 4,461](Second.md) to beat the recorded floor 3 load.

## The two contacts leave room for only 16 pixels of forward travel

In the recording, the thrower holds x = 1,531 px. The first kick reaches
him from x = 1,508 px on frame 4,285. He keeps blocking the walk during
the next jump. The second kick hits on frame 4,309 at x = 1,523 px.
The gap shrinks from 23 px to 8 px.

The [Lean proof](Boomerang.lean) permits any stationary boss position
and grants Thomas an extra pixel. A right-facing jump kick reaches
[at most 23 px](../Physics/Boss.lean). The next rightward step requires
a gap of at least 9 px, even in the air. With a fractional carry he can
move 2 px, leaving a gap of 7 px. If Thomas already starts closer than
that, he cannot advance. Thus the most he can gain between hits is
16 whole pixels, plus at most 255/256 px from a change in fraction.

## The thrower stays in the way for at least 22 updates

The first jump kick can connect as late as offset 7. The game
[checks contact before ending the attack](../Decomp/Boss.md). An
[uninterrupted strike](../Physics/Arc.lean) lands at offset 17. That
leaves 10 updates after the first hit. A normal landing skips the next
input dispatch, so the second launch takes at least 2 more updates.
The [first accepted kick](../Physics/Jump.lean) takes another 10 updates.
Allow it to connect immediately. The observed interval was 24 updates.

One movement unit is 1/256 px. At full speed Thomas advances 288 units
per frame. Here is the budget for the relaxed sequence.

| Part of the floor | Lost movement |
| --- | ---: |
| First timed update with no saved direction | 288 units |
| Between hits, including the first landing | At least 22 × 288 − (16 × 256 + 255) = 1,985 units |
| Two stopped updates after the final landing | 576 units |
| Total | At least 2,849 units |

A crossing needs [405,440 units](README.md). Covering those units and
the lost 2,849 units takes at least 1,418 frames. Add that to frame
3,044 to get frame 4,462. Remove just one of the two final stopped
updates and the arithmetic allows 1,417 frames. That weaker bound
would leave the faster load open.

The proof assumes a normal opening, a stationary blocker through the
second hit, the ordinary attack and landing rules, and a crossing that
never exceeds the movement bound outside the contact interval. It also
requires the ordinary bonus. A hit that cuts the first jump short, a
moving thrower or a different fight needs another argument.

## Repeat the two-jump search

Use the [US cartridge and two-frame turn BK2](../Tools.md). The
[example](../crates/search/examples/boomerang.rs) checks the input
digest and replays the original as a control. All edited runs hold
Right after frame 4,260. Tap Up for the jump and B for the kick.

1. Start the first jump on frame 4,261 through frame 4,276. Try B from
   10 through 23 frames later. Keep openings that hit and land by
   frame 4,319 without lethal damage.
2. From each landing, try Up from 1 through 7 frames later. Try B from
   10 through 23 frames after that tap. Keep ignored inputs in the search.
3. Look for a knockout followed by landing by the 21st frame after
   the B tap. Continue those branches through stair entry, lethal damage
   or frame 4,485.

Of 224 first-jump schedules, 153 hit and landed in the first window.
Those 153 checkpoints gave 14,994 second-jump schedules. The fast engine
advanced 1,729,862 branch frames, excluding the shared start and the
unchanged control.

| Observed checkpoint | Count |
| --- | ---: |
| Knockout followed by a landing in the second window | 7,956 schedules |
| Outside the checked movement and contact conditions among those knockouts | 0 schedules |
| Stair entry by frame 4,485 | 179 schedules |
| Tied the control on frame 4,481 | 5 schedules |
| Earlier than the control | 0 schedules |

The shortest measured gap was 24 frames. A tie jumps on frame 4,262,
kicks on frame 4,278, jumps again on frame 4,299 and kicks on frame
4,309. The controls and the model use the same one-based clock. The
search checks selected fields on observed paths. The 7,038 schedules
that failed to show both knockout and landing in the second window
could still reach a later event. This test ends at the stairs and
does not rank full clears.

```sh
lake build Lemurs.NES.Games.KungFu.Route.Boomerang
lake env leanchecker --fresh Lemurs.NES.Games.KungFu.Route.Boomerang
cargo run --release --locked -p lemurs-nes-kungfu-search --example boomerang -- "$ROM" "$MOVIE"
```

## Scrolling the thrower off screen leaves slot 5 occupied

Keep the original recording through frame 4,222. Hold Left + A for
180 frames. On frame 4,384 the thrower reaches screen x = 363 px,
107 px past the right edge of the 256 px picture. The game still
keeps him active in slot 5.

The [ordinary removal check at $AD4D](../Decomp/Source/kungfu.s#L4516)
uses a 40 px margin beyond the screen edge. Type 4 takes the branch
at [$AD28](../Decomp/Source/kungfu.s#L4496) straight to collision
handling. The [other sweep at $ACB8](../Decomp/Source/kungfu.s#L4421)
starts at slot 4 and counts down. Neither test frees a live thrower
merely because he moves off screen.

For a close approach, keep the recording through frame 4,224. Hold
Left + A for 24 frames and then Right + Up. The gap reaches 7 px
on frame 4,396. This exercises the last allowed carry into the
blocking range.

The second search takes 127 checkpoints after frames 4,182 through
4,308. It tests 15 held inputs at each checkpoint for 24, 180 or
420 frames. Hold Right + Up for the remaining updates in each
610-frame window. Stop at lethal player damage or a knockout.

| Observation | Count |
| --- | ---: |
| Trials | 5,715 trials |
| Thrower beyond the right edge at least once | 1,392 trials |
| Thrower inside the ordinary removal zone at least once | 238 trials |
| Lethal hit on Thomas | 4,104 trials |
| Thrower defeated | 27 trials |
| Both still alive after 610 frames | 1,584 trials |

Across 1,270,331 live observations, Thomas never passed the thrower,
reached the stairs or lost the blocking slot. His farthest position was
x = 1,524 px. These are post-frame checks, so transient changes within
one update and other controller sequences remain open.

```sh
cargo run --release --locked -p lemurs-nes-kungfu-search --example boomerang -- "$ROM" "$MOVIE" retreat
```
