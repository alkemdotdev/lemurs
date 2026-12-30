# Contributing to Lemurs

**TL;DR** Keep each game self-contained and give reviewers a way to reproduce every result.

## Make one change at a time

Run `./check` before opening a pull request. Show the result and how
you tested it. Keep each pull request small enough to review as one commit.
GitHub squashes it into `main`.

Add a directory when it has working code or content. Use these boundaries.

| Path | What belongs here |
| --- | --- |
| `Lemurs/Core/` | Mathematics, search and verification shared across platforms |
| `Lemurs/Hardware/<device>/` | Devices that more than one platform can use |
| `Lemurs/<platform>/` | The machine, its controllers and emulator adapters |
| `Lemurs/<platform>/Games/<game>/` | The game's models, graders, inputs, results and articles |

Put Lean modules directly in their area. Place Rust packages in
`crates/<name>/` under the same owner. Games can depend on their platform,
shared devices and Core. Keep game code out of shared libraries and other games.
Use root `crates/` for the CLI and project-wide Rust libraries.

Add code owners and checks with each area. Run the affected game's checks for
local changes and test all affected games when a shared dependency changes.
Ask a core maintainer to review changes to grading rules or integration.

## Show how a result was measured

- Identify the game revision by SHA-256. Keep commercial game images,
  save states, raw memory dumps, credentials and local paths out of Git.
- Define the start, valid inputs, finish event, clock and ranking rule before
  accepting a result. Let the grader drive a fresh emulator from recorded inputs.
- If a memory read replaces rendering, compare the two around the finish.
  Include a near miss. Refuse a score when the evidence is ambiguous.
- Replay the best accepted input in CI. Under the same rules, the best result
  must tie or improve. Give changed rules a new version and keep the old evidence.
- State which claims a proof covers and which observations came from replay.

## Choose a language

See the [architecture guide](docs/architecture.md) for the shared workspace,
executable models, specialized emulators and benchmark policy.

Start with Lean when a model, algorithm or check benefits from an executable
definition or a proof. A search can live in Lean too. Use Rust for the CLI,
reusable libraries, integrations and workloads that benefit from it. Keep
Python for small checks, CI and occasional scripts.

Keep the interface between languages typed. Pass a batch of inputs and name
the clock and units in the response. Check that both sides agree on a tiny
case and reject a malformed one. A proof about the Lean model covers only
its stated assumptions and observations. Test external implementations
separately.

## Write for readers

Use [lemurs-writing](.agents/skills/lemurs-writing/SKILL.md). Follow STE80
in a natural voice. Write the way you would explain a move to a friend
holding the controller.

- Name the game, relevant character or stage and move in the title.
  “Switchback — Boost past all three hazards” tells readers what to try.
- Start each README, article, page and report with a title and inline
  **TL;DR**. Every TL;DR is **exactly one complete sentence**.
- Use everyday words, active voice and one term per idea. Explain necessary
  jargon once. Keep any condition that changes what the reader can conclude.
- Number the inputs. Use bullets for choices, tables for comparisons, plots
  for trends and annotated game frames for position or timing. Credit the
  people who found and checked the result.
- Put units beside every measurement, including table cells and tooltips.
  Write `13:26.333` for a clock reading and `83ms`, `2.067s faster` or
  `1m2.067s` for durations. Compare original counts before rounding.
  See the [unit guide](.agents/skills/lemurs-writing/references/units.md).

## Write a pull request

Use [lemurs-pr](.agents/skills/lemurs-pr/SKILL.md) and the
[GitHub template](.github/pull_request_template.md). Write for the person
deciding whether to merge. The diff already shows each code edit.
Use the four headings below without emojis. Multiple claims can share
one numbered note. Give each mention a compact return link.

| Section | What the reader needs |
| --- | --- |
| Overview | Inline **TL;DR** in exactly one sentence, then one or two bullets on the benefit. |
| Results | Actual outcomes. Show measurements, a working example or a diagram. |
| Approach | The important decision, what motivated it and what you learned. |
| Details | Linked, numbered, collapsed notes with evidence, exact commands, output and links. |

## Code Review Rules

- Flag changes that could accept an illegal input, change a finish event
  or compare incompatible clocks. Give the smallest failing example.
- Flag a shortcut that drops observable behavior, or a proof claim that
  reaches beyond its assumptions. Identify the missing condition or test.
- Flag restricted game images, saves, raw dumps, credentials and private
  paths in public files or build outputs.

For each finding, name the consequence and point to the relevant change.
Keep style suggestions separate from correctness findings.

## Choose a task guide

| Task | Guide |
| --- | --- |
| Establish the best comparable run | [Baseline](.agents/skills/lemurs-baseline/SKILL.md) |
| Define a claim or challenge it | [Evidence](.agents/skills/lemurs-evidence/SKILL.md) · [Review](.agents/skills/lemurs-review/SKILL.md) |
| Model a device or a game | [Machines](.agents/skills/lemurs-machines/SKILL.md) · [Models](.agents/skills/lemurs-models/SKILL.md) |
| Search routes or reuse a shared start | [Search](.agents/skills/lemurs-search/SKILL.md) · [Forks](.agents/skills/lemurs-forks/SKILL.md) · [Compute](.agents/skills/lemurs-compute/SKILL.md) |
| Check a finish or score | [Replay](.agents/skills/lemurs-replay/SKILL.md) · [Scores](.agents/skills/lemurs-scores/SKILL.md) |
| Explain a trick or review a page | [Walkthrough](.agents/skills/lemurs-walkthrough/SKILL.md) · [Site](.agents/skills/lemurs-site/SKILL.md) |
| Write or edit | [Writing](.agents/skills/lemurs-writing/SKILL.md) · [Pull requests](.agents/skills/lemurs-pr/SKILL.md) |
