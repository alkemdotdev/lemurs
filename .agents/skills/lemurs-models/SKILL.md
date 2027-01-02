---
name: lemurs-models
description: "Develop or test Lean models of machines, games and specialized execution."
---

# Model a machine or game

Start with a small executable Lean definition. Name the legal states,
inputs, timing and observations. Keep reusable devices independent of
games. Put game rules, shortcuts and hypotheses in the game's directory.

## Make failures easy to reproduce

Choose a correct, readable transition before tuning it. Identify the first
wrong observation and its unit. For a bad input, name the source, row,
field, value and allowed range. For a trace mismatch, show the clock,
address, operation and both values. Preserve a short failing case, including
the input or seed. Keep private data out of public logs.

For example, a CPU example with `256` in column `a` should point at the
cell and say the accumulator accepts 0 to 255. Keep that check when a
parser changes. Measure throughput separately.

## Compare and profile a faster engine

Keep the cycle reference runnable. State which frame observations the
candidate promises, which devices it supports and what it omits. Generate
bounded code and tables from the reference where practical. Check the
generated result against an independent execution of that reference.

- For the NTSC frame runner, run `lake exe nes-frame-check`, then
  `cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE" --engine compare`.
  Use `--engine compare-event-driven` for the experimental event-driven engine.
  Repeat with `--headless`. Confirm both pad streams, lag, rendering side
  effects, and the first picture after turning output back on.
- Use `cargo lemurs bench-nesemu` for cross-engine timing. Align on the
  cartridge counter, verify every update and rotate the run order. Separate
  raw pixels, RGB with audio and headless runs. Use TetaNES 1.0.0 = 1.00×
  as the baseline for each [NES benchmark case](../../../benchmarks/nesemu/).
  Divide its median time by the candidate's median time. Show the case
  and baseline in the plot. Use real time only for playback pacing.
- Profile a single uninterrupted replay with `--profile FILE`. Use
  `node infra/profile_charts.ts FILE DIR` for a timeline, breakdown and
  trace. Keep per-batch timing distinct from the outer process clock.
- Generate a plot for each measured case. Put the system and metric in its
  title. Give the case and mode in its subtitle. Name the baseline beside
  each speed ratio. State whether the clock measures a full run or just
  the timed loop. Inspect the plot in isolation.
- Test one optimization at a time, alternate trial order and keep slower
  samples. If a trace changes, show the first disagreement before reporting
  speed. Publish the actual sample count, output mode, units and median.
  See the [profiling examples](../../../benchmarks/replay/README.md).

## Hardware

- Pin the image format, revision, mapper and device profile. Test parsing
  and round trips with a normal input, a corrupted byte and an invalid map.
- Compare an independent implementation at the same clock, operation order
  and sampling point. Test an instruction boundary and a real device event.
  Stop at the first difference. Report an unimplemented read explicitly.
- For a shortcut, prove the observations agree over all legal continuations
  in its domain. Check the guard and the full-model fallback. For example,
  a display interrupt can change movement even when nobody sees the picture.
- Rebuild after inputs change. Audit the theorem's dependencies and run
  a separate kernel check. Test any Rust implementation independently.
  Keep restricted images and raw memory out of Git. Keep lifted game code
  local except for the two reviewed text listings in the
  [Kung Fu subtree](../../../Lemurs/NES/Games/KungFu/Decomp/Source/README.md).
  Its cartridge data and rebuilt images stay local.

## Game logic

- Research the current routes and rule set. Use known shortcuts as tests.
  Give each transition a source, a cost unit and a condition for taking it.
  Retain inventory, abilities, gates and reset history when they affect play.
- Include an alternate route, a legal trace and an action that a gate
  blocks. For a lower bound, consider a checked potential function.
  Replay distinct optimal inputs when they tie.
- Map an independent replay onto the model using stable events. Find the
  first impossible step. Check for a bad label, missing edge, revision
  mismatch or new shortcut. Save the failing case before fixing it.

State which model the proof covers. A graph bound needs an argument
connecting the machine's reachable states and steps to the graph.

## Check the Dash shortcut

