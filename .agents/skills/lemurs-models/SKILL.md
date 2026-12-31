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
  Keep restricted images, lifted game code and raw memory out of Git.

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

Keep each game under `Lemurs/<platform>/Games/<game>/`. Give it a
`game.toml` with a unique lowercase ID like `toy/dash`, a Lake executable
target and at least one case. Register the executable in
[lakefile.toml](../../../lakefile.toml) and import the model in [Lemurs.lean](../../../Lemurs.lean).
Check both a legal example and a case that would catch a wrong shortcut.

The [workspace library](../../../crates/lemurs-workspace/src/lib.rs) discovers
these files. Each case starts a fresh `lake exe` process. The library sends
one JSON request on standard input and compares the complete JSON reply.
Both carry `version = 1`. The [Lean entry point](../../../Lemurs/Toy/Games/Dash/Main.lean)
checks the game's fields. Write diagnostics to standard error and exit
with a failure if you cannot answer. Send a whole input sequence in one call.

For local cartridge runs, set the optional `replay` field to the game’s
Lake executable. Keep the public `check` cases runnable without the
cartridge. Give both emulators identical input bytes, reject incomplete
frames and report the first mismatch. For example, `nes/smb1` checks
365 frame pairs and never awards a finish.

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

From a clean checkout, run the following commands. Keep measurements under
`.local/` so a local experiment stays out of Git.

```sh
lake build bench-dash
python3 infra/benchmarks.py --head .lake/build/bin/bench-dash \
  --revision "$(git rev-parse HEAD)" --out-dir .local/dash
```

[Example chart](../../../benchmarks/examples/dash/timing.svg) · [Raw samples from the same run](../../../benchmarks/examples/dash/raw.json)

This example comes from a local Apple Silicon run. The chart test redraws
the saved samples so a rendering change can be reviewed without treating
another machine’s timing as a performance target.

Open `.local/dash/summary.md` for medians, `timing.svg` for the chart and
`raw.json` for individual samples, units, system and revision.

Each trace uses 10,000 steps with interrupts off. Every third input moves
right. The starting phase varies. Each process warms up twice, then measures
11 pairs in alternating order. Three processes give 33 pairs per revision.
The timer excludes startup, input generation, the equality check and output.
A mismatch anywhere in the trace fails the run.

GitHub checks the proposed merge and builds its first parent on the same
runner when the workload and Lean toolchain match. Each trace gets a
retest note if all three medians rose. Time alone cannot block a merge
until we know the noise for that workload. A new or changed workload
gets a first measurement. Compare the same model across revisions to
claim a speedup. The gap between the two models answers a different question.

Find the chart and raw samples under **Artifacts** on the Actions run.
The workflow requests 90 days of retention. The commit in the artifact
identifies the tested merge or push. Keep a durable copy of the evidence
when publishing historical claims.
