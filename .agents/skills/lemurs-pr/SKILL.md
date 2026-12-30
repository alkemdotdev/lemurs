---
name: lemurs-pr
description: "Draft or review a Lemurs pull request title, visual results and linked notes."
---

# Write a Lemurs pull request

Read the base-to-head diff and verified outcomes. Name the task or result
in the title. For a game, include the game and move. Explain what a reader
can do or conclude now. Skip the file list and commit diary. Discuss code
organization when it changes ownership, dependencies or how a library works.

## Use four plain headings

1. **Overview.** Open with inline **TL;DR** and exactly one complete
   sentence in plain language. Add one or two short bullets on benefits.
   Name the baseline beside a gain.
2. **Results.** Give the actual outcome first. Use a table for exact
   values, a chart for a trend or an annotated frame for a move. For
   architecture, draw the boundary and show what crosses it. Keep a
   limitation that changes the conclusion beside the result.
3. **Approach.** Explain the constraint, the decision it led to and what
   you learned. Mention a rejected alternative only when it affects review.
4. **Details.** Number notes by first use. Give each a collapsed disclosure.
   Put commands, logs, supporting qualifications, sources and related PRs here.

## Link the notes

Use a unique prefix per PR description or comment. GitHub prefixes rendered
IDs with `user-content-`. Keep that prefix in links only.

```md
Both runs use the same clock.<sup id="race-ref-1">[1](#user-content-race-note-1)</sup>

<details>
<summary>1. Check the clock</summary>
<a id="race-note-1"></a>

Count from race entry through the first finish step.

<a href="#user-content-race-ref-1" aria-label="Back to reference 1">↩</a>

</details>
```

Several claims can share a note. Give each mention its own ID, such as
`race-ref-1a` and `race-ref-1b`. Link both to the same note. End the note
with `↩ᵃ` and `↩ᵇ`, each with a descriptive label and its own destination.

## Before sharing

- Use direct titles, active voice and units with every measurement. A
  checkpoint lead of 24 racing ticks followed by a finish tie saves no time.
- Check the title and opening in isolation. Distinguish examples, estimates,
  verified results and skipped tests. Update the evidence when a claim changes.
- Use revision-pinned public images with alt text. Check the rendered Markdown
  at narrow and wide widths. Try each note and return link. Remove placeholders,
  private paths, raw dumps, credentials and unrelated output.
- Respect the user's scope. Drafting grants no permission to publish or merge.

See the [template](../../../.github/pull_request_template.md) and
[worked examples](../../../docs/contributing/pull-requests.md).
