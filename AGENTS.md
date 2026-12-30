# Working in Lemurs

**TL;DR** Keep each game self-contained, make results reproducible and show readers how to check a claim.

## Make one change at a time

Work on a branch. Read the instructions from the repository root down to
the area you will change. Check those directories for local overrides.
Avoid scanning parent directories, home folders and build trees. Stage only
your changes. Preserve other contributors' work.

| Put this | Here |
| --- | --- |
| Shared math, search and verification | `Lemurs/Core/` |
| A device used by several platforms | `Lemurs/Hardware/<device>/` |
| Machine, controllers and emulator adapters | `Lemurs/<platform>/` |
| A game's models, hypotheses, solvers, graders, inputs, results, articles and art | `Lemurs/<platform>/Games/<game>/` |
| Lean definitions and Rust packages | Lean beside its owner, Rust in that area's `crates/<name>/` |
| Shared Rust libraries and the thin CLI | Root `crates/` |
| Editorial and design references, site, CI and publishing | `docs/`, `site/`, `.github/` and `infra/` respectively |

Add an area with real content, an owner and checks. A game can depend on
its platform and shared layers. Keep shared code independent of games and
games independent of each other. Prefer executable Lean definitions. Use
Rust where it helps and Python for occasional checks or scripts. Keep
interfaces typed. See the [architecture guide](docs/architecture.md).

## Share work safely

Use the [handoff guide](docs/contributing/agents.md#hand-off-work-across-models) for parallel work.
Give each worker a bounded task, owned files, input paths, acceptance test
and stopping condition. Use a suitable specialist when available. The lead
resolves conflicts and checks the combined result. Give each run a separate
`.local/` directory. Share immutable inputs. Avoid competing servers, report
writes and releases.

Run batches in code. Reuse builds only when inputs match. Give every cold
replay a fresh process and profile. Keep full logs private. Report counts,
digests, decisive failures and replay evidence at a decision, blocker or
completed batch.

## Check the claim

Start each new game, category or game research question with current online
research, even with a seed. Save a dated record of comparable runs, links,
exclusions and gaps. Reuse it only for that question and rule set.
Refresh before ranking or publishing. Offline work stays provisional.
Withhold record claims until you can check the sources.

Use the same [evidence standard](.agents/skills/lemurs-evidence/SKILL.md)
for search and independent review.

- Record the game SHA-256, input and emulator identity, hardware profile,
  legal start, controller rules, clock, exact finish and ranking rule.
- Have the grader drive a fresh emulator with the recorded inputs. Derive
  the result from the run. If a memory read replaces rendering, compare
  it with rendered frames just before, at and after the finish. Include a
  near miss. Reject ambiguous scores.
- Distinguish candidates, missed checkpoints, reproductions, ties and gains.
  Separate emulator timestamps, recording ends and ranked finishes. State
  exactly which model and assumptions a proof covers.
- Replay the accepted best in CI. Under unchanged rules, require a tie or
  improvement. Version changed rules and preserve prior evidence.

## Write for readers

Apply these rules to all project writing, including PRs, pages, guides,
captions and change summaries. Use STE80 in a natural voice. Write as if
you were handing someone the controller.

- Name the game and the specific character, stage, move or result in the
  title. For tools, name the task. Skip teasers and decorative labels.
- Open every README, article, page and report with a title and inline
  **TL;DR**. Every TL;DR must be **exactly one complete sentence**.
  Give the action and effect or the outcome and baseline. Move details down.
- Use short, active sentences. Explain necessary terms once. Keep official
  names, credit and any condition that affects the conclusion. Cut jargon,
  hype, filler, repeated conclusions and generic caveats.
- Prefer compact Markdown. Number inputs, list choices, compare runs in a
  table, plot trends and annotate verified game frames. Give each visual
  a short takeaway. Use normal body type. Omit drop caps and all-caps labels.
- Keep evidence close to the claim. Name both runs when reporting a gain.
  A checkpoint lead can disappear. Explain a cause only when a matched
  control supports it. State exactly what a proof covers.

### Example opening

**Switchback — Boost past all three hazards**

**TL;DR** Wait 1 racing tick before holding Right + A to save 71 racing ticks
compared with boosting immediately.

### Write units beside each value

Keep units in prose, table cells, axis marks, both ends of a range,
controls and tooltips. Distinguish a position (frame 12) from a duration
(12 frames). Keep input polls, video interrupts and game ticks distinct.

| Meaning | Write |
| --- | --- |
| Clock moment | `0:23.960`, `13:26.333`, `1:04:05.000` |
| Duration under 1s | `83ms` |
| Duration from 1s to under 1m | `2.067s faster` |
| Duration from 1m to under 1h | `1m2.067s` |
| Duration of 1h or more | `1h4m5.230s` |
| Other measurements | 8 input polls, 60 Hz, 32 px × 32 px, 400 points |

Attach time units directly to numbers. Subtract the original counts, use
the recorded rate and round once to the nearest millisecond before choosing
a format. Keep three decimal places on seconds. For a nonzero change below
display precision use `<1ms` and keep the native count. Never assume a rate.

## Send changes for review

Run `./check` and the relevant Lean, Rust, browser or replay checks. For a
local change, run that game's checks. For shared code, test every affected
game. Inspect the staged files and public output before any authorized
upload. Use a squash PR. Ask a core maintainer to review grading and
integration changes.

Follow the [PR template](.github/pull_request_template.md). Use plain
headings. Open Overview with a one-sentence **TL;DR** and one or two
bullets. Show actual outcomes in Results, explain the decision in Approach
and collect numbered, collapsed notes in Details. Several citations may
share a note. Give each a short return link.

## Code Review Rules

Flag changes that admit illegal inputs, compare incompatible clocks, lose
observable behavior, silently change the finish or overstate a proof. Give
the smallest failing case and point to the change responsible.
Keep commercial ROMs, ISOs, saves, memory dumps, credentials and personal
paths out of Git and public builds.

## Choose a task guide

[Edit guides in one place](docs/contributing/agents.md#change-a-guide).
Read the relevant guide on demand. If the tool has no skills menu, open
the linked Markdown. A guide never expands the user's authorization.

| Task | Guide |
| --- | --- |
| Research rivals, categories and existing routes | [Baseline](.agents/skills/lemurs-baseline/SKILL.md) |
| Check a replay, score or claim independently | [Evidence](.agents/skills/lemurs-evidence/SKILL.md) |
| Model devices, game logic and shortcuts | [Models](.agents/skills/lemurs-models/SKILL.md) |
| Search routes, branch states and budget work | [Search](.agents/skills/lemurs-search/SKILL.md) |
| Write titles, summaries, measurements and captions | [Writing](.agents/skills/lemurs-writing/SKILL.md) |
| Explain a trick or check an interactive page | [Site](.agents/skills/lemurs-site/SKILL.md) |
| Draft or review a pull request | [PR](.agents/skills/lemurs-pr/SKILL.md) |
