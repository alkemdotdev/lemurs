# Write a Lemurs pull request

**TL;DR** Give reviewers the outcome first, show the evidence and save the steps to reproduce it for numbered notes.

Use the [template](../../.github/pull_request_template.md). A title like
“Switchback — Wait one tick before boosting” tells a reader what to try.
“Improve performance” leaves them guessing.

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

Use short superscripts such as `<sup>1</sup>` and a matching
`<summary>1. How to reproduce the comparison</summary>`. GitHub moves
[native footnotes](https://docs.github.com/en/get-started/writing-on-github/getting-started-with-writing-and-formatting-on-github/basic-writing-and-formatting-syntax#footnotes)
to the bottom. Manual numbers keep each note inside its
[collapsed section](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/organizing-information-with-collapsed-sections).

The two samples below illustrate PR descriptions. The timing sample uses a
worked example. The architecture sample describes a proposed testing policy.

## Switchback — Wait one tick before boosting

### Overview

**TL;DR** Waiting 1 racing tick before boosting saves 71 racing ticks over boosting immediately.

- You pass all three hazards without stopping.
- Only the first input changes.

### Results

![The delayed route finishes in 337 racing ticks and avoids all three striped stalls.](switchback.svg)

| First move | Stalls | Race time | Finish |
| --- | ---: | ---: | ---: |
| Boost immediately | 3 stalls | 408 racing ticks | frame 419 |
| Wait 1 racing tick | 0 stalls | 337 racing ticks | frame 348 |

Both trials start the race on the same frame.<sup>1</sup>

### Approach

The game checks where the glider lands. Waiting puts it at 159 progress
units just before the first hazard. The next boost lands at 161 progress
units and skips the hazard at 160 progress units.<sup>2</sup>

### Details

<details>
<summary>1. Repeat the inputs</summary>

Use 10 neutral frames, then press Start on frame 11. The race clock starts
on frame 12. Hold Right + A from frame 12 in the first run and from frame 13
in the second. Leave frame 12 neutral in the second run. Compare the first
frame in finish mode.

</details>

<details>
<summary>2. Check the saving</summary>

Each stall lasts 24 racing ticks. Avoiding three saves 72 racing ticks.
Subtract the 1 racing tick spent waiting. The result is 71 racing ticks.

</details>

## NES — Choose the games to test after a controller change

### Overview

**TL;DR** A route edit needs one game's checks, while a controller fix needs checks for every game that uses it.

- A route author can stay in one game folder.
- A platform maintainer can see which games a shared change affects.

### Results

![A route edit reaches Switchback alone. The dashed controller path also reaches other games using that controller.](ownership.svg)

A solid arrow follows a route change. Dashed arrows follow a shared
controller change. Both reach Switchback.<sup>1</sup>

### Approach

The path identifies the reviewer. Dependencies tell us which games to test.
A game can use the NES controller. Another game cannot import Switchback's
route. That keeps a route edit local.<sup>2</sup>

### Details

<details>
<summary>1. Exercise the boundary</summary>

Try a route edit and a controller edit separately. Add a second game
that uses the controller. Only the controller edit should select both games.
A forbidden game-to-game import must fail.

</details>

<details>
<summary>2. Read the ownership rules</summary>

See [where each change belongs](../../AGENTS.md#make-one-change-at-a-time)
and how [Cargo workspaces](https://doc.rust-lang.org/cargo/reference/workspaces.html)
group Rust packages. A shared workspace can still contain a separate crate for each game.

</details>
