---
name: lemurs-models
description: "Develop or test Lean models of machines, games and specialized execution."
---

# Model a machine or game

Start with a small executable Lean definition. Name the legal states,
inputs, timing and observations. Keep reusable devices independent of
games. Put game rules, shortcuts and hypotheses in the game's directory.

## Hardware

- Pin the image format, revision, mapper and device profile. Test parsing
  and round trips with a normal input, a corrupted byte and an invalid map.
- Compare an independent implementation at the same clock, operation order
  and sampling point. Test an instruction boundary and a real device event.
  Stop at the first difference. Report an unimplemented read explicitly.
- For a shortcut, prove the observations agree over all legal continuations
  in its domain. Check the guard and the full-model fallback. For example,
  a display interrupt can change movement even when nobody sees the picture.
- Rebuild after inputs change. Audit the theorem's dependencies and run
  a separate kernel check. Test any Rust implementation independently.
  Keep restricted images, lifted game code and raw memory out of Git.

## Game logic

- Research the current routes and rule set. Use known shortcuts as tests.
  Give each transition a source, a cost unit and a condition for taking it.
  Retain inventory, abilities, gates and reset history when they affect play.
- Include an alternate route, a legal trace and an action that a gate
  blocks. For a lower bound, consider a checked potential function.
  Replay distinct optimal inputs when they tie.
- Map an independent replay onto the model using stable events. Find the
  first impossible step. Check for a bad label, missing edge, revision
  mismatch or new shortcut. Save the failing case before fixing it.

State which model the proof covers. A graph bound needs an argument
connecting the machine's reachable states and steps to the graph.
