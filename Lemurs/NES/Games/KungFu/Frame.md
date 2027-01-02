# Kung Fu · Predict Thomas’s next move and follow the climb from one snapshot

**TL;DR** The Rust rules predict selected changes from one frame to the next and run all 45 automatic stair sequences in nine recordings from the state at entry.

| Hold Left + B on frames 12,958 and 12,959 | Release B on frame 12,959 |
| --- | --- |
| ![Mr. X falls after the kick](frames/still-12964.webp) | ![Mr. X remains standing when B is released](frames/miss-12964.webp) |

**Frame 12,964.** The two [Game A recordings](README.md) differ by one button on frame 12,959. On frame 12,958, the animation changes from step 5
to step 4. Kung Fu reads B but skips the attack handler. On frame 12,959
the steps agree. The [jump rule](crates/search/src/frame/jump.rs) now
accepts B and starts the kick. [Check the dispatch in Lean](Decomp/Dispatch.md).

## Predict one step

The [Rust model](crates/search/src/frame/mod.rs) sees the last completed
picture’s 2,048 bytes of working RAM and the next controller sample.
Each rule reports the fields it can predict at the end of that update.
The [checker](crates/search/src/bin/frame-check.rs) runs the cartridge
separately and stops at the first difference. An example error is
`Walk $049E: expected 0, saw 1`. Thomas can reach the same pixel with the
wrong fractional position and miss the next stair update.

| Rule | What it predicts | Where it stops |
| --- | --- | --- |
| [Walk](crates/search/src/frame/walk.rs) | Direction saved on the previous step, six blocking distances, camera, subpixel carry and stair entry. | A hit can change the final coordinates after the walk. |
| [Jump](crates/search/src/frame/jump.rs) | Updated button latches, launch, attack pause, height and landing. | A new grip can suppress input before the handler runs. |
| [Enemy groups](crates/search/src/frame/spawn.rs) | Random state, spacing, reused slots and forced entrance sides. | The cartridge chooses between two open sides and supplies formation data. |
| [Knife](crates/search/src/frame/knife.rs) | Throw, release, flight, contact and selected lethal displacements on floors 1 and 3. | Multiple projectiles and competing hits can require the original handlers. |
| [Boss](crates/search/src/frame/boss.rs) | Melee overlap, health, repeated hits and the Giant’s damage carry. | The model does not drive every enemy decision or spell. |
| [Clock and bonus](crates/search/src/frame/bonus.rs) | Timer carry, stair movement, health and time awards, score, extra lives and mode changes. | The play clock assumes earlier contact did not kill Thomas that frame. |

These rules run beside the NES. They do not replace the whole game.
Most gameplay predictions start from a fresh snapshot each frame.
The emulator supplies unmodeled state and all pixels. A field left
to the emulator earns no credit in the prediction count.

## Finish the stairs without the emulator

When play changes to stair mode, `Forecast` takes one snapshot.
Each subsequent call to `bonus::update_tally` advances that copy alone
until the next mode. The checked fields include the camera, animation,
timer, score and route dispatch. The caller can discard graphics, CPU
registers and device timing for this calculation. A failed guard returns
`false` and leaves the caller responsible for resuming the original machine.

On [frame 7,568 of the lethal knife route](Search.md#floor-3--taking-the-knife-at-the-stairs-costs-55-frames),
Thomas crosses the stairs and takes a knife hit. The walk reaches
x = 80 px. The hit moves him to x = 84 px, leaves health at `$FF` and
clears the camera offset. The stair routine subtracts 2 **before** checking
for zero. Starting at 112 takes 56 updates. Starting at zero takes
128 updates to wrap. The climb and payout also change. The measured
floor 4 load slips by 55 frames, from frame 8,466 to frame 8,521.

## Skip the walk loop when actors stay fixed

[`until_contact`](crates/search/src/frame/corridor.rs) scans six slots
once to find the nearest blocking band and the first pixel beyond the
stairs. It returns the earlier event and the position and fraction there.
It accepts an uninterrupted walk toward the stairs. It stops being
applicable when an actor moves, a new actor appears or Thomas changes action.

For fraction `f` and distance `d` in pixels, the [Lean walking
formula](Physics/Walk.lean) gives the smallest number of walk updates as
`ceil(max(0, 256 × d − f) / 288)`. From x = 242 px with fraction 32,
Thomas needs to attempt x = 79 px. The formula gives **145 updates**.
Landing on x = 80 px alone would finish the calculation too early.
The Rust tests compare the direct answer with repeated steps across both
directions, every fraction, ten actor kinds and 27 gaps. No timing
claim follows from this comparison.

## Check nine recordings independently

Each [pinned input](splits.json) pairs a P1 stream with the corresponding
QuickNES RAM after each movie row. `--trace` checks both digests before
running predictions. It starts after the Start press, stops 40 frames
after the predicted rescue card, and checks the start, exit and rescue
against the recorded rows. A prediction counts one rule’s claim about
one byte. Several claims can describe a single frame.

| Recording by visible finish | Stair updates | Predictions | Changed bytes predicted |
| --- | ---: | ---: | ---: |
| 3:30.287 · two-frame turn | 4,308 updates | 376,334 predictions | 184,398 changes |
| 3:30.653 · knife after Giant | 4,310 updates | 372,645 predictions | 184,227 changes |
| Knife on stair entry | 4,348 updates | 374,128 predictions | 184,905 changes |
| All nine recordings | 39,046 updates | 3,351,355 predictions | 1,657,780 changes |

The nine keys in `splits.json` are `Skim`, `Lapis`, `Ghost`, `Onyx`, `Jade`,
`Joeref`, `Ember`, `Sable` and `Spruce`. All predictions matched on those
paths. Row 1 differs in the [earlier independent RAM comparison](Decomp/ReplayC/README.md).
The rules in this table start after Start. An untested input can expose
a missing condition.

## Compare video and state-only runs

Run from the Lemurs root. Supply the [US image](cartridge.json), an
eligible quickerNES `.bk2` or raw `.pads` recording and, for the trace
check, a matching 2,048-byte post-frame RAM record per row.

```sh
cargo build --locked --release -p lemurs-nes-kungfu-search --bin frame-check
check=target/release/frame-check
"$check" --trace "$PADS" "$RAM"
"$check" "$ROM" "$MOVIE" --state
"$check" "$ROM" "$MOVIE" --video
"$check" "$ROM" "$MOVIE" --verify
cargo nextest run --locked -p lemurs-nes-kungfu-search --lib --bin frame-check
```

- `--state` asks for no video planes. The NES still runs device side
  effects and the cartridge’s display code. The [RAM judge](crates/search/src/frame/finish.rs)
  predicts the score. This result is provisional.
- `--video` renders every picture and compares the RAM prediction with the
  visible READY edge, the first empty exit after Mr. X and 41 consecutive
  rescue pictures. Frame 487 to frame 13,125 gives 12,638 elapsed frames
  on the faster input. Frame 487 to frame 13,147 gives 12,660 elapsed
  frames on the other. The rescue cards appear on frames 13,865 and 13,887.
- `--verify` also renders the same P1 stream on the scalar NES and checks
  every native palette and emphasis byte against the event-driven NES. A
  third machine skips video between periodic checks and resumes for the final
  stairs. Each picture must match RAM, registers, program counter, cycles,
  scanline and dot. The two startup pictures are neutral on all three machines.

The [Lean grader](Replay.lean) owns the official replay result. Its ordered
boss and stair checks describe the ordinary category. A rejected route
can still be relevant to a [search for skips](Route/README.md).
