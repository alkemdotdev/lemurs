# Write a Lemurs pull request

**TL;DR** Give reviewers the outcome first, show the evidence and save the steps to reproduce it for numbered notes.

Use the [template](../../.github/pull_request_template.md). A title like
“Switchback — Wait one tick before boosting” tells a reader what to try.
“Improve performance” leaves them guessing. Keep section headings plain.

| Section | Include | Cut |
| --- | --- | --- |
| Overview | **TL;DR** and exactly one complete sentence, then one or two short bullets on what changes for people | Jargon and a list of files |
| Results | The actual outcome, a baseline, units and the smallest useful visual | Predictions presented as measurements |
| Approach | Why the change works and the decision worth reviewing | A tour of functions and commits |
| Details | Numbered, collapsed notes for checks, logs and further reading | Unrelated output and private paths |

For a speedup, give the same workload and clock for both runs. Put the
exact values beside the chart. For architecture, label the arrows and
show a real consequence of the boundary. For a small fix, a before-and-after
example can be enough. Preserve any limitation that changes the conclusion
beside the result.

## Link a note in a GitHub conversation

Give each PR description or comment its own short prefix, such as `boost`.
Give each note a number in order of first use. Put its destination
inside the closed note so following the link can open it.

```md
Both runs use the same clock.<sup id="boost-ref-1">[1](#user-content-boost-note-1)</sup>

<details>
<summary>1. Check the clock</summary>
<a id="boost-note-1"></a>

Count from race entry through the first finish step.

<a href="#user-content-boost-ref-1" aria-label="Back to reference 1" title="Back to reference 1">↩</a>

</details>
```

Use a single `↩` for the return link. If two claims use the same evidence,
repeat the superscript number and link both to the same note. Give each
mention a unique ID, such as `boost-ref-1a` and `boost-ref-1b`. End the
note with `↩ᵃ` and `↩ᵇ`, each linked to its own mention. Keep the full
destination in the accessible label and tooltip. See note 1 in the
Switchback example below.

GitHub prefixes rendered IDs with `user-content-`. Use that prefix in
the link, leaving it off the ID. Check both directions on the rendered
PR. In a later comment, pick a fresh prefix to avoid duplicate targets.

GitHub moves [native footnotes](https://docs.github.com/en/get-started/writing-on-github/getting-started-with-writing-and-formatting-on-github/basic-writing-and-formatting-syntax#footnotes)
to the end. The [collapsed notes](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/organizing-information-with-collapsed-sections)
in this format stay under Details.

These sample PRs show how to present two kinds of evidence. The first uses
the Switchback example from the [style manual](https://github.com/alkemdotdev/lemurs/pull/2).
It illustrates a comparison, without making a new record claim. The second
describes a proposed testing policy.

## Switchback — Wait one tick before boosting

### Overview

**TL;DR** Waiting 1 racing tick before boosting saves 71 racing ticks over boosting immediately.

- You pass all three hazards without stopping.
- Only the first input changes.<sup id="boost-ref-1a">[1](#user-content-boost-note-1)</sup>

### Results

![The delayed route finishes in 337 racing ticks and avoids all three striped stalls.](switchback.svg)

| First move | Stalls | Race time | Finish |
| --- | ---: | ---: | ---: |
| Boost immediately | 3 stalls | 408 racing ticks | frame 419 |
| Wait 1 racing tick | 0 stalls | 337 racing ticks | frame 348 |

Both trials start the race on the same frame.<sup id="boost-ref-1b">[1](#user-content-boost-note-1)</sup>

### Approach

The game checks where the glider lands. Waiting puts it at 159 progress
units just before the first hazard. The next boost lands at 161 progress
units and skips the hazard at 160 progress units.<sup id="boost-ref-2">[2](#user-content-boost-note-2)</sup>

### Details

<details>
<summary>1. Repeat the inputs</summary>
<a id="boost-note-1"></a>

Use 10 neutral frames, then press Start on frame 11. The race clock starts
on frame 12. Hold Right + A from frame 12 in the first run and from frame 13
in the second. Leave frame 12 neutral in the second run. Compare the first
frame in finish mode.

<a href="#user-content-boost-ref-1a" aria-label="Back to reference 1a" title="Back to reference 1a">↩ᵃ</a> <a href="#user-content-boost-ref-1b" aria-label="Back to reference 1b" title="Back to reference 1b">↩ᵇ</a>

</details>

<details>
<summary>2. Check the saving</summary>
<a id="boost-note-2"></a>

Each stall lasts 24 racing ticks. Avoiding three saves 72 racing ticks.
Subtract the 1 racing tick spent waiting. The result is 71 racing ticks.

<a href="#user-content-boost-ref-2" aria-label="Back to reference 2" title="Back to reference 2">↩</a>

</details>

## NES — Choose the games to test after a controller change

### Overview

**TL;DR** A route edit needs one game's checks, while a controller fix needs checks for every game that uses it.

- A route author can stay in one game folder.
- A platform maintainer can see which games a shared change affects.

### Results

![A route edit reaches Switchback alone. The dashed controller path also reaches other games using that controller.](ownership.svg)

A solid arrow follows a route change. Dashed arrows follow a shared
controller change. Both reach Switchback.<sup id="nes-ref-1">[1](#user-content-nes-note-1)</sup>

### Approach

The path identifies the reviewer. Dependencies tell us which games to test.
A game can use the NES controller. Another game cannot import Switchback's
route. That keeps a route edit local.<sup id="nes-ref-2">[2](#user-content-nes-note-2)</sup>

### Details

<details>
<summary>1. Exercise the boundary</summary>
<a id="nes-note-1"></a>

Try a route edit and a controller edit separately. Add a second game
that uses the controller. Only the controller edit should select both games.
A forbidden game-to-game import must fail.

<a href="#user-content-nes-ref-1" aria-label="Back to reference 1" title="Back to reference 1">↩</a>

</details>

<details>
<summary>2. Read the ownership rules</summary>
<a id="nes-note-2"></a>

See [where each change belongs](../../AGENTS.md#make-one-change-at-a-time)
and how [Cargo workspaces](https://doc.rust-lang.org/cargo/reference/workspaces.html)
group Rust packages. A shared workspace can still contain a separate crate for each game.

<a href="#user-content-nes-ref-2" aria-label="Back to reference 2" title="Back to reference 2">↩</a>

</details>
