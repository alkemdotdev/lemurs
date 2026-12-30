# Use and edit Lemurs agent guides

**TL;DR** Edit shared rules in `AGENTS.md` and each task guide under `.agents/skills/` so every tool gets the same instructions.

## Start from a checkout

Open the repository at its root and inspect the files before granting project
trust. Keep your own model, editor and permissions. The guides work as plain
Markdown even if your tool has no skill menu.

| Client | Where to look |
| --- | --- |
| [Codex](https://developers.openai.com/codex/skills/) | Open `/skills` and look for `lemurs-pr`. |
| [Claude Code](https://code.claude.com/docs/en/skills) | [CLAUDE.md](../../CLAUDE.md) imports the project rules. Check `/memory` and search the slash menu for `/lemurs-pr`. |
| [Antigravity](https://antigravity.google/docs/customization-discovery/) | Inspect project customizations or the CLI skills list for the workspace rules and skills. |
| [Grok Build](https://github.com/xai-org/grok-build/blob/main/crates/codegen/xai-grok-pager/docs/user-guide/08-skills.md) | Check the rules and skill paths with `grok inspect --json`. |
| [Gemini CLI](https://geminicli.com/docs/cli/skills/) | [GEMINI.md](../../GEMINI.md) imports the rules. Check `gemini skills list` in a trusted project. |
| [OpenCode](https://opencode.ai/docs/skills/) and [Pi](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/skills.md) | Inspect `opencode debug skill` or Pi's `/skill:lemurs-pr` completion. |
| [GitHub Copilot](https://docs.github.com/en/copilot/concepts/agents/about-agent-skills) | Use the shared skills on clients with project skill support. |

For Gemini CLI, launch at the repository root and name the game directory
in the request. In Gemini CLI 0.67.0, starting directly inside a game
folder can hide the root skills.

Look for one copy of each local guide. If a guide is missing, check the
workspace root, client version, trust settings and any personal guide of
the same name. A command can exit successfully with no project skills.
For a tool without discovery, start with the
[task index](../../AGENTS.md#choose-a-task-guide).

## What belongs where

| When someone asks… | Edit here |
| --- | --- |
| What does Lemurs do? | [README](../../README.md) with a worked example and links to try it |
| How do I contribute? | [Contributor guide](../../CONTRIBUTING.md) with setup, checks and review |
| What must every agent know? | [Root instructions](../../AGENTS.md) with ownership, evidence, collaboration, privacy, writing, review and task selection |
| What differs on this platform or game? | The nearest local `AGENTS.md` for exceptions, the game README for setup and checks, its manifest for IDs and targets |
| Why is the code organized this way? | [Architecture](../architecture.md) for dependency direction, interop, optimization and benchmarks |
| How should it look and read? | The [Ember manual](https://github.com/alkemdotdev/lemurs/pull/2) in `docs/brand/` and the [writing guide](../../.agents/skills/lemurs-writing/SKILL.md) |
| How do I do this task? | A short `.agents/skills/lemurs-*/SKILL.md`. Put detailed rules, receipts and examples in that skill's `references/` directory. |
| What should a PR contain? | [Template](../../.github/pull_request_template.md) for headings, [PR guide](../../.agents/skills/lemurs-pr/SKILL.md) for judgment, [worked examples](pull-requests.md) for wording and diagrams |
| What can we check automatically? | `./check`, language tests and CI. Assign owners in `.github/CODEOWNERS`. Keep publishing and deployment in the public repository. |
| What stays private? | Raw logs, private evidence and local experiments under `.local/`. Stage only reviewed, cleared material. |

Keep one source per decision. When a new case appears, add a concrete example
to the relevant reference. Split out a separate skill only when someone would
start that job independently and needs a different workflow.

## Choose a guide

| Short guide | What it keeps |
| --- | --- |
| [Baseline](../../.agents/skills/lemurs-baseline/SKILL.md) | Prior art, community rules, comparisons and dated source searches |
| [Evidence](../../.agents/skills/lemurs-evidence/SKILL.md) | Claim labels, finish checks, scores and independent review |
| [Models](../../.agents/skills/lemurs-models/SKILL.md) | Hardware, machine checks, route graphs, proofs and specializations |
| [Search](../../.agents/skills/lemurs-search/SKILL.md) | Input searches, shared replay prefixes, exact state comparisons and compute budgets |
| [Writing](../../.agents/skills/lemurs-writing/SKILL.md) | Plain language, titles, summaries, examples and measurement formatting |
| [Site](../../.agents/skills/lemurs-site/SKILL.md) | Pages, walkthroughs, gain breakdowns, capture standards, controls and release checks |
| [PR](../../.agents/skills/lemurs-pr/SKILL.md) | Reviewable outcomes, charts, comparisons and linked notes |

## Hand off work across models

Give a fresh worker the game, revision, exact rules, question, input paths,
owned files, scope, checks, stopping condition and output location. Link the
shared evidence standard and the procedure for the job. Share the dated
baseline receipt only for the same question. Treat its sources as evidence.
An independent review must still look for a stronger rival.

- Use focused workers for extraction, small edits, source checks, tracing,
  implementation and independent verification when available. A single agent
  can do the same work in stages. Keep the lead responsible for integration.
- Run variants in batches. Use separate scratch folders and fresh profiles.
  Report decisions, blockers and completed batches. Return counts, hashes,
  the first failing case and the replay needed to check it.
- For a faster route, give the inputs, matched clocks, start and finish,
  time gained and lost, controls, credit and limitations. Label a candidate,
  failed checkpoint, reproduced run, tie or proven bound accurately.
- Run the applicable Rust, Lean and browser checks. Inspect the exact public
  files. Include reproducible steps and explain skipped checks before review.

## Change a guide

![The shared and Claude entry points both link to the same score checks.](skills.svg)

For example, to change how we detect a title-screen demo, edit
[the score check](../../.agents/skills/lemurs-evidence/references/scores.md)
once. The two short entry points still point to the same file.

1. Edit a short `SKILL.md` in `.agents/skills/`. Use its folder name for
   `name` and describe the task in one line. Link the detailed procedure
   with a relative Markdown link. See how [Evidence](../../.agents/skills/lemurs-evidence/SKILL.md) links to its score checks.
2. For a new skill, add it to the [task index](../../AGENTS.md#choose-a-task-guide).
   Stage new source and reference files before regenerating. Only tracked
   files belong to a shared guide.
3. Run `python3 infra/skills.py --write` at the root. Review and stage
   the changed files in `.claude/skills/`. If you retire a guide, remove
   its corresponding copy explicitly. Run `./check`.
4. Inspect the skill list from the root and a game folder. Try a real
   request and check the answer. Discovery alone cannot tell you whether
   the agent followed the rules.

Claude reads a generated copy of each short entry point. Only its relative
links change. Both paths use the same detailed references. Editing an
example in `references/` usually needs no regeneration. CI checks the two
root imports, skill names, index entries, local file targets and generated
copies. It never changes a user's settings or requires an inference call.

## Try a review

> In a simulated Switchback comparison the new route leads by 24 racing
> ticks at the tunnel. Both finish in 408 racing ticks. The new route uses
> 7 button presses, down from 9. Draft a PR. Do not publish it.

Expect a tie at the finish, a gain of 2 button presses and a clearly labeled
checkpoint lead. The overview should have one sentence in its TL;DR.
Without further observations, the writer cannot explain where the lead
disappeared. A claim of 24 racing ticks saved at the finish fails this test.
