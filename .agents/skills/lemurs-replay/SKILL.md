---
name: lemurs-replay
description: Reproduce a Lemurs controller recording, diagnose desynchronization, or verify its finish.
---

# Replay a run

For a new investigation, [find a baseline](../lemurs-baseline/SKILL.md)
or reuse a dated receipt for the same question and rules.

1. Read the input format. Check whether its digest covers the header, payload
   or complete image. Reject unsupported commands and test a deliberate mismatch.
2. Match revision, region, mapper, starting state, reset, ports and emulator
   settings. Check whether each row records a frame or a controller poll.
   Verify any conversion separately.
3. Replay from a legal start in fresh processes. Keep each port connected
   through the finish. Some runs need further inputs after a recording ends.
4. Compare the last step before the goal, the first step that meets it and
   the next screen or score. Try a near miss. Check power-on timing, lag,
   saves and core versions when the runs diverge.
5. Record exit status, input and configuration identities, recorded rows,
   elapsed steps, counters and the exact finish. Two identical failures to
   reach the goal still count as a failed reproduction.

Keep commercial images, saves and memory dumps out of Git.
