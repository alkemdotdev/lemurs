---
name: lemurs-pr
description: "Draft, edit or review a Lemurs pull request title and body. Turn verified outcomes into a short overview, visual results, an explanation and numbered notes."
---

# Write a Lemurs pull request

Use the four plain section headings from the [template](../../../.github/pull_request_template.md) and
[two worked examples](../../../docs/contributing/pull-requests.md).
Keep emojis out of headings.
Apply [Lemurs writing](../lemurs-writing/SKILL.md), including its unit rules.
Drafting a PR does not grant permission to push, merge or publish.

## Find the change that matters

Read the base-to-head diff and the actual results. Ask what someone can do,
see or conclude now. Start the title with that change. Name the game and
move when relevant. For a tooling change, name the task it makes easier.

Check each claim against the diff and evidence. A reviewer can already read the code.
Cut the file list, commit diary and step-by-step retelling. Discuss structure
when it changes ownership, dependencies, correctness or how to use a library.

## Fill the four sections

1. **Overview.** Start with inline **TL;DR** and exactly one complete sentence.
   Follow with one or two plain bullets on benefits. Put a specific gain next
   to its baseline. Leave out implementation jargon and side issues.
2. **Results.** Show what happened. Compare like with like in a small table.
   Use a plot or annotated frame only when the evidence supports one.
   Two checkpoints can go in a table. For architecture, draw the boundary
   and show a change that crosses it. For copy,
   show the actual edit. A short example beats a decorative chart.
3. **Approach.** Explain the constraint, the decision it led to and any
   surprising lesson. Include a rejected alternative only when the reason
   affects this review.
4. **Details.** Use one numbered, closed `<details>` block per note. Refer
   to notes in order of first use with [linked superscripts and return links](../../../docs/contributing/pull-requests.md#link-a-note-in-a-github-conversation).
   Reuse the number and note for repeated citations. Give each mention a
   unique ID. Use `↩` for one return link or `↩ᵃ`, `↩ᵇ` for several, with
   descriptive accessible labels. Put each link at the end of its note.
   Put reproduction steps, raw output, longer qualifications and relevant
   sources here. Link a related PR or primary explanation where it helps.
   Keep a limitation that changes the headline visible with the result.

## Check the reader's view

- Read the title and opening alone. Can a teammate explain why this matters?
- Verify numbers from the original counts. Label examples, local comparisons,
  estimates and measured results. Never imply a skipped check passed.
- Use a public, revision-pinned image URL in a PR body. Give the image a
  description that includes the conclusion. Pair plots with exact values.
  Review narrow and wide views, light and dark backgrounds, and closed notes.
- Preview GitHub Markdown. Leave blank lines inside disclosures. Click each
  superscript and follow the return link. Use a unique prefix per comment. Remove placeholders and repeated copy.
  Keep private paths, raw dumps, credentials and unrelated logs out.
- Follow the repository's [review process](../../../CONTRIBUTING.md).
  If feedback changes the outcome, update the overview and the evidence together.
