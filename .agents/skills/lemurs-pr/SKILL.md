---
name: lemurs-pr
description: "Draw Ember-style figures and draft or review a Lemurs pull request with before and after evidence, visual checks, failure diagnoses and linked notes."
---

# Write a Lemurs pull request

Read the diff and the results. Lead with what someone can do or conclude.
Skip the file list and the commit diary. Discuss code organization when it
changes ownership, dependencies or how someone uses a library.

## Draw figures in the Ember style by default

Charts and diagrams in a pull request look like the site and like
bench-nesemu’s charts. Use [`infra/figures.py`](../../../infra/figures.py)
before you write the text. Redraw a plotting library’s default chart or a
figure from another project’s kit.

Choose a custom look when the user asks for one or the figure has a specific
reason, such as matching a screen it explains. Say why in one line.

![NES replay speed on three scenes, in the Ember style.](../../../docs/contributing/ember-bars.svg)

![Switchback, the first hazard, before and after waiting one racing tick.](../../../docs/contributing/ember-flow.svg)

Put measured data into a short script outside the repository and run it
from the root with `uv run --with "fonttools[woff]" --with pillow FILE`.

```python
import sys; sys.path.insert(0, "infra")
import figures

figures.bars("out/speed.svg", "Super Mario Bros. Any% replay time",
             "NTSC NES · Full video · Same movie",
             [("Any%", 8.725, 5.015)], unit="s", form="{:.3f}".format,
             names=("Lemurs native", "Lemurs event-driven"),
             setup="Apple M3 Max · Median of 4 runs · 6,056 frames")
```

| To show | Call |
| --- | --- |
| The same cases before and after | `bars` |
| Many programs or steps against one baseline | `ranking` |
| What happens step by step | `flow` |
| What happens on each cycle, dot or frame | `lanes` |
| A whole divided to scale | `parts` |
| Captures side by side, enlarged by a whole number | `pictures` |

| Color | Meaning |
| --- | --- |
| Ink `#30221f` | Before the change |
| Teal `#34565b` | After the change |
| Orange `#b46233` | Other programs |
| Brick tint | The step that fails or costs time |

Write the host, trials and frames in `setup`. For anything the kit cannot
draw, start from its `Sheet`, which draws the sleeve, paper and footer.
Keep a raw capture free of decoration. A short Mermaid graph can stay.

Check the draft while its figures are still local files. The check lists
custom looks and leaves the decision to you. Then open each figure.

```sh
python3 infra/figures.py check BODY.md
```

## Decide what belongs in the open

Use the four plain headings in the [template](../../../.github/pull_request_template.md).
Keep Overview short even when the rest of the PR needs depth.

1. **Overview.** Write exactly one complete sentence after **TL;DR** and one
   or two bullets on the benefit. Give each gain a baseline.
2. **Results.** Show the same case before and after. Include units, counts
   and denominators. Separate failures, skips and checks you did not run.
   Keep any limit that changes the conclusion next to the claim.
3. **Approach.** Explain each major failure. What should have happened?
   What did you see instead? Which trace, control or observation isolated
   the cause? What changed and which test would catch it again? Group
   cases by cause. Mark a hypothesis or an open question explicitly.
   For a new feature, walk through one concrete example and its boundary.
4. **Details.** Number collapsed notes by first use. Put reproduction steps,
   expected output, larger tables, short log excerpts, sources and related
   PRs here. Link to safe artifacts for bulk data. Keep raw dumps private.

### Pick visual evidence for the claim

Open each plot without the PR text. Require a visible title naming the test
and metric, plus a short subtitle giving the platform and relevant settings.
For a comparison, identify the baseline and units inside the figure. Use
plain descriptions such as “Super Mario Bros. Warpless replay time” and
“NTSC NES · Lemurs native · Full video”. Give each case its own plot.
Keep IDs, trial logs and commands in Details. Skip teaser questions.

- **Visual output.** Show before and after pictures at the same frame, input,
  crop and scale or the same viewport and state. When there is no earlier
  output, include a verified picture of the new result. Label what to inspect
  and how you captured it. For motion, show the decisive frames.
- **Timing, data flow or architecture.** Include a diagram in Approach.
  Mark the event, branch or boundary that explains the fix. A dependency
  chart alone cannot show that the screen drew correctly.
- **Performance.** Plot matched measurements and include the exact table.
  For replay work, include the speed timeline and a cost breakdown from
  `node infra/profile_charts.ts FILE DIR`. Identify slow ranges by picture,
  show repeated measurements and keep below-target trials visible.
  Distinguish startup, transfers, emulator work and judgment. Never treat
  a sampling percentage as a causal speedup. Link the raw aggregate data
  and explain how to rerun it. Keep private traces off GitHub.
  For a small wording change, a short diff can show the entire effect.

Use cleared captures or run the same renderer with a public synthetic
fixture. Label synthetic evidence. If you cannot show an image safely,
state the gap and give the local capture steps. Never substitute a mockup
for an observed result.

### Example diagnosis

A count like “7 more tests pass” leaves the failure unexplained. A reader
should be able to follow one case through the evidence.

> On the NES, two consecutive reads of audio status disagreed with the
> diagnostic. The first read acknowledged the interrupt. Our model also
> cleared bit 6 immediately. Starting one cycle later changed the expected
> second read, so we separated the interrupt line from the readable flag.
> The regression checks both starting phases.

