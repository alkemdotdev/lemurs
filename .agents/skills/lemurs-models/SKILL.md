---
name: lemurs-models
description: Build or test a game-specific Lemurs route model and investigate missing transitions.
---

# Gameplay models

- Before a new route or missing-transition investigation, run [the prior-run
  search](../lemurs-baseline/SKILL.md) or use its current receipt for the same
  game, rules and question. Use demonstrated routes and shortcuts as tests.
- Build the model inside the game's tree from cited manuals, authorized
  observations and other verifiable sources. Give each action a falsifiable
  boundary, cost unit and source.
- Retain inventory, item and gate history, resets, alternate routes and
  abilities wherever they affect available actions. State version assumptions
  and exclusions.

- Start with a small exact subsystem if the full graph is uncertain. Include an
  alternate route, an unavailable action at a real gate and a legal trace.
- Specify and prove the model in Lean. Use an independent executable solver when
  useful, including Rust where appropriate.
- Replay tied optimal witnesses when they differ. For a lower bound, consider a
  checked potential function.
- A finite graph proof needs a simulation argument before it covers machine
  runs.

- Project an independent real trace using stable markers and localize the first
  impossible action or destination. Reproduce the failing input, check the
  projection, and distinguish a bad label, omitted transition, revision mismatch
  and unexpected shortcut.
- Add a regression before revising the model. One replay's failure to take an
  edge does not prove it impossible.
