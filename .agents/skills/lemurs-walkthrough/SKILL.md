---
name: lemurs-walkthrough
description: "Write a Lemurs trick page, select real gameplay evidence, or explain a controller change with precise cues."
---

# Lemurs walkthroughs

Read the [shared evidence standard](../lemurs-evidence/references/standards.md) before evaluating any result.

For every timed speedup, produce the dedicated route and game breakdown in [references/gains.md](references/gains.md), including its matched measurements, losses, controls and approved visual evidence.

Follow [lemurs-writing](../lemurs-writing/SKILL.md). Name the game, relevant stage or character and move in the title. Give the move and its effect in exactly one sentence in the inline TL;DR. See the [Switchback example](../lemurs-writing/references/examples.md#short-guide).

- Pair the original and changed runs on the agreed clock. Name the earlier route, where the lead changed and how much survived to the finish. Identify a tie, failed attempt or checkpoint as such.
- Number the inputs. Give the setup, visual cue, hold lengths, failure sign and recovery. Distinguish frame stepping from a cue a player can use in real time.
- Explain why a move is easy to miss when the evidence shows it. Attribute author intent only with a primary source. Credit a single change with a saving only when a matched control isolates it.

Capture the same event for both runs using the approved replay. Identify which input can differ, along with the core, index convention, exact counters and screenshot hashes. Distinguish an internal state transition from a HUD that updates later. Use unmodified real stills only where authorized. Review crops, non-game content and metadata. Keep each approved frame with its source coordinates and digest. Add SVG markers in native pixel coordinates, descriptive alternative text and a toggle.

Show key moments in time order. Give each a short visible cue and a useful caption. Use a measured diagram where screenshots hide a subpixel, countdown, button overlap, route choice or offset. Check the geometry on a narrow screen. If the control fails, describe how it fails separately from any measured gain between complete runs.

Link to the actual recording and the exact predecessor. Exercise side selection,
keyboard input, captions, image loading, return links and mobile overflow.

## Show what a player could miss

1. Keep the complete unmodified capture. Mark the crop from the top left in
   native pixels. Enlarge by a whole factor with nearest-neighbor sampling.
2. For a hidden hazard, separate the sprite and track with emulator layer
   controls or a documented graphics-only change. Run the original inputs
   again. Compare the relevant machine state after each step.
3. Recombine the layers and compare every pixel with the original crop.
   If a pixel differs, investigate before using the diagram as evidence.
4. Keep overlays removable. Save paper texture and offset shadows for
   illustrations. Label a montage or reconstruction and measure only the
   unmodified capture.