```mermaid
flowchart TD
    A[First status read clears the interrupt] -->|Starts on get| B[Next read still sees bit 6]
    A -->|Starts on put| C[Next read sees bit 6 clear]
    B --> D[Third read sees bit 6 clear]
```

This example assumes a pending frame interrupt with no new request during
the reads. The words *get* and *put* name alternating CPU cycles.

## Example PR

This simulated comparison shows why the headline needs the finish time.
The route leads at the tunnel, but the player benefits from fewer inputs.

**Switchback — Finish with two fewer button presses**

### Overview

**TL;DR** The new Switchback route uses 2 fewer button presses and ties the earlier route at 408 racing ticks.

- The player can hold <kbd>Right</kbd> through the tunnel.
- The route reaches the tunnel 24 racing ticks earlier.<sup id="tunnel-ref-1a">[1](#user-content-tunnel-note-1)</sup>

### Results

| Measure | Earlier route | New route |
| --- | ---: | ---: |
| Tunnel entry | 180 racing ticks | 156 racing ticks |
| Finish | 408 racing ticks | 408 racing ticks |
| Button presses | 9 presses | 7 presses |

Both runs finish together. The measurements tell us the lead disappeared
after tunnel entry, but we don’t know exactly where.<sup id="tunnel-ref-1b">[1](#user-content-tunnel-note-1)</sup>

### Approach

We tried holding Right through the tunnel to avoid two extra taps.
Comparing the full runs caught a tie that a tunnel-only test would miss.

### Details

<details>
<summary>1. Check the last leg</summary>
<a id="tunnel-note-1"></a>

Count racing ticks from the same start. The new route spends 252 racing
ticks after tunnel entry. The earlier route spends 228 racing ticks.
That accounts for the 24 racing ticks lost on the last leg.

<a href="#user-content-tunnel-ref-1a" aria-label="Back to reference 1a" title="Back to reference 1a">↩ᵃ</a> <a href="#user-content-tunnel-ref-1b" aria-label="Back to reference 1b" title="Back to reference 1b">↩ᵇ</a>

</details>

## Choose GitHub formatting by question

**What changed?** Right-align measurements with `---:`. Label every value.
Write `<kbd>Right</kbd> + <kbd>A</kbd>` for a simultaneous press of
<kbd>Right</kbd> + <kbd>A</kbd>.

```md
| First input | Finish |
| --- | ---: |
| Boost immediately | 408 racing ticks |
| Wait 1 racing tick | 337 racing ticks |
```

**Where did the time go?** Pair the table with a chart when the shape of
the change matters. Here the stripes separate three stalls from movement.

![Waiting 1 racing tick avoids three stalls and saves 71 racing ticks.](../../../docs/contributing/switchback.svg)

For the PR body, use the public image URL pinned to the commit that
contains it. Use alt text that explains the result. Link the full capture
when showing a crop. Use lossless WebP for raster captures and SVG for vector
diagrams. Keep measured captures at native dimensions and compare decoded RGBA
digests, including invisible RGB and alpha, when converting them.
For media changes, run `cargo lemurs media stats --base origin/main`.
Distinguish the total size of tracked files from the bytes a browser loads.

**What depends on this change?** Draw the smallest useful diagram. Use a
fenced `mermaid` block for a short graph. Label the arrows so the diagram
makes sense in grayscale.

```mermaid
flowchart LR
    Route[Switchback route] -->|uses| Pad[NES controller]
    Game[Another NES game] -->|uses| Pad
```

**What should the reviewer notice?** For a small text change, show the
actual edit with a fenced `diff` block.

```diff
- The new route is faster.
+ The route leads by 24 racing ticks at the tunnel and ties at the finish.
```

Use a GitHub alert only when missing a condition would change the verdict.
Write `> [!IMPORTANT]` on its own line, followed by the quoted message.

> [!IMPORTANT]
> The two runs start on different frames. Align the clocks before claiming a saving.

## Link a claim to a note

Use a unique prefix per PR description or comment. GitHub prefixes rendered
IDs with `user-content-`. Keep that prefix in links only. Leave blank lines
around the note text so Markdown renders inside the disclosure.

```md
Both runs use the same clock.<sup id="race-ref-1">[1](#user-content-race-note-1)</sup>

<details>
<summary>1. Check the clock</summary>
<a id="race-note-1"></a>

Count from race entry through the first finish step.

<a href="#user-content-race-ref-1" aria-label="Back to reference 1">↩</a>

</details>
```

For repeated citations, keep the same number and destination. Give each
mention a unique ID and its own return link, as in the tunnel example.

## Before sharing

- Read the PR title and the changed headings without the surrounding
  paragraphs. Apply [Start with the answer](../../../AGENTS.md#start-with-the-answer).
- Run `python3 infra/figures.py check BODY.md`. Open every figure beside
  the [example](../../../docs/contributing/ember-bars.svg). Redraw a chart or
  diagram that looks different without a reason.
- Close all notes and hide the diff. Can you match each major change in
  Results to a diagnosis, fix and decisive check in Approach? Can you see
  every claimed visual change? Fill those gaps before requesting review.
- Verify the title, summary, values and credit. Mark simulations, estimates
  and skipped checks. Update the evidence when a claim changes.
- Preview the Markdown on narrow and wide screens. Check both themes, images,
  notes and return links. Remove placeholders, private data and unrelated logs.
- Drafting grants no permission to publish or merge.

See the [timing and architecture examples](../../../docs/contributing/pull-requests.md)
for two more complete PRs.
