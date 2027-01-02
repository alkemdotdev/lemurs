# Kung Fu · Mr. X retreats too slowly for a sub-3:30 finish after this first hit

**TL;DR** After the first kick lands on frame 12,907, the ordinary movement and attack rules put the earliest possible visible exit at frame 13,117, at least 10 frames too late.

Keep the [two-frame turn run](../Tools.md) through the first hit on
Mr. X. Timing starts on frame 487, so a finish below 3:30.000 requires
the exit to clear by frame 13,107. That run clears it on frame
13,125. Count controller rows from 1 on the [NTSC Game A clock](../Baseline.md).

## The first 12 input rows lead to the same coordinates

We tried all 36 legal inputs on each row after frame 12,907. For the first
12 rows, every choice puts both fighters at the same positions as holding
Left + B on frame 12,908 and Left thereafter. On frame 12,920 Thomas can
reach x = 277 px, stay at x = 278 px or reverse to x = 279 px.

| Through | Input schedules | Different NES states | Cumulative frames emulated |
| --- | ---: | ---: | ---: |
| Frame 12,908 | 36 | 36 | 36 frames |
| Frame 12,915 | 2,821,109,907,456 | 108 | 24,012 frames |
| Frame 12,919 | 4,738,381,338,321,616,896 | 162 | 40,860 frames |
| Frame 12,920 | 170,581,728,179,578,208,256 | 1,308 | 46,692 frames |

The [controller search](mrx_frontier.rs) checks every branch before
sharing later work. The machines must agree on the complete execution
state at the same depth, including the devices and input latches.
Hashes only group candidates. We keep the number of paths that reached
each machine. All remained in play on floor 5 with 4 lives.

The 17 fields below matched through frame 12,919. These are observations.
Using them as the join key would lose decisions that affect the next step.

| State after frame 12,915 | RAM | Observed |
| --- | --- | --- |
| Mode and floor index | `$51`, `$5F` | 2, 4 |
| Boss phase, fast timer | `$7B`, `$30` | 1, 0 |
| Slow wait, tick phase, retreat timer | `$3C`, `$20`, `$44` | 4 ticks, 8 frames, 1 tick |
| Frame counter, boss health | `$49`, `$04A5` | 120, 24 HP |
| Boss X and fraction | `$D3`, `$E4`, `$049D` | 254 px, 64/256 px |
| Boss walk increment and alert | `$038B`, `$038C` | 85/256 px, 0 |
| Thomas’s X and fraction | `$D4`, `$E5`, `$049E` | 281 px, 224/256 px |

## The first kick starts a four-tick wait

