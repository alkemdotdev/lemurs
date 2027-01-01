---
name: lemurs-search
description: "Improve game routes, branch emulator states or budget a search."
---

# Search for a better route

1. Read the dated source comparison and [verify the seed](../lemurs-baseline/SKILL.md).
   Choose the best reproduced input across all sources. Record any gap to
   a stronger unverified report. State the hypothesis and fix
   the legal start, hardware, actions, ports, resets, lag, clock and scoring
   event. Name the last shared state and the input interval you can change.
2. Keep the original candidate through every filter. Generate routes from
   the model, then test edits in the emulator. Include legal setup actions
   and controls through completion. Rank on the actual goal or score.
3. Exhaust small intervals. Use seeded searches for larger ones and keep
   different states near gates. Check the first divergence and which known
   successes the filters rejected before expanding the search.

## Check a checkpoint against a cold start

For [Super Mario Bros.](../../../Lemurs/NES/Games/SMB1/Search.md), use
the reviewed Any% input and try one button at a time.

```sh
cargo lemurs search nes/smb1 --rom "$SMB1_ROM" --input "$MOVIE" \
  --category any --from-row 3429 --to-row 3430 --port 2 --buttons A,B --budget 4
```

Repeat with `--cold`. Compare the proposal order, rejection reasons,
winner and timing fields before reporting saved work. A lower count of
emulated frames measures the cost of the search. Only a better graded
finish improves the run.

## Branch and merge

Fork at the last common state. Isolate writes to memory, clocks, device
transfers, controller latches, interrupts and mapper state. Prefer cloning
an opaque core. Test restoration and the next step against a cold run.

Use hashes to find possible matches. Confirm the full state, legal history
and scoring context before merging. Equal screenshots can hide different
interrupts. Preserve resets, input suffixes, duplicate finishes and output
order. Test collisions and history-sensitive scores.

## Bound the work

Divide the search into disjoint intervals or mechanisms. Give each batch
a budget, scratch directory, acceptance test and stopping condition. Check
available memory, disk and processors. Reuse builds only when their inputs
match. Compare cold, checkpoint and parallel runs on the same workload.

Record revisions, seed, index convention, interval, filters, workers,
schedules, forks, merges, peak memory, elapsed time and skipped or failed
batches. Measure actual throughput. Keep logs private.

## Verify the result

Replay winners from the legal start in fresh processes. Check every port,
the exact finish and a near miss. Report a lost lead as a split. A failed
search covers only the tested domain. Have an independent reviewer challenge
any result before promotion.
