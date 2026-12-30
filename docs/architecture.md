# Build an executable model and check faster versions

**TL;DR** Start with a Lean model you can run, then prove which work a faster implementation can skip for a particular task.

This is the design direction for Lemurs. Each platform and game needs its
own evidence before a shortcut can stand in for the full machine.

## Keep a game together

Use one Lean hierarchy and one Cargo workspace. The root `crates/` holds
reusable project libraries and the thin `lemurs` CLI. Keep platform and
game packages under their owners. A Rust project should be able to use a
library without importing the CLI.

| Area | Owns | Can use |
| --- | --- | --- |
| Core | Shared mathematics, search and verification | General libraries |
| Hardware | Reusable devices | Core |
| Platform | Machine, controllers, emulator adapters | Hardware and Core |
| Game | Logic, proofs, searches, grading, runs and articles | Its platform, Hardware and Core |

Keep dependencies pointing toward shared foundations.
A game cannot depend on another game. Move shared work to the narrowest
common owner. Use the changed paths to request review and the dependencies
to select tests. Reject an unexpected cross-game dependency. When the scope
is unclear, expand the checks.

![A route change affects one game. A shared controller change also affects the other games using it.](contributing/ownership.svg)

## Choose the game checks

[CI](../.github/workflows/check.yml) uses `cargo lemurs list` to discover
registered games. [The selector](../infra/game_checks.py) compares the
pull request base or the previous push revision with the checked-out commit.

| Change | Games checked by the selector |
| --- | --- |
| Edits inside one isolated registered game | That game |
| Shared files, several games, an unregistered game or a manifest edit | All registered games |
| New, removed or renamed files | All registered games |
| Missing history, uncertain imports or incomplete Cargo metadata | All registered games |

An incoming dependency from another game or shared code also selects all
games. The selector checks Lean imports and Cargo's resolved dependencies,
including optional features. It permits the import-only `Lemurs.lean` module
and the Dash benchmark to use game code because CI checks both every time.
Importing either from elsewhere widens the check. Keep file reads, generated
code and build scripts within their owners too. The selector cannot infer
every dependency from those sources.

Run `python3 infra/game_checks.py --base origin/main` from a clean checkout.
Omit `--base` to check every registered game. An empty registry or a failed
game check exits with an error.

The selector only changes the explicit `cargo lemurs check <id>` calls.
The Dash working-directory check, benchmarks, workspace tests, website,
NES diagnostics and World 1-1 build and figure checks still run. Public CI
needs no commercial game image.

## Make the model executable

Define a step by the current state, its inputs and the next state. State
exactly when the machine samples a button or reads a register. A frame can
be a useful step if every observation between frames is accounted for.
When mid-frame reads matter, preserve their order and timing.

An executable model gives us a reference implementation for what it covers.
Compare it against independent emulators and hardware observations. Keep
the first disagreement as a test. A proof about the model alone cannot
establish how a particular console behaves.

## Prove what can be skipped

Suppose a search needs the finish tick and never displays the picture.
Can it drop the frame buffer? A display interrupt might change when the
processor sees an input. A game might read a status bit set during drawing.

1. **Define the question.** Fix the machine revision, allowed starting
   states, legal inputs, timing and observations. Include every value
   that affects legality, ranking or when the search stops.
2. **Trace dependencies backwards.** Start at those observations. Follow
   reads, writes, control flow, interrupts, clocks and transfers between
   devices. Analyze the hardware alone for a platform shortcut. Add the
   game's reachable code and states for a narrower one.
3. **Propose a smaller state.** Delete a memory field only when no allowed
   continuation can expose its value. An analysis tool or agent can suggest
   fields to remove and state the condition that makes each removal safe.
4. **Check the argument in Lean.** Show that both starts correspond, each
   legal step preserves that relation, and observations agree. For a whole
   frame that replaces many steps, cover the intervening events too.
   Include a failing example outside the assumptions when possible.
5. **Keep the guard.** Run the full model when the condition fails. Tie the
   proof to its assumptions and dependencies so a change rebuilds it.
   Reuse the checked theorem for every run in its domain.

With an equality of Lean functions, [`@[csimp]`](https://github.com/leanprover/lean4/blob/master/src/Lean/Compiler/CSimpAttr.lean)
can select the specialized implementation during compilation. A conditional
shortcut needs a function that handles both cases and a proof about that
whole function.

## Use Rust where it helps

Rust can run a search, call a Lean model in batches or simulate many
machines in parallel. A search that needs a proof may belong entirely in Lean.
For a parallel implementation, check that each lane has the same observable
trace as its own independent run. Include reset, early finish and lanes
that finish at different times.

Keep the boundary small. Start with versioned, typed inputs and outputs.
Measure before moving a tight loop across the
[Lean native interface](https://lean-lang.org/doc/reference/latest/Run-Time-Code/Foreign-Function-Interface/).
An equivalence claim about a Rust implementation needs an argument that
covers the Rust code and how it represents state. Matching test traces
provide evidence. Label them as tests.

Prefer existing libraries where they fit. Consider these options when adding
dependencies.

| Need | Options to consider |
| --- | --- |
| Commands, diagnostics and logs | clap, thiserror, anyhow, tracing |
| Game manifests and package discovery | serde, toml, cargo_metadata |
| Custom input formats and precise errors | chumsky, ariadne |
| Parallel work | rayon |
| Regression tests | proptest for properties, insta for reviewed snapshots |
| Performance | Criterion or a workload-specific harness |
| Interactive pages | A reusable Rust library compiled to WebAssembly, with wasm-bindgen or web-sys at the browser boundary |

Use native tools by default. Keep direnv optional and preserve the user's
existing tools. A game contributor should only need the toolchain for the
task at hand.

## Keep performance claims reproducible

Benchmark parsers, emulator steps, state copies, search and shared tools
when they matter to a real workload. Give each workload a stable identifier,
input version and correctness check.

- Run the base and proposed revisions on the same runner. Alternate the
  order, warm up first and preserve raw samples, commit IDs, build settings,
  toolchain, machine class and units. Compare like workloads.
- Give the PR a chart and exact values. Store results from the main branch
  for historical comparison. Mark a new workload as a first measurement.
- Fail on an incorrect result. Flag timing changes outside measured noise.
  Repeat a suspected slowdown under comparable conditions before using it
  as a merge gate. A fixed input taking more time to simulate differs from
  a route taking more game ticks to finish.
- Revisit measured bottlenecks periodically. Give each optimization a
  baseline, a target workload and a correctness test. Keep improvements
  only when reviewers can reproduce the result.
