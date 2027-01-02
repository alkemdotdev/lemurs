# Working in Lemurs

**TL;DR** Keep each game self-contained, make results reproducible and show readers how to check a claim.

**Drawing a chart or diagram?** Use `infra/figures.py` and the
[Ember style](#draw-figures-in-the-ember-style-by-default) by default, also in
pull requests.

## Engineering priorities

Put correctness, readability and ease of debugging first. Use names that
explain the domain and make each step easy to inspect. On failure, report
where the first difference occurred, what you expected and what you saw.
Keep a small example that reproduces it.

Tune performance after measuring a bottleneck. Keep the readable reference,
the checks and the useful error messages. Verify that faster code preserves
the results and behavior the caller relies on.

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

Name shared Rust packages `lemurs-<purpose>` and platform packages
`lemurs-<platform>-<purpose>`, such as `lemurs-nes-cpucheck`. Keep
the directory name short when the path already identifies the platform.

For custom grammars, prefer typed Chumsky parsers and Ariadne diagnostics
that point to the offending text. Both are workspace dependencies. Opt in
from crates that use them. Keep standard formats on established decoders.

## Run a game locally

Use Git, Rust with rustup, and Lean with [elan](https://lean-lang.org/install/).
The checkout selects stable Rust and the Lean version in `lean-toolchain`.
The first build downloads dependencies. Dash uses no game image.

```console
$ cargo lemurs list
nes/kungfu
nes/punchout
nes/smb1
nes/switchback
toy/dash
$ cd Lemurs/Toy/Games/Dash
$ cargo lemurs check
toy/dash: 2 cases passed
```

You can also run `cargo lemurs check toy/dash` from the root. The alias
builds the local CLI from the current checkout. To use `lemurs` directly,
run `cargo install --locked --path crates/lemurs-cli` from the root.
Reinstall after changing the CLI, or use the alias to pick up each edit.

**Optional direnv setup.** Run `cargo build -p lemurs-cli`, review
[the example](.envrc.example) and copy it to `.envrc` if you have no local
one. Run `direnv allow` to opt in. It appends the debug directory to your
existing path. Use `command -v lemurs` to see which binary wins.

List each Rust package explicitly in the root `Cargo.toml`. Adding a package
changes the workspace and needs integration review. Core admits platforms in `Lemurs/platforms.toml`. Each platform admits
games by slug in its `platform.toml`. Keep titles, commands, categories,
grader bindings and article links in the game’s `game.toml`. Store individual
runs in `runs.json`. Use `cargo lemurs list --json` for the resolved registry.
See [the registration rules](docs/architecture.md#register-a-game).

Use the [model guide](.agents/skills/lemurs-models/SKILL.md) to register a
Lean executable, check the proof and measure a trace.

Run `cargo lemurs check nes/smb1` to inspect the World 1-1 observations
without a cartridge. For a local replay, see the [game guide](Lemurs/NES/Games/SMB1/LeanReplay.md).
For a [reviewed NTSC recording](Lemurs/NES/Games/SMB1/Baseline.md), use
`cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE"`.
Grade an unlisted FM2 with
`cargo lemurs grade nes/smb1 --rom "$SMB1_ROM" --input "$MOVIE" --category any`.
Choose `any`, `warps` or `warpless`. Review the route before adding a result.
Keep the source row, Lean picture, ranked count and later visual confirmation
distinct. The game owns its replay target. The platform chooses the reference engine.

## Profile and debug a replay

List canonical IDs and aliases with `cargo lemurs engines nes`. Keep Lean as
the default. Use `--engine rust --compare-with lean` to compare each requested
observation before accepting a score. For supported NTSC NROM recordings, add
`--engine native` for throughput or `--engine compare` to identify the
first different picture. For the experimental
event-driven engine, use `--engine compare-event-driven` to check the same
input against Lean before measuring it with `--engine event-driven`. A RAM-only judge can request `--headless`.
Keep video side effects and any pixels the finish rule needs.

1. Pin the cartridge, movie, clock, startup profile, output mode and
   revision. Check both engines on the same input before reporting speed.
   After changing output selection, test returning to full video.
2. Capture a new `--profile FILE` and run
   `node infra/profile_charts.ts FILE OUTPUT_DIRECTORY`. Use the timeline
   to locate a slow range. Sample the worker there. Separate engine
   execution, transfer, judging and process startup where measurable.
3. Alternate variants on the same machine. Reject any state, timing or
   pixel difference before comparing speed. Report all trials, medians,
   units, host load and the command. Separate single-replay speed from
   aggregate throughput. A sample share includes blocked time.
4. Put a measured chart and the exact table in the PR. Link the
   [profiling guide](benchmarks/replay/). Show gameplay where it explains
   a result. Keep private recordings and raw traces local.

### Compare NES emulators

Run the [same cartridge and output](benchmarks/nesemu/) on every eligible
engine. Use the TetaNES median for that exact scene and output as 1.00×.
Report the frame count, trials, host, spread and the reason for each
missing time. Give every engine a visible row in the site, exported chart
and comparison table. Write the reason in the row when no time is available.
A disabled display does not establish state-only execution.
Check that the engine really skipped the requested output.

Keep the active sound test and silent controls. Report an explicit failed
check separately from a timeout, a missing observation or a blocked test.
Retain the original core and cartridge for public scores. Use a separate
build to test a fix, and explain what observation changed.

Use [separate patched builds](benchmarks/nesemu/patched/) for outputs the
pinned cores cannot produce. Keep the stock timings and verdicts intact.
Check each modified core against its pinned source before timing it.
Run `cargo lemurs bench-nesemu --patched-bin` with the modified workers
and a fresh TetaNES baseline. Report which outputs the patches cover and
any excluded hardware features.

## Check CPU and console changes

Use the [shared Lean CPU](Lemurs/Hardware/MOS6502/README.md) as the executable
reference. Keep the NMOS and NES profiles explicit. Document any choice
that varies by chip. Preserve dummy reads, repeated writes and their order.

- Run `cargo lemurs difftest smoke` and the [seeded comparison](Lemurs/Hardware/MOS6502/Tests/README.md).
  Run the pinned full vectors for instruction or bus changes.
- Record the profile, clock, selected fields, seed, initial state and first
  disagreement. A match covers only the observations checked. Save a failing
  prefix before changing the model or a reference.
- Keep exact reference behavior separate from performance shortcuts. Prove
  equivalence for the declared observations and legal states before enabling
  one. Distinguish emulator evidence, physical captures and Lean proofs.

Use the [NTSC console](Lemurs/NES/Console.md) as the NES execution reference.
Run `lake build Lemurs.NES.ConsoleTests` for changes that cross device boundaries.
Preserve each CPU access, including DMA stalls. Document chip differences
and startup phase. Never select hardware behavior by game, test or hash.

Run both [public diagnostic groups](Lemurs/NES/Diagnostics.md) for console changes.
Use `python3 infra/nes_diagnostics.py --fetch` and repeat with `--group sprites`.
Run the [AccuracyCoin cartridge](Lemurs/NES/Accuracy.md) from power-on.
Report failed, missing, skipped, timed-out and blocked cases separately.
Never count them as passes.

Describe a cartridge board [once in Lean](Lemurs/NES/Boards/README.md). Take
its expected values from the documentation. Run its family tests, the board
fuzzer and the [public board tests](Lemurs/NES/Boards/Tests.md). Before you
change a shared rule, [compare your own images](Lemurs/NES/crates/compat/README.md)
with other emulators. Keep those results local, because they name your files.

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

### Seed every game and category

1. Define the revision, region, legal inputs, allowed techniques, clock,
   finish and ranking rule. Repeat the search for each category. A supplied
   movie or a prior result is one lead.
2. Search every relevant source. Check TASVideos publications, submissions,
   UserFiles and forums, toolAssisted.run, Speedrun.com, Runs.TAS.Bot,
   game-specific boards and wikis, emulator and solver repositories, runner
   sites, videos, regional communities and recent work in progress. Follow
   citations, search native titles and challenge the leading time by name,
   frame count and technique. Record any gap or blocked source.
3. In the game directory, save a dated source table with each source's
   strongest match per category, direct evidence, clock and eligibility.
   Record no matches, private leads, rejections and duplicate uploads.
   Refresh before ranking or publishing. Keep offline work provisional.
4. Verify every source leader. Check the original inputs, then replay each
   distinct eligible recording twice from a fresh start. Compare the exact
   finish and route against independent evidence. Document failures and
   inaccessible inputs alongside faster reports.
5. Start search from the best verified input under those rules. Keep ties.
   If none qualifies, leave the seed unset. Show a faster reported run
   separately. An archive import or a private report alone cannot seed a
   search. Reserve world-record claims for the governing board and clock.

Use the [baseline guide](.agents/skills/lemurs-baseline/SKILL.md) for the
source checklist and the Super Mario Bros. example.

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

## Organize game pages

Lead with one sentence about the whole game. Show records by metric and
version, then article links and a short table of recent results. Derive
both tables from the same run data. Keep credits and sources with each run.
Put physics, world maps, enemies and individual replays in separate articles.

For previews, run the site’s dev server on loopback. Check the page and
share its HTTP link. Skip standalone
HTML files unless the user requests an export.

## Keep media reproducible

- For a one-off illustration, photo or decorative image, commit a single
  lossy WebP. Start at quality 85 and check it at display size. Put
  `artwork = ["photo.webp"]` with its credit, origin and rights in
  `media.toml`. No second master or pixel digest is needed.
- Keep editable sources for reusable artwork and diagrams. Generate
  responsive illustrations from a lossless master. Keep typed data and
  its generator together.
- Use SVG for vector art and diagrams. Keep screenshots, replay sheets and
  any image used to measure a result as lossless WebP.
- Keep measured captures at native dimensions. Check a digest of the native
  decoded RGBA bytes, including RGB under zero alpha, before and after a
  conversion. Preserve the controller inputs, clock, frame mapping and timing.
  Enlarge pixel evidence only by integer factors with nearest-neighbor sampling.
  Serve the original bytes when readers need to inspect individual pixels.
- Keep original PCM audio as FLAC, with sample rate and channel layout. Opus
  may be a listening derivative. Keep exact video captures as FFV1 in Matroska
  with their native pixel format and time base. MP4 with H.264 and AAC is a
  playback derivative. Retain irreplaceable originals and verify timing and color.
- Keep licensed WOFF2 fonts local with their version and license. Record media
  credits, sources and rights in the owner’s `media.toml`. Preserve the original
  file and its source history when a conversion drops embedded credentials.
  Store small assets in Git. For large recordings, commit a
  manifest with a content-addressed object key, SHA-256, size, rights, media
  properties and retrieval instructions. Checks must not require credentials.
  Keep commercial ROMs, private inputs and local paths out of Git.
- Use `cargo lemurs media check`, `stats`, `inspect <file>` and `compare <a> <b>`
  to review media. Add `--base origin/main` to `media check` to compare
  same-stem PNG conversions and catch relabeled evidence.
  `cargo lemurs media optimize <input> <output.webp>` is opt-in
  and writes a new path. Compare decoded pixels before accepting its output.
  See the [media guide](docs/media.md) for a complete entry and checks.

## Lemurs Writing Guide

Use simple active language. Imagine handing the reader a controller.
Keep official names and exact identifiers. Explain a necessary term once
and use it consistently.

- Lead with what the reader can do or what happened. Cut the setup if it
  only announces what the next sentence will say.
- Give each sentence one main idea. Name who does what. Use a direct verb
  like “press A” or “the timer stops.” Vary sentence length and read it aloud.
- Put the cue before the action. “When the gate opens, hold Right for 3 frames.”
  Give actions in play order. Say which buttons to hold together.
- Replace praise and vague comparisons with something the reader can check.
  “Both runs finish on frame 348. The new route uses 2 fewer inputs.”
- Preserve the writer’s voice, exact quotes, credit, numbers and uncertainty.
  If you only know when the lead disappeared, leave the cause open.
- State the rule or finding where the reader needs it. Use links for evidence
  and further reading. Make the steps clear without opening another page.

### Start with the answer

- State the action or finding in the title. Use the same rule for article
  links, section headings, replay scenes, captions and PR titles. Give the
  answer when you know it. Skip teasers and rhetorical questions.
- Name the game in a standalone title. In context, keep the useful part.
  Say which move, opponent or event matters. Use a number when it changes
  what the reader should do or believe. Keep the scope of the evidence.
- Identify runs by the move, category, time or credited runner. Keep
  internal IDs in data and stable anchors. Read each link as a first-time
  visitor who has never seen the experiment logs.
- Keep names and navigation short. A game page can be “Kung Fu” and a
  chapter button can be “Mr. X”. A tool page should name the task.
- The homepage should explain what Lemurs is in ordinary language. Skip
  the summary label on the cover.
- Put **TL;DR** inline below the title of each README, article, guide and
  report. Write exactly one complete sentence. Include the action and effect
  or the outcome and baseline. Move secondary details into the body.
- Use the reading face and normal paragraph size. Skip decorative labels,
  all-caps annotations and drop caps.

### Draw figures in the Ember style by default

**This covers every chart and diagram you show**, in pull requests, reports,
articles and CI output. Draw them with [`infra/figures.py`](infra/figures.py).
It puts the title on a dark sleeve with five stripes, the data on warm paper
and the host in a dark footer.

![NES replay speed on three scenes. The title sits on a dark sleeve with five stripes, ink bars show the native engine and teal bars the event-driven engine.](docs/contributing/ember-bars.svg)

- Use ink for the state before a change and teal for the state after it.
  Orange marks other programs. Titles use Fraunces and text uses Chivo.
- Pick another look when someone asks for it or the figure has a specific
  reason, and say why in one line. A plotting library’s defaults or another
  project’s kit are no reason. Raw captures and short Mermaid graphs can stay.
- Run `python3 infra/figures.py check BODY.md` on the draft. It lists each
  figure with a custom look. Then open each figure. The
  [PR guide](.agents/skills/lemurs-pr/SKILL.md#draw-figures-in-the-ember-style-by-default)
  lists the kinds of figures and a short script.

### Make every plot stand on its own

Put a visible title and subtitle **inside every plot**, including exported
images, CI charts and PR attachments. Name the subject and the measurement
in the title. Use the subtitle for the context that changes how to read it.
Write directly. Skip hooks, rhetorical questions and unexplained IDs.

| Title | Subtitle |
| --- | --- |
| Super Mario Bros. Warpless replay time | NTSC NES · Lemurs native · Full video |
| NES emulator speed · Scrolling with 64 sprites | NTSC · TetaNES 1.0.0 = 1.00× |

For speed ratios, label the baseline and its value on the plot. Compare
the same case and output mode. Give different cases their own plots.
Keep units on the axes or values. Put setup steps and raw timings below
the chart. Open each image by itself before sharing it. A reader should
know what ran, what you measured and what the comparison means.

### Choose the explanation

| Reader's question | Show |
| --- | --- |
| What do I press? | Numbered inputs with a cue, hold time and release. |
| Which route wins? | A table comparing the same checkpoints and finish. |
| Where did the lead change? | A plot on the original clock and a table of values. |
| Where do I land? | An enlarged verified frame with a marker in native pixels. |
| What did we prove? | The model, assumptions, bound and linked theorem. |

### Edit twice

1. Check the source, names, numbers, credit and scope. Name the baseline.
   A lead at a checkpoint can disappear. Claim a cause only when a matched
   control supports it. Keep qualifications that change the conclusion.
2. Read the links and headings alone, including those shown only after
   an interaction. Can a newcomer tell what to try or what happened?
   Then read each heading with its summary and first visual. Cut repeated
   claims. Keep the instructions needed to repeat the result.

### Writing examples

These are editable writing samples. The counts illustrate how to report a
comparison. Before publishing a result, link the runs, rule set and evidence.

### Titles that work outside the site

| Too vague | Specific |
| --- | --- |
| Can you finish sooner by starting slower? | Switchback — Boost past all three hazards |
| Which frame of the kick counts? | Kung Fu — Press B on frame 12,959 to beat Mr. X |
| Inside the first clear | Kung Fu — Beat all five bosses in Game A |
| A faster climb | Super Mario 64 — Take the Wall route through the Fire Sea |
| The missing bit | The Legend of Zelda: Ocarina of Time — Link gets the Kokiri Sword in Kokiri Forest |
| Under the hood | Lemurs replay viewer — Step through controller inputs |

### Short guide

#### Switchback — Boost past all three hazards

**TL;DR** Wait 1 racing tick before holding Right + A to save 71 racing ticks
compared with boosting immediately.

| Boost timing | Stalls | Finish |
| --- | ---: | ---: |
| Boost now | 3 stalls | 408 racing ticks |
| Wait 1 racing tick | 0 stalls | 337 racing ticks |

Watch the first hazard. You move from 159 progress units to 161 progress
units. The game checks only where you land, so you skip the hazard at
160 progress units.

[See the same comparison in a pull request](docs/contributing/pull-requests.md#switchback--wait-one-tick-before-boosting)

#### Why the comparison matters

The same finish saves **71 racing ticks** against an immediate boost and
**335 racing ticks** against the unboosted run.
Name the other run in the sentence that gives the saving.

### Figure caption

**Switchback, frame 92.** The glider hides 5 red pixels of the first hazard.
Hide the glider layer to see both red crosses.

Compare each layer with the original capture. Put the crop and coordinates
in the figure details. Measure the original pixels even when readers zoom in.

### Checkpoint comparison

#### Super Mario 64 — The Fire Sea climb in the 16-star route

**TL;DR** In this example, the Wall route reaches the second arena 112 video
interrupts (VI) before the reference route.

| Checkpoint | Reference route | Wall route | Wall route lead |
| --- | ---: | ---: | ---: |
| Enter Fire Sea | 38,838 VI | 38,838 VI | Tied |
| Enter the second arena | 40,214 VI | 40,102 VI | 112 VI |

At the example rate of 60 Hz, the Wall route reaches the second arena **1.867s earlier**.

This is a lead at a checkpoint. The finish could still change.

### Keep the one limit that matters

#### The Legend of Zelda: Ocarina of Time — Link gets the Kokiri Sword in Kokiri Forest

**TL;DR** In this example, Link gets the sword in room 2 on both runs with the original inputs.

| On the way to the chest | Inventory at graphics task 7,400 |
| --- | --- |
| Original inputs | Link has the sword. |
| Remove A from 8 input polls near the chest | Link has no sword. |

The example leaves one question open. Does Link keep the sword after reloading a save?

### Small edits

| Draft | Edit |
| --- | --- |
| A delay in boost activation is required for hazard avoidance. | Wait 1 racing tick before you boost. |
| The two routes diverge significantly. | At the second arena, the Wall route leads by 112 VI. |
| It is worth noting that limitations may apply. | We didn’t test whether the sword survives a reload. |
| Lean proves this is the fastest possible run. | In the Switchback model, Lean proves that a fresh race takes at least 337 racing ticks. |

### Units and measurements

Choose the unit from the recorded event. Keep it through the entire
comparison. Write it beside **each** value, even when the heading names it.
Attach time units to their numbers in prose, tables, charts, controls and
tooltips. For counts, use a full term in prose. Define a compact form
nearby if space is tight. Keep the same form across a series.

| Quantity | In a sentence | In a small space |
| --- | --- | --- |
| Elapsed emulator frames | 12 frames | 12f |
| A particular frame | frame 12 | frame 12 |
| Video interrupts | 112 video interrupts (VI) | 112 VI |
| Controller reads | 8 input polls | 8 input polls |
| Graphics work | 6,976 graphics tasks | 6,976 graphics tasks |
| Game clock | 337 racing ticks | 337 ticks |
| Machine clock | 30 CPU cycles or 50 Dolphin ticks | 30 CPU cycles or 50 Dolphin ticks |
| Moment on a replay clock | at 13:26.333 | 13:26.333 |
| Short wait | Wait 83ms. | 83ms |
| Duration | for 23.960s | 23.960s |
| Time saved | 2.067s faster | Saved 2.067s |
| Clock frequency | 60 Hz | 60 Hz |
| Playback rate | 30 frames/s | 30 frames/s |
| Image size in native pixels | 256 pixels × 240 pixels | 256 px × 240 px |
| Magnification | 8× | 8× |
| In-game distance | 160 progress units | 160 progress units |
| Score or inventory | 400 points or 3 rupees | 400 points or 3 rupees |
| Memory size | 2,048 bytes | 2,048 bytes |

### When or how long?

- **When?** Use a clock reading for a playhead, checkpoint or finish time.
  Write `0:23.960`, `13:26.333` or `1:04:05.000`. Keep the minutes field
  even in the first minute. Add hours when needed.
- **How long?** Use the same spelling everywhere. Write “Hold A for 83ms”
  or “The new route is 2.067s faster.” Leave no space between the number
  and its unit or between parts of a duration.

Choose the format after rounding the total once to the nearest millisecond.

| Duration | Examples |
| --- | --- |
| Under 1s | `0ms`, `83ms`, `999ms` |
| From 1s to under 1m | `1.000s`, `2.067s`, `59.999s` |
| From 1m to under 1h | `1m0.000s`, `1m2.067s`, `13m28.400s` |
| At least 1h | `1h0m0.000s`, `1h4m5.230s` |

In the Super Mario 64 example, the Wall route recording ends at **13:26.333**.
The reference recording ends at **13:28.400**. The Wall route recording is
**2.067s shorter**. Only matching finish events establish a time saving.

### What the number means

- **Counts.** Use a singular noun for 1. Group thousands with commas. For
  a range write “from 3 frames to 5 frames”. A position can use its unit
  first, as in “racing tick 80”. State the origin when it matters. A capture
  at index 0 after the first step shows 1 elapsed frame.
- **Clocks.** Keep integer counts and the recorded rate. Check start, end
  and counting rules before subtracting. Calculate the difference first.
  Round once to the nearest millisecond. Show three decimal places on
  seconds. Never assume 60 Hz or convert an unknown rate. If a nonzero
  difference rounds to zero, show the native count when available. Use
  `<1ms` for the time label. Preserve the source's timestamp when quoting it.
- **Changes.** Show direction in words, such as “Saved 12f”, “Lost 3f” or
  “Gained 400 points”. A tie reads “Tied”. Name the event for a checkpoint
  lead. Reserve a finish claim for comparable completed runs.
- **Images.** Give both dimensions and both coordinates units. For example,
  crop 32 px × 32 px at x = 152 px, y = 168 px from the top left.
  Separate game coordinates, native pixels and CSS pixels.
- **Identifiers.** Keep names, versions, addresses, source IDs and raw
  values intact. In “room 2”, “6943M” and “`$0200`”, the number identifies
  something. It measures nothing.

### Use the same formatter across the site

Give the formatter the recorded count and its unit. Keep comparisons in
the model. Give labels, SVGs, tooltips and accessible text the same spelling.
An HTML `<data>` element can retain the exact value and source unit. Keep
the visible unit when the text is copied or printed.

| Input | Visible result |
| --- | --- |
| 337 racing ticks | 337 racing ticks |
| 81 centiseconds | 810ms |
| 2,067 milliseconds | 2.067s |
| 59,999.6 milliseconds | 1m0.000s |
| 112 video interrupts at an unknown rate | 112 VI |

When adding a unit, test zero, singular, plural, rounding boundaries and a
change small enough to display as `<1ms`.

## Send changes for review

Run `./check` and the relevant Lean, Rust, browser or replay checks. For a
local change, run that game's checks. For shared code, test every affected
game. Inspect the staged files and public output before any authorized
upload. Use a squash PR. Ask a core maintainer to review grading and
integration changes.

Follow the [PR template](.github/pull_request_template.md). Use four plain
headings. Keep the opening short. Give each major failure enough space to
explain the fix without opening the diff.

- **Overview.** Write exactly one sentence after **TL;DR**, then one or
  two bullets about what readers can do or learn.
- **Results.** Compare the same case before and after. Give exact values,
  units, remaining failures and limits that change the conclusion.
  For visual changes, show matching before and after pictures. For new
  output, show a verified example. Label what to inspect. Draw charts and
  diagrams in the [Ember style](#draw-figures-in-the-ember-style-by-default).
- **Approach.** For each major failure, show what went wrong, the observation
  that explained it, the fix and the check that distinguishes old from new.
  Group cases with a shared cause. Draw the timing, data flow or dependency
  that explains the change. Leave an unknown cause open.
- **Details.** Put commands, longer output, sources and extra cases in
  numbered, collapsed notes. Several claims can link to one note. Give each
  mention a short return link.

Check the rendered PR with the notes closed. A reviewer should see what
failed, why the change helps and how to tell it worked. Use the
[PR guide](.agents/skills/lemurs-pr/SKILL.md) for examples.

## Code Review Rules

Flag changes that admit illegal inputs, compare incompatible clocks, lose
observable behavior, silently change the finish or overstate a proof. Give
the smallest failing case and point to the change responsible. Ask for the
reason when a chart or diagram leaves the Ember style without giving one.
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
| Explain a trick or check an interactive page | [Site](.agents/skills/lemurs-site/SKILL.md) |
| Draw a figure, or draft and review a pull request | [PR](.agents/skills/lemurs-pr/SKILL.md) |
