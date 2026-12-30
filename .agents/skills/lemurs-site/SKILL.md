---
name: lemurs-site
description: "Plan or review Lemurs pages, connect evidence and interactive replays, and check a site release when one is requested."
---

# Lemurs site

Start with the [first-time reader review](references/interface-review.md).
Use [Lemurs writing](../lemurs-writing/SKILL.md) for titles, captions and
controls. Check any result against the [evidence standard](../lemurs-evidence/references/standards.md).

## Give each question a home

| Where | What belongs there |
| --- | --- |
| Home | What Lemurs does, a worked example and recent blog posts. |
| Blog | A human-written development log. Explain a decision or a discovery. |
| Games | Browse and filter games. Link to each game's best results by category, overview, credits, resources, recent runs and articles. |
| Guide | Teach a task from the first step to a result the reader can check. |
| Docs | Reference for Lean, Rust and tools. Connect declarations to examples, source, dependencies and the results that use them. |

Keep game-specific guides with that game's articles. A reader should be able
to try a move or inspect a proof where it comes up. Link to the exact frame,
rule or declaration. Offer a useful still and caption if interaction fails.
Give each timed improvement a [gain breakdown](../lemurs-walkthrough/references/gains.md).

## Keep the replay in sync

- Start paused. Let the reader play, change speed, step a frame, scrub in
  either direction and replay. Pause on the selected frame after a scrub.
  With reduced motion, jump directly there.
- Fetch the picture, input and watched values for the same frame. Test an
  empty pad, a one-frame press, the first frame and the last. Compare two
  runs on a common clock with a separate controller for each.
- Use a thin outline, four separate arrow keys and amber for held buttons.
  Keep Select and Start spelled out above their short buttons, left to right.
  Label the round buttons B and A.
- Use the [unit guide](../lemurs-writing/references/units.md) consistently.
  State which event determines a rank. Keep the recording cutoff in replay
  details. Separate time, score and model objectives.

## Check a release

For an authorized release follow the [repository policy](../../../infra/README.md#publishing-and-deployment).
Check the revision, intended destination, links, image rights, public files
and replay controls. Verify the actual deployed files and interactions on the
public domain. Distinguish a successful upload from a verified deployment.
If checks fail, compare the served revision before attempting another upload.
