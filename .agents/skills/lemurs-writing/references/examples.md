# Lemurs writing examples

These are editable writing samples. The counts illustrate how to report a
comparison. Before publishing a result, link the runs, rule set and evidence.

## Titles that work outside the site

| Too vague | Specific |
| --- | --- |
| Can you finish sooner by starting slower? | Switchback — Boost past all three hazards |
| A faster climb | Super Mario 64 — The Fire Sea climb in the 16-star route |
| The missing bit | The Legend of Zelda: Ocarina of Time — Link gets the Kokiri Sword in Kokiri Forest |
| Under the hood | Lemurs replay viewer — Step through controller inputs |

## Short guide

### Switchback — Boost past all three hazards

**TL;DR** Wait 1 racing tick before holding Right + A to save 71 racing ticks
compared with boosting immediately.

| Boost timing | Stalls | Finish |
| --- | ---: | ---: |
| Boost now | 3 stalls | 408 racing ticks |
| Wait 1 racing tick | 0 stalls | 337 racing ticks |

Watch the first hazard. You move from 159 progress units to 161 progress
units. The game checks only where you land, so you skip the hazard at
160 progress units.

[See the same comparison in a pull request](../../../../docs/contributing/pull-requests.md#switchback--wait-one-tick-before-boosting)

### Why the comparison matters

The same finish saves **71 racing ticks** against an immediate boost and
**335 racing ticks** against the unboosted run.
Name the other run in the sentence that gives the saving.

## Figure caption

**Switchback, frame 92.** The glider hides 5 red pixels of the first hazard.
Hide the glider layer to see both red crosses.

Use [verified layers](../../lemurs-site/SKILL.md#show-what-a-player-could-miss) here.
Keep the crop and coordinates in the figure details. Measure the original
pixels even when the reader zooms in.

## Checkpoint comparison

### Super Mario 64 — The Fire Sea climb in the 16-star route

**TL;DR** In this example, the Wall route reaches the second arena 112 video
interrupts (VI) before the reference route.

| Checkpoint | Reference route | Wall route | Wall route lead |
| --- | ---: | ---: | ---: |
| Enter Fire Sea | 38,838 VI | 38,838 VI | Tied |
| Enter the second arena | 40,214 VI | 40,102 VI | 112 VI |

At 60 Hz, the Wall route reaches the second arena **1.867s earlier**.

This is a lead at a checkpoint. The finish could still change.

## Keep the one limit that matters

### The Legend of Zelda: Ocarina of Time — Link gets the Kokiri Sword in Kokiri Forest

**TL;DR** In this example, Link gets the sword in room 2 on both runs with the original inputs.

| On the way to the chest | Inventory at graphics task 7,400 |
| --- | --- |
| Original inputs | Link has the sword. |
| Remove A from 8 input polls near the chest | Link has no sword. |

The example leaves one question open. Does Link keep the sword after reloading a save?

## Small edits

| Draft | Edit |
| --- | --- |
| A delay in boost activation is required for hazard avoidance. | Wait 1 racing tick before you boost. |
| The two routes diverge significantly. | At the second arena, the Wall route leads by 112 VI. |
| It is worth noting that limitations may apply. | We didn’t test whether the sword survives a reload. |
| Lean proves this is the fastest possible run. | In the Switchback model, Lean proves that a fresh race takes at least 337 racing ticks. |
