---
name: lemurs-search
description: Design and run a Lemurs speed or route search, optimize input windows, or report a negative result.
---

# Search for an improvement

- Run [the online baseline search](../lemurs-baseline/SKILL.md) or use its
  current receipt for the same investigation. Start with the strongest
  compatible baseline and a precise hypothesis.
- Identify the last shared prefix, controllable window, post-window invariants
  and actual scoring event. Search at the same horizon, allowing legal inputs
  through completion and additional setup.
- Specify actions, lag, opposing directions, resets and ports. Rank by the
  agreed event or score, never a proxy cutoff.
- Put emulator loops in code.

- Prioritize mechanisms that change a required event. Generate routes from the
  model, then test local edits in an emulator.
- Preserve diverse states near a gate. Exhaust small windows and use seeded
  search for larger ones.
- Retain the original candidate through every pruning layer. Measure rejected
  positives and inspect the first divergence before expanding a search.

- Save a manifest with seed, input interval and indexing, filters, unique
  schedules, skipped shards, failed checks and terminal tests. Replay winners
  from the legal start.
- Report an early lead that later disappears as a split. Report the bounds of an
  unsuccessful search.
- Have an independent reviewer try to falsify any promotion.