Dash is a toy machine. Press Right twice. The first move lights pixel 1.
An interrupt can make that pixel block the next move.

| Interrupts | Full positions | Guarded positions | Always skip drawing |
| --- | --- | --- | --- |
| Off | 1 → 2 | 1 → 2 | 1 → 2 |
| On | 1 → 1 | 1 → 1 | 1 → 2 |

- [The game manifest](../../../Lemurs/Toy/Games/Dash/game.toml) names a Lake
  target and gives two input and output pairs. Try changing one expected
  position and check that the command fails. Restore the value afterwards.
- [The model](../../../Lemurs/Toy/Games/Dash/Model.lean) proves the shortcut
  preserves every sampled position for any initial state and finite input
  list when interrupts stay off. With interrupts on, the guarded version
  runs the full model. The counterexample explains why.
- The equality marked `@[csimp]` lets the Lean compiler substitute the
  guarded version for the original position calculation. The statement
  covers positions in Dash. It makes no claim about real hardware.

## Add a model

The platform maintainer binds a slug to `Games/<game>/game.toml` in
`Lemurs/<platform>/platform.toml`. The game defines its display name,
`commands.check` Lake target and at least one case in that manifest. Register the executable in
[lakefile.toml](../../../lakefile.toml) and import the model in [Lemurs.lean](../../../Lemurs.lean).
Check both a legal example and a case that would catch a wrong shortcut.

The [workspace library](../../../crates/lemurs-workspace/src/lib.rs) discovers
these files. Each case starts a fresh `lake exe` process. The library sends
one JSON request on standard input and compares the complete JSON reply.
Both carry `version = 1`. The [Lean entry point](../../../Lemurs/Toy/Games/Dash/Main.lean)
checks the game's fields. Write diagnostics to standard error and exit
with a failure if you cannot answer. Send a whole input sequence in one call.

For local cartridge runs, set the optional `commands.replay` field to the game’s
Lake executable. Keep the public `check` cases runnable without the
cartridge. Give both emulators identical input bytes, reject incomplete
frames and report the first mismatch. For example, `nes/smb1` checks
365 opening frame pairs. Its separate full-game grader checks the category,
rule version, clock and cartridge revision. Run `cargo lemurs engines nes` to
see which observations each engine supports. A grader must reject an engine
that cannot supply a required observation.

List new Rust packages explicitly in the root `Cargo.toml`. Keep game
packages under the game and shared tools under the root `crates/`.

## Run the checks

```sh
./check
lake build
lake env lean --run infra/ProofAudit.lean
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
python3 -m unittest discover -s tests
```

[The proof audit](../../../infra/ProofAudit.lean) builds `Lemurs.lean` and
every tracked or unignored Lean source under `Lemurs/` and `benchmarks/`.
New files need no CI list entry. The audit runs `lake --wfail build`, so
even cached warnings fail the check. Leave `warn.sorry` enabled. Lean drops
anonymous `example` proofs after elaboration, so only their build diagnostics
reach the audit. Give a proof a theorem name for dependency checks and replay.

The audit rejects project axioms, duplicate declaration names in a shared
environment and `sorryAx` in stored definitions. It follows the dependencies of
each theorem, including private and generated proofs, and allows only
`propext`, `Quot.sound` and `Classical.choice`.

One temporary root imports all modules without a global `main`.
`leanchecker --fresh` replays that root and its dependencies from an empty
environment. Programs would conflict on `main`, so one more `leanchecker`
command replays each against its own imports. Keep model proofs in shared
modules to get fresh replay. Both checks use Lean’s kernel. They cannot
establish that a model matches the hardware or that its statement captures
the intended claim.

## Measure a trace

Run `python3 infra/benchmarks.py` from the root. The [benchmark guide](../../../benchmarks/README.md)
covers the seven workloads, paired comparisons, raw samples and main history.
The [original Dash chart](../../../benchmarks/examples/dash/timing.svg) and
[its raw samples](../../../benchmarks/examples/dash/raw.json) document the earlier
Dash-only format. A test redraws that chart from the saved samples.
