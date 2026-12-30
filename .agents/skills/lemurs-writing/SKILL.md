---
name: lemurs-writing
description: "Write, shorten or review Lemurs READMEs, articles, game pages, run reports, captions and chart labels. Apply STE80, check titles and TL;DRs, and standardize measurements."
---

# Lemurs writing

Write for someone who knows the game and has never seen our tools. Follow
the [project rules](../../../AGENTS.md#write-for-readers). Start with the
[worked examples](references/examples.md) when drafting a new format. For pull requests use
[lemurs-pr](../lemurs-pr/SKILL.md) for the four sections and numbered notes.

## Find the answer

1. Check the source. Which player, move, place and outcome can you name?
   For comparisons check both runs, the clock and the event. Use the
   [evidence standard](../lemurs-evidence/references/standards.md) for claims.
2. Read the proposed title in isolation, as a search result or browser tab.
   Keep the game's full name and the detail that distinguishes this page.
   For tools or general pages, name the tool and what the reader can do.
3. **Every TL;DR must be exactly one complete sentence. No exceptions.**
   Put **TL;DR** inline under the heading. Give the action and effect in a
   guide, the result and comparison in a study, or what failed and where
   in a test report. Move supporting details into the body or first visual.
   Skip extra summaries in sections, captions and controls.

## Show the change

| Reader's question | Best first explanation |
| --- | --- |
| What do I press? | Number the inputs. Give the cue, hold time and release. |
| Which route wins? | Compare the same checkpoints in a table. Separate the lead so far from the change on each leg. |
| Where does the lead change? | Plot the lead against the original clock. Label the turning point and provide the values. |
| Where do I land? | Enlarge a verified frame. Mark the target in native pixels and describe it in the caption. |
| What did we prove? | Name the model, assumption and bound. Link the theorem. |

Use the [unit guide](references/units.md) for text and components. Attach
time units in every context, including prose (“Hold A for 83ms” and
“2.067s faster”). Use a clock reading for a moment (“at 13:26.333”). For game
art, follow the [capture rules](../lemurs-walkthrough/SKILL.md). Put the
answer in text too. Keep the detailed method, credits and evidence one link
away. Preserve the steps needed to reproduce the result.

## Edit twice

- **Meaning.** Compare the draft with the source. Keep names, numbers,
  uncertainty and credit intact. A lead at a checkpoint can disappear.
  Say where you measured it. Give a cause only if the evidence supports it.
  State the scope once. “In our emulator replay” usually covers it. Drop
  the list of other machines you didn’t test.
- **Voice.** Read it aloud as if you were handing someone the controller.
  Use “hold Right” for an instruction and “Link opens the chest” for an
  observation. Break up sentences that carry several ideas. Vary the pace.
  Keep a precise game term when a simpler word would change its meaning.
  Remove hype, throat-clearing and warnings that add no information.

Reject a TL;DR that contains a fragment or more than one sentence. If it
feels crowded, cut a detail instead of joining sentences with punctuation.
Read only the title, TL;DR and first visual. Can someone name the game,
explain what changed and tell how you know? Cut any paragraph that repeats
what those three already show.

This adapts [STE80 Humanizer](https://github.com/Dodaios/ste80-humanizer)
and [Humanizer](https://github.com/blader/humanizer) for game writing.
Use the plain-language principles flexibly. Keep official names and exact
identifiers intact.
