---
name: lemurs-evidence
description: "Classify run results, reproduce finishes, check scores or independently challenge a claim."
---

# Check a Lemurs result

Start with the game revision, category, setup, legal inputs, start, first
qualifying finish, clock and objective. For a new investigation, look up
the best result on each source using the [baseline guide](../lemurs-baseline/SKILL.md).
Verify each distinct source leader before selecting a starting input.
Record the author, URL, date, rule version, input digest,
game SHA-256, emulator and hardware profile. Keep private material local.

Keep captures as native-size lossless WebP. Check native decoded RGBA digests
before and after conversion, including invisible RGB and alpha. Retain the
input log, frame mapping and clock. For example, a transparent pixel with
different RGB bytes is a mismatch even if it looks the same in a browser.
Record credit and usage rights in the owner’s `media.toml`. For FLAC,
compare the sample rate, channels, bit depth, count and decoded PCM digest.
For FFV1, check the native pixel format, frame timestamps and time base.

## Replay the finish

1. Verify which bytes the digest covers, all controller ports, region,
   reset state and mapper. Reject unsupported commands. Check whether each
   input row represents a frame or a controller poll.
2. Have the grader drive a fresh emulator from the recording. Repeat from
   the legal start in a new process and profile. If the recording ends
   early, use only the continuation allowed by the rules. Record any new
   player actions as a separate candidate.
3. Inspect the step before the goal, the first step that qualifies and the
   aftermath. Try a known success, a near miss and a deliberate mismatch.
   If a memory read replaces rendering, compare it with the rendered frames
   around the finish. A display can update later. Refuse a result when the
   first qualifying event is ambiguous.
4. Compare integer counts from the same clock, origin and boundary rules.
   A zero-based image index of 1,800 after stepping means 1,801 elapsed
   frames. Subtract before rounding. Keep the recording end separate.
5. In CI, replay the accepted best. Require a tie or improvement under
   unchanged rules. Give new rules a version and keep the old evidence.

Use [the submission workflow](../../../docs/submitting-runs.md) for timed
categories. Start from the original grade and both input files. Include
the game, revision, independent finishes and route review in the proposal.

## Check a score

Define the time limit, lives, continues, death, pause, difficulty, looping,
farming, overflow and bonus policy. Replay without pressing Start to rule
out a title-screen demo. Compare the score with the display at several
values. Check player state and wait for any eligible bonus. If one run
returns to the title early, report it separately or compare at a shared
checkpoint. Reserve a maximum claim for a justified bound.

## Name the claim

| Label | Required evidence |
| --- | --- |
| Listed | Cite the original source, author and clock. |
| Candidate | Identify the missing check. |
| Reproduced | The same input repeatedly reaches the specified goal. |
| Tied | A distinct verified recording earns the same result. |
| Best found | Name the best eligible result in the tested set. If only the original input finishes, call it reproduced. |
| Saved or gained | Name both comparable completed runs and the exact difference in time or points. |
| Split | Name the checkpoint. A lead may disappear. |
| Counterexample | Preserve the shortest legal trace that contradicts the prediction. |
| Proven | Give the theorem, domain, assumptions, dependency audit and kernel check. |

A route can save 8 frames against your previous input and trail a published
run by 3 frames. State each baseline. Leave an unknown margin unset.

## Review independently

Reconstruct the claim before reading the author's interpretation. Before
accepting a candidate, challenge it with another implementation or an
exhaustive check over a small, clearly defined set of cases. For a
competitive result, look for stronger sources independently. Try a wrong
port, missing last input, one-step miss or stale checkpoint. For searches,
inspect excluded candidates, merges and failed batches. For proofs, check
the link between the model and the machine. For public results, check the
credits and the comparison on a phone and desktop.

Report the most consequential finding first. Give the failing case,
evidence, smallest correction and remaining uncertainty. Keep your review
outputs separate from the experiment.
