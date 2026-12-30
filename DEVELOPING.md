# Run a Lean model from the Lemurs CLI

**TL;DR** Run `cargo lemurs check toy/dash` to see when a game can safely skip drawing the screen.

Use Git, Rust with rustup, and Lean with [elan](https://lean-lang.org/install/).
The checkout selects stable Rust and the Lean version in `lean-toolchain`.
The first build downloads dependencies. Dash uses no game image.

## Try one game

```console
$ cargo lemurs list
toy/dash
$ cd Lemurs/Toy/Games/Dash
$ cargo lemurs check
toy/dash: 2 cases passed
```

You can also run `cargo lemurs check toy/dash` from the root. The alias
builds the local CLI from the current checkout. To use `lemurs` directly,
run `cargo install --locked --path crates/lemurs-cli` from the root.
Reinstall after changing the CLI, or use the alias to pick up each edit.

**Optional direnv setup.** Run `cargo build -p lemurs-cli`, review
[the example](.envrc.example) and copy it to `.envrc` if you have no local
one. Run `direnv allow` to opt in. It appends the debug directory to your
existing path. Use `command -v lemurs` to see which binary wins.

## Check the shortcut

Dash is a toy machine. Press Right twice. The first move lights pixel 1.
An interrupt can make that pixel block the next move.

| Interrupts | Full positions | Guarded positions | Always skip drawing |
| --- | --- | --- | --- |
| Off | 1 → 2 | 1 → 2 | 1 → 2 |
| On | 1 → 1 | 1 → 1 | 1 → 2 |

- [The game manifest](Lemurs/Toy/Games/Dash/game.toml) names a Lake
  target and gives two input and output pairs. Try changing one expected
  position and check that the command fails. Restore the value afterwards.
- [The model](Lemurs/Toy/Games/Dash/Model.lean) proves the shortcut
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
[lakefile.toml](lakefile.toml) and import the model in [Lemurs.lean](Lemurs.lean).
Check both a legal example and a case that would catch a wrong shortcut.

The [workspace library](crates/lemurs-workspace/src/lib.rs) discovers
these files. Each case starts a fresh `lake exe` process. The library sends
one JSON request on standard input and compares the complete JSON reply.
Both carry `version = 1`. The [Lean entry point](Lemurs/Toy/Games/Dash/Main.lean)
checks the game's fields. Write diagnostics to standard error and exit
with a failure if you cannot answer. Send a whole input sequence in one call.

Use the root `crates/` for reusable tooling and the thin CLI. Register
new platform or game crates in the same Cargo workspace. Add a crate
beneath its owner's directory when it has an actual consumer.

## Run the checks

```sh
./check
lake build
lake env leanchecker Lemurs.Toy.Games.Dash.Model
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
python3 -m unittest discover -s tests
```

## Measure a trace

From a clean checkout, run the following commands. Keep measurements under
`.local/` so a local experiment stays out of Git.

```sh
lake build bench-dash
python3 infra/benchmarks.py --head .lake/build/bin/bench-dash \
  --revision "$(git rev-parse HEAD)" --out-dir .local/dash
```

[Example chart](benchmarks/examples/dash/timing.svg) · [Raw samples from the same run](benchmarks/examples/dash/raw.json)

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
