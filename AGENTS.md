# Contributing to Lemurs

**TL;DR** Keep each game self-contained and give reviewers a way to reproduce every result.

## Make one change at a time

Run `./check` before opening a pull request. Describe what changed and how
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

## Write for readers

Give each README, article and report a direct title followed by **TL;DR**
and exactly one complete sentence. Name the game, stage or move when relevant.
Use short, active sentences. Use a table for comparisons and annotated emulator
captures for positions. Credit the people who found and verified the result.

Write `13:26.333` for a clock reading and `83ms`, `2.067s faster` or
`1m2.067s` for durations. Keep units beside numbers in tables and charts.
Compare the original counts before rounding the display.
