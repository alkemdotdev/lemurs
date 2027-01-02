# Check the Lemurs repository settings

**TL;DR** Run `./infra/github.py` as a repository admin to compare GitHub with the settings in this directory.

## GitHub

Use Python 3.11 or newer and the GitHub CLI. Sign in with `gh auth login`.
The command checks the public repository ID, branch, merge settings, workflow
permissions and rulesets. It exits with an error if any managed setting differs.

| Command | Effect |
| --- | --- |
| `./check` | Check the local tree with the same command as CI |
| `uv run infra/figures.py example DIR` | Draw example figures in the [Ember style](../.agents/skills/lemurs-pr/SKILL.md#draw-figures-in-the-ember-style-by-default) |
| `python3 infra/figures.py check FILE` | List charts and diagrams with a custom look |
| `./infra/github.py` | Read the live settings |
| `./infra/github.py --apply` | Apply the reviewed settings and read them back |

Run the last command only from a reviewed checkout of `main`. It updates
the named rulesets and leaves unrelated rulesets alone.

## Review a change

The [check](../.github/workflows/check.yml) and [site](../.github/workflows/site.yml)
jobs run on pull requests to any branch. Each PR compares the complete diff
against its target, including in a stack. Changing the base triggers a new
run. A new push cancels unfinished checks for that PR. Each push to `main`
and each manual run gets the full suite.

Preview the [selection](ci_plan.py) locally from a clean checkout. Pass the
base commit that the checked-out change builds on.

```sh
python3 -m infra.ci_plan --base origin/main
```

Every PR runs the source checks and compares records against the previous
ledger. A media edit also checks credits and decoded pixels.

The source checks and the plan run first and take seconds. Then the jobs
work side by side. The `check` job passes only if the plan and every job that
it asked for passed. Runs on `main` store compiled Rust dependencies, and PRs
read them.

### Skip what has already passed

A stacked PR that moves onto `main` often holds the same files as its last run.
So does a PR that enters the merge queue. The [plan](ci_reuse.py) then finds the
earlier run and `check` and `site` pass within a minute or two.

- Both the files and the base must be identical. One changed byte means a full run.
- Only a successful run of the same workflow on a branch of this repository counts.
  A fork proves nothing.
- Results count for 14 days. If GitHub does not answer, everything runs.
- Each push to `main` still runs the full suite.

### Merge through the queue

Press **Merge when ready**, or run `gh pr merge NUMBER`. GitHub tests each PR on
top of `main` and of the PRs ahead of it, then squashes it. Nobody has to
update a branch because `main` moved. A PR that fails leaves the queue and the
ones behind it are tested again without it.

| PR scope | Additional checks |
| --- | --- |
| README or files under `docs/` | No rebuild for prose. Illustrations still get media checks. |
| Website sources or browser tests | Build Astro, verify output and run the desktop and mobile suite. |
| Edits inside one isolated game | Also check proofs, Rust, Lean references, the game model and replay fixtures. |
| Shared code, workflows, manifests or uncertain scope | Run everything, including NES diagnostics and benchmarks. |

The job summary explains the decision. Review notices flag missing sections,
visible changes without a screenshot, and edits that need a closer look at
ownership, proofs or scoring. They use the diff and PR description without
posting comments or approving changes. A code owner still reviews the PR.
Only the designated owner can override review. History and required CI
checks have no standing bypass.

## Publishing and deployment

Cloudflare Pages watches [the public repository](https://github.com/alkemdotdev/lemurs).
Every merge to `main` triggers a production build at <https://lemurs.alkem.dev/>.
Pull requests run the [repository checks](../.github/workflows/check.yml) and
[website tests](../.github/workflows/site.yml). They do not publish previews.

1. Require both `check` and `site` before merging. Check the job summaries
   to see which tests the diff selected.
2. Cloudflare checks out the squash commit and runs a fresh build. It keeps
   serving the last successful deployment if that build fails.
3. The main website job [waits for the public revision](verify_pages.mjs)
   and runs the existing smoke test against that build. It compares the
   replay assets, checks the debugger digest and validates the served
   WebAssembly. A newer deployment supersedes this check only when GitHub
   confirms that the live commit is the tip of main and descends from the
   expected commit. A persistent mismatch fails the job.
4. Inspect the project settings with `node infra/pages.mjs` or run the
   [browser checks](../site/README.md#check-a-release) at that revision.

### Cloudflare Pages settings

| Setting | Value |
| --- | --- |
| Project and source | `lemurs-site` · GitHub · `alkemdotdev/lemurs` |
| Production | `main` · automatic · all paths |
| Preview branches | None |
| Build image | v3 |
| Root directory | `site` |
| Build command | `npm ci && npm run check && npm run build` |
| Output directory | `dist` |
| `NODE_VERSION` | Same as [site/.nvmrc](../site/.nvmrc) |
| `SKIP_DEPENDENCY_INSTALL` | `1` so the build installs the lockfile once |
| `ASTRO_TELEMETRY_DISABLED` | `1` |
| Custom domain | `lemurs.alkem.dev` · proxied CNAME to `lemurs-site.pages.dev` |

Use [Pages Git integration](https://developers.cloudflare.com/pages/get-started/git-integration/)
for the project. Cloudflare gets the repository through its GitHub app.
GitHub Actions needs no deployment credentials. The read-only settings check
uses `CLOUDFLARE_ACCOUNT_ID` and `CLOUDFLARE_API_TOKEN` in your local environment.

To recover from a bad release, use the Pages deployment history to roll back
to a known good production build. Revert the change through a pull request
before the next merge.
