---
name: lemurs-forks
description: Design or assess checkpointing, shared prefixes, and exact state merging for Lemurs emulator searches.
---

# Shared searches

- Start a fork tree at the exact last shared state and preserve requested output
  order. Verify that future writes are isolated, including clocks, DMA,
  controller latches, pending interrupts and mapper state.
- Prefer clones for opaque cores. Compare page sharing and materialization with
  cloning and replay from a nearby checkpoint.

- Merge paths only when full machine state and rule context establish exact
  equality and deterministic continuation. Preserve every requested suffix,
  scoring-relevant history, terminal duplicate and legal reset.
- Confirm equality after hashing. RAM slices, image digests and high-level game
  states can help find candidates.
- Check the complete state before merging.

- Benchmark identical requests and clocks across cold, checkpoint and parallel
  modes. Record revision, workers, steps, forks, merges, peak frontier, retained
  bytes and wall time.
- Repeat measurements. Test serialization, restoration and the next step,
  adversarial hash collisions and history-sensitive scoring.
- State any unproved correspondence between implementation and formal model.
