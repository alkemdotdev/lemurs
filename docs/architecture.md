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

## Register a game

Core maintainers admit a platform in [platforms.toml](../Lemurs/platforms.toml).
Platform maintainers bind each game slug to one folder. The [NES roster](../Lemurs/NES/platform.toml)
gives Super Mario Bros. its stable ID, `nes/smb1`.

```toml
[games.smb1]
manifest = "Games/SMB1/game.toml"
```

The [game manifest](../Lemurs/NES/Games/SMB1/game.toml) supplies the title,
commands, categories, article order, links and project credits. Keep the
cartridge digests in the named revision and the individual runs in
`runs.json`. A game can start with a page or a model. Add grading when you
can reproduce a finish from a cold start.

| Command | What it reads |
| --- | --- |
| `cargo lemurs list --json` | All approved platforms and games, including games with only a page |
| `cargo lemurs engines nes` | The reference, available engine IDs, aliases and observations |
| `cargo lemurs check nes/smb1` | The six opening cases and their Lake executable |

Use lowercase letters, digits and single hyphens in slugs. Changing a display
name preserves the public ID. When you specify `site.category_order`, list
every category exactly once. Otherwise the site sorts by slug.

### Grade a movie

```sh
cargo lemurs grade nes/smb1 --category any --rom "$SMB1_ROM" --input "$MOVIE" \
  --engine lemurs-nes-rust --compare-with lean --headless
```

The CLI resolves `categories.any.grader` to `graders.full-game`. A Lake runner
names an executable. A Cargo runner sets `runner = "cargo"`, `package` and
`target` to select a workspace binary. Both receive the image, `--candidate`
movie, `--category` key and selected replay options as separate arguments.

Use `lemurs-nes-lean` for the reference. The Rust engine accepts `rust` and
`native`. Use `event-driven` for `lemurs-nes-rust-event-driven`. The NES adapter compares
either Rust path against Lean. A difference stops grading before the CLI
prints a score. Headless SMB1 replay still reads rows 144–167 to confirm the
ending. A RAM-only adapter cannot supply that evidence.

The CLI checks the receipt against the input hashes, revision, rule version,
clock, rank direction, score unit and selected engine. SMB1 ranks whole
frames and shows milliseconds. Preserve the receipt and recording together.
[Verify the receipt and review route eligibility](submitting-runs.md) before accepting a result.

## Choose the game checks

[CI](../.github/workflows/check.yml) uses `cargo lemurs list --json` to select
registered games with a check command. [The selector](../infra/game_checks.py) compares the
pull request base with the checked-out commit. The [CI plan](../infra/README.md#review-a-change)
runs the full suite on main and on manual requests.

| Change | Games checked by the selector |
| --- | --- |
| Edits inside one isolated registered game | That game |
| Shared files, several games or a manifest edit | All registered games |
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

A single-game PR can skip the platform diagnostics and benchmarks after
the dependency check. CI still builds the replay targets, audits proofs,
runs the Rust and website suites and checks the selected model. Tracked
manifests missing from the registry fail CI. Public CI uses no commercial
game images.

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
