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

The Astro site publishes to the existing Cloudflare Pages project `lemurs` on
production branch `main`. Its canonical address is <https://lemurs.alkem.dev/>;
<https://lemurs.pages.dev/> serves the same production release.

From a clean checkout of a verified commit, install the pinned dependencies and
build the site. For the initial release this can be the verified pull request
commit; later releases normally use `main`. Inspect the plan before uploading:

```sh
cd site
npm ci
npm run build
node scripts/release.mjs
```

The plan lists the revision, project, every file and its size. To publish that
build, supply `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` through the
environment and run `node scripts/release.mjs --deploy`. Keep credentials out of
Git. The command requires a clean checkout and sends the commit identity to
Cloudflare. It does not build: rebuild after changing the checkout.

Verify the upload against the same build at both production addresses:

```sh
node scripts/release.mjs --verify https://lemurs.alkem.dev
node scripts/release.mjs --verify https://lemurs.pages.dev
```

Verification compares each asset and page byte for byte, checks index redirects
and checks the 404 response. To roll back, check out the previous verified
commit in a clean checkout, install its pinned dependencies, rebuild, inspect the
plan, deploy and verify both addresses with the same commands.
