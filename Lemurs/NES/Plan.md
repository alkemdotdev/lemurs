# Model the NES for Super Mario Bros.

**TL;DR** Start with the exact World cartridge and compare the machine one event at a time before using it to judge a run.

## What counts as support?

These milestones describe work to verify. A passing component test covers
only the cases or theorem stated in that test. Each row can land separately.

| Area | First check | What still has to agree |
| --- | --- | --- |
| Cartridge | Match the full image, program and graphics digests | Board wiring, mirroring and reset state |
| CPU | Check documented instructions against synthetic examples | Cycle order, bus accesses, interrupt edges and undocumented operations |
| Bus and input | Check RAM aliases, NROM offsets and serial reads | Open bus, DMA interactions and exact controller polls |
| Picture processor | Compare scanline events and register reads | Scroll state, sprites, palette, vblank, NMI and native output pixels |
| Audio and DMA | Compare timers and memory transfers | CPU stalls, interrupt behavior and audio samples |
| Whole machine | Boot the same revision twice from cold starts | Match independent traces and hardware observations under a named timing profile |
| Game | Reproduce the first controllable movement in World 1-1 | Match checkpoints and the exact category finish with near misses |

## How to check a mismatch

1. Fix the cartridge, machine revision, region, input schedule and starting state.
2. Use short, original test programs for public tests. Keep commercial images
   local. Record the first disagreement by cycle, address, value and operation.
3. Compare state and rendered evidence just before, at and after the event.
   Keep the failing case when correcting the model.
4. Record exactly which states, inputs and observations a proof covers.
   Keep emulator agreement and physical hardware evidence separate.

## When a faster implementation can replace the model

Start with executable Lean transitions. A headless runner can omit a pixel
buffer only after showing that the omitted values cannot change any future
read, interrupt, input, score or finish event in scope. Keep the original
path outside the proved conditions. Check each lane of a parallel Rust
implementation against independent runs. See the [shared design](../../docs/architecture.md).

## When a time can enter the game page

- Define the start, legal inputs, finish event, clock and ranking rule in a
  versioned grader. Keep the legality checks specific to the category.
- Replay from a fresh emulator. Require the old best to tie or improve
  under unchanged rules. Keep earlier evidence when rules change.
- Publish credit, a one-sentence summary and the controller trace with a
  scrubbable replay. Link the exact frame, observation and proof. A memory
  shortcut needs a demonstrated match to the event it replaces.
