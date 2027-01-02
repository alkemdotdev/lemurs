# Run the Lemurs website

**TL;DR** Use the Node version in `.nvmrc` and run `npm ci` and `npm run dev` from this directory.

Astro builds a static site. Keep the pages and shared components here.
Put game articles and replay evidence [beside their game](../Lemurs/NES/Games/Switchback/).
Only named frame sheets and the public trace go into the replay download.

| Task | Command |
| --- | --- |
| Edit pages | `npm run dev` |
| Check types | `npm run check` |
| Build the release | `npm run build` |
| Install the browser once | `npx playwright install chromium` |
| Test the build with Chromium | `npm test` |

Tests serve the build on the loopback interface. Set `LEMURS_TEST_PORT` if port 4321
is busy.

- [Read the style guide](../docs/brand/README.md) or open `/style/` locally.
- [Check automatic deployment](../infra/README.md#publishing-and-deployment).

## Publish a platform and its hardware articles

Each platform can add a `[site]` section to `platform.toml` with a one-sentence
`summary` and an ordered list of `articles` by slug. Write each article in
`articles/<slug>.astro` with a title and summary. The optional `Hardware.astro`
component can show an interactive diagram. See [the NES](../Lemurs/NES/Hardware.astro).

Use `/nes/` for the console, `/nes/articles/mmc2/` for the bank-switching
experiment and `/nes/games/kungfu/` for the game. Keep the platform slug out of
the shared route names. Cloudflare redirects older `/games/nes/…` and
`/nes/<game>/` links.

## Update the command line and Rust reference

At `/docs/cli/` choose a game or filter by command and flag. The check,
grade and replay builders use the workspace registry. Their URLs preserve
public choices, including category and engine. Substitute your own paths
for `ROM` and `MOVIE` in your shell. The browser never executes the command.

After editing a parser, give each new command a working example in
[`examples.json`](src/lib/cli/examples.json). Each `run` supplies only the
arguments after the command name. List plain arguments separated by spaces.
Use `$ROM`, `$MOVIE` or `$IMAGE` for a local file. From the checkout root:

```sh
LEMURS_UPDATE_CLI=1 cargo test --locked --workspace --bin lemurs --bin bench-nesemu --bin difftest cli_reference
cargo test --locked --workspace --bin lemurs --bin bench-nesemu --bin difftest cli_reference
```

The [exporter](../infra/cli_reference.rs) reads Clap's command tree, checks
the example arguments and writes the three JSON files under `site/src/lib/cli/`.
Commit those files with parser changes. Without the update flag the tests
reject stale commands. Download the public catalog at
[`/docs/cli/commands.json`](https://lemurs.alkem.dev/docs/cli/commands.json).
Each example has an argument array and a copyable command. Use the array
when scripting with a process API.

The [Rust generator](scripts/rust-api.ts) reads Cargo metadata and builds
documentation with the pinned stable toolchain during the normal site build.
It checks the public item list and emits an ignored local index. The website
shows workspace libraries, their methods and links to the source revision.
Dependency pages, private items and repeated automatic trait sections stay
out of the index. See [the Rust API](https://lemurs.alkem.dev/docs/rust/api/)
and [the JSON index](https://lemurs.alkem.dev/docs/rust/api/index.json).

The publishing host needs no Lean installation. Rustdoc uses the same
generated kernels as the browser. The documentation flag applies only to
the cargo doc subprocess. CI checks those kernels against the Lean generator.
Test a compiler upgrade with `npm run build` followed by
`npm test -- tests/cli-docs.spec.ts tests/rust-api.spec.ts tests/links.spec.ts`
from this directory.

## Update the Lean reference

From the repository root, run these commands after changing Lean.

```sh
lake env lean --run infra/LeanIndex.lean > .lake/lean-index.json
mv .lake/lean-index.json site/src/lib/lean-index.json
```

The index covers `Lemurs.lean`, the modules under `Lemurs/` and the Lean
benchmarks. CI regenerates it. Astro reads the exact source at build time
and uses the compiler's source locations for definition links. The
**Used by** list reports source references, not all the logical dependencies
of a proof. The compiler and private game inputs stay off the website.

## Add a game page

Register the game in its [platform manifest](../Lemurs/NES/platform.toml).
The platform and game keys set the URL. For example, `nes` and `smb1` give
[Super Mario Bros.](../Lemurs/NES/Games/SMB1/game.toml) the address
`/nes/games/smb1/`. The game directory stays at `/games/`. Cloudflare Pages
[redirects old NES links](public/_redirects) to `/nes/` and keeps the
remaining path and query string. Local Astro previews use the new paths.

Keep the title, rules, credits and articles in the game directory.
The site generates its registry from the manifests before each
`npm run dev`, `npm run check` and `npm run build`. Restart the dev server
after changing a manifest.

| File | What it supplies |
| --- | --- |
| `game.toml` | Title, summary, publisher, year, categories, article index, credits and links |
| `cover.astro` | Optional illustration for the game and directory |
| `articles/<slug>.astro` | Article body and exported one-sentence `summary` for the page and search |
| `runs.json` | Optional dated snapshot of individual recordings with credits and sources |

Use `page = "overview"` under `[site]` to build a game page. Set
`category_order` to list each category key once in display order.
Without it, the site sorts by key. A game with a custom route can use
`page = "custom"`. A game with a dedicated proof page can point there
directly, as [Dash](../Lemurs/Toy/Games/Dash/game.toml) does.

For a TAS walkthrough use `<game>-tas-<category>-<time>` as the article
slug, for example `kungfu-tas-gamea-3m29s372ms`. Use one short, unique
category label per game. Here `gamea` names the existing `game-a` category.
Keep the grader key unchanged. Use the recorded time with three digits for
milliseconds. Link the dated blog entry to the same article and keep the
URL when a faster run appears.

List articles in reading order. Use the filename without its extension as
the slug. [State the action or finding](../AGENTS.md#start-with-the-answer)
in the link. For example, [Kung Fu](../Lemurs/NES/Games/KungFu/game.toml)
links to [this article](../Lemurs/NES/Games/KungFu/articles/bonus.astro)
with the following entry.

```toml
[[articles]]
slug = "bonus"
display_name = "One late step costs 11 frames on floor 3"
```

The heading, browser title and search result add “Kung Fu — ” automatically.
Export a separate `title` only if the page needs different wording.
Use `legacy_frame_article` under `[site]` only when moving a comparison with
existing frame URLs.

For a new leaderboard, [survey the sources](../.agents/skills/lemurs-baseline/SKILL.md)
first. Keep the [dated comparison](../Lemurs/NES/Games/SMB1/Baseline.md)
and [run data](../Lemurs/NES/Games/SMB1/runs.json) with the game.

- Use the category key as each run’s `metric` in `runs.json`. Record integer
  frames and milliseconds. Use `movieFrames` and `movieMs` for a recording
  or `elapsedFrames` and `elapsedMs` for a timed interval. Use `clock = "elapsed"`
  to count both endpoint frames or `clock = "edges"` to subtract the start
  picture from the stop picture as in [Kung Fu](../Lemurs/NES/Games/KungFu/).
  If the exit follows the final input, record how many additional pictures
  ran with both controllers released in `replay.neutralFrames`. Only an
  edge clock accepts this continuation. For a count, also supply `value`
  and an `evidence` link.
- Put each distinct recording in `runs` once. Use the source date, author,
  URL and either a replay receipt or a reason why it remains unverified.
  Reference the best report and strongest available input from each source
  by ID in `sources[].leaders`. Mark historical exceptions with
  `excluded: true` and explain why. Never drop a candidate silently.
- The build ranks the reviewed contenders for each metric. It requires
  matching repeat finishes and a category review across at least two hosts to promote
  a starting input. The host check only catches single-site imports.
  Reviewers still check coverage, duplicates and independence. CI validates
  the saved observations without fetching movies or running commercial games.

Run `npm run build` and `npm test -- tests/smb1 tests/records` to check the
example. The build reads checked-in data without fetching external records.

## Check the NES measurement guide

Open [the guide](src/pages/guide/nes-measurements/index.astro) at
`/guide/nes-measurements/`. Astro assembles the [original Latch cartridge](../Lemurs/NES/Instruments/Latch/)
with the pinned WebAssembly versions of ca65 and ld65. The build checks
its SHA-256 against the record schema before it writes the download.
No local ROM or system assembler is needed.

Open [the TetaNES record](../Lemurs/NES/Instruments/Latch/tetanes.json)
with **Open saved JSON**. The page should mark POST, LATE and CROSS in
the Lean column. Download the JSON and reopen it to repeat the comparison.
The page keeps the data in the tab. The [desktop and mobile tests](tests/nes-measurements.spec.ts)
repeat this workflow offline and check that invalid files leave the form intact.

## Check a release

`npm run build` checks only the finished `dist/` tree for hidden files, links,
unexpected file types, iNES headers and common local paths. A save copied
from `public/` fails the build. The original Latch cartridge needs both its
exact route and its [reviewed SHA-256](scripts/public-output.ts). Review new
formats and cartridge revisions here. The check cannot identify arbitrary
private data inside an allowed format.

After deployment, build the same revision locally and run
`node scripts/smoke.ts https://lemurs.alkem.dev`. This optional check compares
the Switchback trace, a frame sheet and the Latch download with the local bytes.

Rust can generate a different debugger filename on another build host. The build
writes `nes-debugger.json` with the Git revision, module name and SHA-256.
The smoke check requires the deployed revision to match the checkout, then checks
the served module against that deployment’s digest and validates the WebAssembly.
This detects stale or incomplete delivery. It does not establish identical output
across compilers or verify the emulator’s behavior. Run the browser tests with
`LEMURS_TEST_ORIGIN=https://lemurs.alkem.dev npm test -- tests/nes.spec.ts`.

## Step through the NES demo

Open [the debugger](src/pages/docs/nes.astro) at `/docs/nes/`.
The site builds the Rust worker for development, type checks and release.
See the [engine guide](../Lemurs/NES/crates/debugger/README.md) for
the pinned Rust and WebAssembly tools.

1. Start with [Sunset flight](src/scripts/nes/demo.ts), an original
   cartridge generated in the browser. It pauses at frame 8.
2. Choose RAM. Watch `$0001`, name it Ship X, then press <kbd>Enter</kbd>
   to focus the display.
3. Hold Right, press <kbd>.</kbd> once and release Right. The ship moves
   from 120 px to 121 px. Filter for increased values to find the byte.
4. Press <kbd>,</kbd> to return to frame 8. Press <kbd>.</kbd> with no
   new input to repeat the move. Rewind again and choose Release all
   before stepping to keep the ship at 120 px.

Use the arrow keys to move, <kbd>Z</kbd> for B, <kbd>X</kbd> for A
and <kbd>S</kbd> for Select. Focus the display and press <kbd>Enter</kbd>
for Start. Keyboard navigation leaves the recording intact.
Adding a watch focuses the display so the next arrow key controls the ship.

RAM searches show the frame and CPU cycle count for each column. The
previous and saved copies stay fixed while Live follows each instruction.
A breakpoint can stop twice in the same frame at different CPU cycles.

Each frame uses one input byte per port. Seeking restores a checkpoint
and replays inputs without stopping at breakpoints. A change to either
port replaces the recording from the first different frame. Reset
starts a new recording. Closing the page drops the timeline and watches.

Open ROM accepts a local iNES or NES 2.0 file. Uncheck **Remember on this
device** for one-time use. Otherwise the debugger saves one image and
its SHA-256 in the site's IndexedDB storage after a successful load.
Choose **Open saved** to verify and reopen it or **Forget** to delete
the saved copy. The ROM never goes to a server. A fresh worker checks
a new ROM before replacing the active session.

Run `npm run build` and `npm test -- 'tests/nes'` to check both Chromium
viewports. The tests compare frame 8 with the native 256 px × 240 px
[still](public/sunset.webp) and verify the changed pixels on frame 9.

## Replay both NES controllers

Open [Super Mario Bros. replay](https://lemurs.alkem.dev/nes/games/smb1/replay/?run=elian&frame=3426).
The selected public FM2 comes from the pinned source in the game’s catalog.
The browser checks its SHA-256. You can also open a local FM2. Frame numbers
count from 1, including the neutral setup row.

- Scrub, step or play without a cartridge. The highlighted column gives
  the current buttons. Both controllers change together on row 3,426.
- Open your own World cartridge for video. The browser verifies it locally
  and runs the event-driven Rust engine in a worker with sound off. Remembering
  a ROM uses the same slot as the NES debugger.
- Check Victory on row 3,430. The recording ends on row 4,090. With both
  pads released, the closing prompt appears on row 4,159. The extra pictures
  confirm the ending and never extend the score.
- Use **Link to frame** for a reviewed input. An unlisted local movie has no
  share link, published time or victory markers.

Games opt in with a game-owned [replay component](../Lemurs/NES/Games/SMB1/replay.astro).
Use the [WASM interface](../Lemurs/NES/crates/debugger/) for playback.
Keep the cartridge, raw inputs and machine snapshots out of the public build.
