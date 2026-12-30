# Get a pull request merged in Lemurs

**TL;DR** A pull request to `main` needs a passing `check`, resolved review threads and approval from a code owner.

## Who approves the change?

[CODEOWNERS](.github/CODEOWNERS) on `main` determines who can approve
the files you changed. **@cadebrown currently owns every path.** GitHub
requests a review from the owner once your PR is ready.

| Scope | Who should review it |
| --- | --- |
| One game | The owner of that game’s directory |
| Shared hardware or platform code | The owner of the shared code, with results for affected games |
| Grading rules, shared tooling or integration | A core maintainer, plus the affected owner when different |

A maintainer can delegate a directory by adding a more specific entry to
`CODEOWNERS`. GitHub uses the version on `main`, so a PR that changes
ownership still needs the current owner's review.

For a grading change, ask the game owner and a core maintainer to review
when those roles differ. GitHub currently enforces one code owner approval.

## Submit your change

1. Work on a branch in the repo or your fork. Keep the scope small
   enough to review and merge as one commit.
2. Stage only what you intend to share. Review `git diff --cached` and run
   `./check` with Git and Python 3.10 or newer. Run the tests for the
   affected area and include the result. Keep private inputs, saves,
   memory dumps, credentials and personal paths out of the PR.
3. Commit the change. Push your branch and open a PR against `alkemdotdev/lemurs:main`.
   Use the [PR template](.github/pull_request_template.md). Explain the
   outcome, show the evidence and give reviewers a way to reproduce it.
   For a [game result](.agents/skills/lemurs-evidence/SKILL.md), name the
   baseline, rules, clock and finish. For a grader, include a near miss.
4. Mark the PR ready for review. Answer feedback in the original thread.
   If you disagree, explain which evidence or trade-off supports your choice.

## What can block a merge?

| GitHub shows | What to do |
| --- | --- |
| Branch behind `main` | Update your branch from `main` and let the checks run again. |
| Required `check` pending or failing | Open the job under **Checks**. Reproduce the failing step locally and push the fix. |
| Unresolved conversation | Address the concern and confirm the thread is resolved. A reply alone leaves it open. |
| Review required | Check the requested owner. New changes can dismiss an earlier approval. Request another review after the last edit. |

A maintainer squash-merges the PR. The title and body become the commit
message, so update them when the result changes. Leave `main` history intact.

Only the designated owner can bypass review through a PR. The
[repository rules](infra/README.md#github) still require the check and
protect `main` from deletion and force pushes.

See the [worked PRs](docs/contributing/pull-requests.md) for examples or
the [agent guide](docs/contributing/agents.md) for repository instructions.