The [hit handler](../Decomp/Source/kungfu.s#L9600) starts phase 7 on
frame 12,908. Seven updates later, [Mr. X steps back 9 px](../Decomp/Source/kungfu.s#L9785)
and sets his wait to 4. The [timer update](../Decomp/Source/kungfu.s#L844)
already happened. The next four ticks fall on frames 12,924, 12,935,
12,946 and 12,957. A completed block starts the wait again.

The [first overlap](../Decomp/Source/kungfu.s#L7370)
sets an alert. A later check can hurt Mr. X only below phase 5. While
the wait is positive [the approach check](../Decomp/Source/kungfu.s#L9667)
keeps him from starting phases 2 through 4. In phases 0 and 1 an alert
at a gap of at most 32 px [forces a jump or block](../Decomp/Source/kungfu.s#L9637)
before the next hit. The [attack boxes](../Physics/Boss.lean#L39) reach
at most 29 px. Starting 33 px apart, Thomas can close at most 2 px and
Mr. X at most 1 px in one ordinary walk. Phases 5 through 7 reject damage
and [clear the alert on exit](../Decomp/Source/kungfu.s#L9800).

## Give Mr. X every chance to retreat

The [budget checker](../crates/search/src/bin/mrx_retreat.rs) enumerates
counts of completed blocks and jumps through the frame before a possible
second hit. A [block](../Decomp/Source/kungfu.s#L9743) takes at least
14 updates including entry. A [jump](../Decomp/Source/kungfu.s#L9806)
takes 22 updates, counting entry, 20 timer updates and the final exit.
Each can move Mr. X 9 px toward the stairs. Give him another
[85/256 px](../Decomp/Source/kungfu.s#L9923) on every remaining update,
even while he waits. This overestimates how far he can retreat.

Pulling away by 65 px would [clear the wait](../Decomp/Source/kungfu.s#L9626).
To beat the recorded stairs, Thomas must still reach the trigger by
frame 13,122. At each earlier row the checker gives Thomas full speed
for the rest of the run and computes the furthest right he could be.
Even paired with the leftmost possible boss, the largest gap is 58 px.
The first distance reset therefore cannot occur on such a route.

Of 2,666 budgets on [Thomas’s attack turns](../Decomp/Source/kungfu.s#L1552)
that pass the timer check, one minimum allows a second hit on frame
12,957. Grant one jump and 19 walks. Mr. X stays at or to the right
of x = 239 px. The [18 px barrier](../Decomp/Source/kungfu.s#L3521)
forces a permitted leftward step to start at or beyond x = 258 px.
The walk checks the boss *before* he moves. Give Thomas the largest
fraction, 255/256 px, then a full step of 288/256 px.

That leaves at least `(258 − 79) × 256 − 255 − 288 = 45,281` units of
1/256 px. They require 158 more walking updates. Even granting instant
defeat on that second hit, no further blocking and no landing delay,
the stairs cannot come before frame 13,115. Add the [two pictures](../Timing.lean)
until the exit clears. No claim of attainability follows.

This bound assumes the boss stays active ahead until the next hit,
current side and distance measurements, ordinary attack boxes, no timer
or slot corruption, alternating turns and the [walking speed limit](../Route.lean).
A different first hit or an unusual displacement requires a new calculation.

[The Lean proof](Retreat.lean) checks the same bound even if Thomas
can attack on *every* frame. `gap` bounds the separation before any
distance reset. `bound` combines the fourth tick with the walking budget.
`relaxed_example` shows the arithmetic alone allows frame 13,115. These
theorems assume the motion and timer inequalities, independently of the
emulator checks on the first 13 controller rows.

## Repeat the checks

The numerical bound needs no cartridge. Run from the repository root.

```sh
lean -DwarningAsError=true Lemurs/NES/Games/KungFu/Route/Retreat.lean
cargo run --locked -p lemurs-nes-kungfu-search --bin mrx_retreat
cargo nextest run --locked -p lemurs-nes-kungfu-search --bin mrx_retreat
```

The 13-row sweep also needs the [exact-state engine](https://github.com/alkemdotdev/lemurs/pull/102)
and the pinned US image and recording. The engine must implement
`Hash` and `Eq` on the full machine. Use absolute paths for both inputs.
Compile the probe in an isolated archive of a revision containing both
changes. This keeps it out of builds on earlier engines.

```sh
mkdir -p .local
study=$(mktemp -d .local/retreat.XXXXXX)
git archive HEAD | tar -x -C "$study"
game="$study/Lemurs/NES/Games/KungFu"
cp "$game/Route/mrx_frontier.rs" "$game/crates/search/src/bin/"
cargo test --manifest-path "$study/Cargo.toml" --locked -p lemurs-nes-kungfu-search --bin mrx_frontier
cargo run --manifest-path "$study/Cargo.toml" --release --locked -p lemurs-nes-kungfu-search --bin mrx_frontier -- "$ROM" "$MOVIE"
```

[Count the second jump kick and the landing stops](SecondKick.md) to
tighten this bound to frame 13,125 under the additional assumptions.
The comparison also checks the earlier route after shifting its clock
by 33 frames on floor 5.
