---
name: lemurs-machines
description: Implement or verify a Lemurs machine subsystem, game image parser, or emulator report.
---

# Check a machine model

- Pin the image format, revision, mapper and devices. Check parsing and
  reconstruction separately from instruction coverage, replay and agreement
  with hardware. Try a corrupted byte or an invalid memory map.
- Start with executable Lean definitions when practical. Compare normal
  and boundary cases against an independent implementation. Match the clock,
  operation order and sampling point. Stop at the first difference. Report
  an unimplemented read instead of supplying a guessed value.
- For a shortcut, name the starting states, allowed inputs and observations
  it preserves. Prove the equivalence under those conditions. Try a case
  outside them and keep a path back to the full model.
- For example, skipping display updates can change a game if an interrupt
  depends on the display. Check the interrupt timing even when the only
  output you need is a position.
- Rebuild after inputs change. Run the affected checks. For a proof, name
  the theorem and its hypotheses, audit dependencies and check it again
  with an independent kernel run. Check any Rust implementation separately.

Keep restricted images, lifted game code and raw memory out of Git.
