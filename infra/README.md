# Check the Lemurs repository settings

**TL;DR** Run `./infra/github.py` as a repository admin to compare GitHub with the settings in this directory.

## GitHub

Use Python 3.10 or newer and the GitHub CLI. Sign in with `gh auth login`.
The command checks the public repository ID, branch, merge settings, workflow
permissions and rulesets. It exits with an error if any managed setting differs.

| Command | Effect |
| --- | --- |
| `./check` | Check the local tree with the same command as CI |
| `./infra/github.py` | Read the live settings |
| `./infra/github.py --apply` | Apply the reviewed settings and read them back |

Run the last command only from a reviewed checkout of `main`. It updates
the named rulesets and leaves unrelated rulesets alone.

The [check workflow](../.github/workflows/check.yml) runs on pull requests
and pushes to `main`. Each change requires a passing check and a code owner
review. The designated owner can bypass review through a pull request.
The history and CI rules have no standing bypass.

## Publishing and deployment

Keep all build, release and deployment code in this public repository.
A clean clone must contain every script needed to reproduce a build.
Store credentials outside Git. Pull request checks must run without them.

There is no site or package to deploy yet. Add the release workflow with
the first publishable artifact. It must build from a reviewed commit, show
the exact files and destination before upload, then verify the published
files against that build. Document how to restore the previous release.
