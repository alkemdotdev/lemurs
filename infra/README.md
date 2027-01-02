# Check the Lemurs repository settings

**TL;DR** Run `./infra/github.py` as a repository admin to compare GitHub with the settings in this directory.

## GitHub

Use Python 3.10 or newer and the GitHub CLI. Sign in with `gh auth login`.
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

The [check workflow](../.github/workflows/check.yml) runs on pull requests
and pushes to `main`. Five jobs work side by side: files and media, Lean
proofs and games, Rust, the NES engines against Lean, and the measurements.
The `check` job passes only if all five did. Each change requires a passing check and a code owner
review. The designated owner can bypass review through a pull request.
The history and CI rules have no standing bypass.

## Publishing and deployment

Cloudflare Pages watches [the public repository](https://github.com/alkemdotdev/lemurs).
Every merge to `main` triggers a production build at <https://lemurs.alkem.dev/>.
Pull requests run the [repository checks](../.github/workflows/check.yml) and
[website tests](../.github/workflows/site.yml). They do not publish previews.

1. Require the `check` and `site` jobs before merging. The site job builds
   Astro, checks links and exercises the replay in desktop and mobile Chromium.
2. Cloudflare checks out the squash commit and runs a fresh build. It keeps
   serving the last successful deployment if that build fails.
3. Check the live revision with `node infra/pages.mjs`. For a browser check,
   follow the [site instructions](../site/README.md) at that revision.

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
