---
name: lemurs-site
description: "Design interactive Lemurs pages, write game walkthroughs or review a site release."
---

# Explain a game through a replay

Follow [Start with the answer](../../../AGENTS.md#start-with-the-answer).
Give the reader a way to try the move or inspect the proof on the page.
Link the exact frame, rule or declaration.

Draw charts and diagrams in the [Ember style](../lemurs-pr/SKILL.md#draw-figures-in-the-ember-style-by-default)
by default.
Every plot needs its own visible title and subtitle, including mobile and
downloaded versions. Name the game or system and the metric. Give the
case, mode and baseline in plain language. Check the image without the
page copy. A tooltip or alt text alone cannot supply that context.

## Choose the page

| Page | Purpose |
| --- | --- |
| Home | Introduce Lemurs with a worked example and recent blog posts. |
| Blog | Publish a human-written account of a development decision or discovery. |
| Games | Filter games. Keep results by category, credits, resources, recent runs and articles with each game. |
| Guide | Teach one task from the first step to a checkable outcome. |
| Docs | Connect Lean, Rust and tool references to examples, proofs, callers and source. |

## Connect the platform, game and reference

Use the registered slugs directly. For example, link from `/games/` to
`/nes/`, then `/nes/games/kungfu/`. Hardware articles live at
`/nes/articles/<slug>/`. Keep game articles under the game.
Link to the actual definition with `/docs/lean/<module path>/#<qualified name>`.
Follow each link in the build to verify that it lands on the right source.
Regenerate the [compiler index](../../../infra/LeanIndex.lean) after changing Lean.

## Build a game overview

Use the [shared game layout](../../../site/README.md#add-a-game-page). Keep
the introduction to one sentence about the game. Lead with a table of
reported results by metric and version. Check [every source leader](../lemurs-baseline/SKILL.md)
before publishing. Link each row to the credited runs and the dated source
comparison. Distinguish the fastest report from the best replayed input.
Give each clock a plain label. Never promote an imported time by default.
Show article titles and recent results next. Write the article link once
in the ordered `[[articles]]` entries in `game.toml`. Set `site.category_order`
to the category keys in display order. Read the generated registry for IDs and names. The page and search add the game name. Omit sections
without data.

Give movement, level maps, enemy behavior and individual replays their
own articles. For example, link **Turn right for 2 frames to pass the knife
thrower** from Kung Fu. Show the turn and the blocked attempt at the same
frame in the replay.

## Explain the move

1. Number the setup, cue, inputs, hold lengths, release and recovery.
   Distinguish a cue visible in real time from one found by frame stepping.
2. Name the two recordings. Check the rules, start, clock, finish and
   eligible inputs. Show both elapsed counts at each measured checkpoint.
   Distinguish a local improvement from a record. Credit the people involved.
3. Show the cost of each leg separately from the lead so far. A lead of
   5 frames at the split and 3 frames at the finish means a loss of 2 frames
   on the final leg. Never add the leads. If only the finish is known, omit
   the splits. Attribute a gain to a move only when a control isolates it.

## Show Lean source directly

Open a Lean reference on the actual definitions and proofs. Show the
checked-in text in source order, including comments and imports. Keep it
readable without JavaScript. Link references to definitions and pin GitHub
links to the matching lines. Test that copying the source preserves every
line without adding gutter numbers. Put walkthroughs in the Guide.

## Show what a player could miss

- Keep the authorized original frame, game and core versions, inputs,
  clock, index convention and digest. Distinguish a memory event from
  its later appearance on screen. Keep private inputs out of public copy.
- For a one-off illustration or photo, use one lossy WebP at display size.
  List it in `artwork` under its credit in `media.toml`. A file placed
  in `site/public/` can go straight into Markdown or an `img` tag.
- For reusable art, keep a lossless master. Pass `{...artwork}` from
  `site/src/lib/artwork.ts` to Astro’s `Image` for responsive WebP at
  quality 85. Inspect the download and edges on phones and desktops.
  Use SVG for diagrams.
- Keep screenshots, measured frames and replay sheets lossless. Serve
  native pixels directly, outside the illustration pipeline. Compare
  decoded RGBA digests, including invisible RGB and alpha, when converting.
  Use `cargo lemurs media check` for sources and test the built images too.
  Check FLAC evidence against the original samples. Keep playback encodes
  and generated sizes out of Git.
- Mark the crop from the top left in native pixels. Enlarge by whole steps
  with nearest-neighbor sampling. Use removable guides and descriptive alt
  text. Keep the original colors. Label montages and reconstructions.
- To reveal hidden pixels, separate layers in the emulator or document
  a graphics-only change. Compare machine state through the replay. Recombine
  the layers and compare every pixel with the original before measuring.

## Keep the player in sync

Start paused. Play at a steady rate. Support speed changes, single steps,
replay and scrubbing in both directions. Pause on the selected frame.
Respect reduced motion. Fetch the frame, input and watched values together.
Test a one-frame press, an empty pad and both ends of the timeline.
Preserve the recorded inputs, frame mapping and timing when changing media.

Use an outline controller with four separate arrow keys, Select and Start,
then round B and A buttons. Fill held buttons with amber. Compare two runs
on one clock, each with its own controller.

## Review the page

Run the site’s dev server on loopback and share the tested HTTP URL.
Use the actual page for previews. Check the gameplay images in the built page.
Read the game links, search results, page titles and scene headings without
their descriptions. Check the wording again after switching scenes.

Open the direct link on mobile and desktop. Check the first screen, both
themes, fonts, keyboard focus, captions, image loading and overflow.
Test without color. Keep Ember styling off measured pixels. Provide a still
and a caption if interaction fails. Mark stale jobs and failed checks.
Try a second game before changing shared layouts.

For an authorized release, check the revision, destination, image rights,
public files and controls. Verify the served revision and interactions
after upload. Investigate a mismatch before uploading again.
