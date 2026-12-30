# Contribute to Lemurs

**TL;DR** Make one change a reviewer can try, show what it achieves and explain how to check it.

## Start with one game

Work on a branch. Keep the model, experiments, results and articles for a
game in the same directory. Someone improving one route should be able to
stay there. The [ownership guide](AGENTS.md#make-one-change-at-a-time)
maps each kind of change to its home. Read the [architecture guide](docs/architecture.md)
when a change affects more than one game.

For example, a Switchback route belongs to Switchback. A correction to the
NES controller belongs to the platform. Test the other games that use it.
The public tree starts with contributor tools. These examples describe
where to add code as each game arrives.

## Give reviewers something to check

| Change | Useful evidence |
| --- | --- |
| Faster route | Same start, clock, category and finish for both inputs. Name the earlier run. |
| Grading rule | A pass, a near miss and the first event that distinguishes them. Ask a core maintainer to review it. |
| Machine model | A prediction, a comparison with an independent implementation and the scope of any proof. |
| Library boundary | An example consumer and a diagram of who depends on whom. |
| Guide or interface | A worked example, a screenshot or an interaction the reviewer can repeat. |

Read the [evidence standard](.agents/skills/lemurs-evidence/references/standards.md)
before claiming a result. Keep commercial game images, saves, raw memory,
private paths and credentials out of the PR. Use `.local/` for scratch work.

## Open a pull request

1. Stage the files you intend to share. Review `git diff --cached`.
2. Run `./check` with Git and Python 3.10 or newer. It checks tracked files
   and README summaries. Run the relevant experiment or test separately.
3. Give the PR a title that names the outcome. Use the
   [four-section template](.github/pull_request_template.md).
4. Show the result before explaining the approach. Link evidence in numbered
   notes. See the [timing and architecture examples](docs/contributing/pull-requests.md).

GitHub squashes each PR into one commit. Keep the title and body useful to
someone reading the history later. Leave the merge to the maintainer.

For writing and review, use the [examples](.agents/skills/lemurs-writing/references/examples.md),
[unit guide](.agents/skills/lemurs-writing/references/units.md) and
[task guides](AGENTS.md#choose-a-task-guide). You can read them without an agent.

## Use an agent

Open the checkout at its root. Use the [agent setup guide](docs/contributing/agents.md)
to check discovery, edit a skill or hand off a run. Change the source under
`.agents/skills/` and run `python3 infra/skills.py --write` after editing
a skill entry point. Keep generated changes in the same PR.
