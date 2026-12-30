# Check a Lemurs result

Use [lemurs-baseline](../../lemurs-baseline/SKILL.md) for a new game,
category or research question. Share a dated receipt for that investigation.
Refresh it independently before ranking or publication. Keep offline results
provisional. A device test or tooling change needs no game survey.

## Name what happened

| Label | Evidence |
| --- | --- |
| Listed | A source reports the result. Give its author and clock. |
| Reproduced | The same input reaches the specified goal in fresh runs. Name the emulator and observation. |
| Tied | A distinct verified recording earns the same value under matching rules. |
| Best found | The best eligible local result in the tested set. If only the source finishes, call it reproduced. |
| Saved | Two comparable runs finish. Name both and give the time saved. |
| Score gain | More points under the same rules, lives policy and endpoint. |
| Split | A measurement at a named checkpoint. A lead can disappear before the finish. |
| Candidate | Search output awaiting a required check. |
| Counterexample | A legal trace contradicts the model. Keep the shortest failing input. |
| Proven | A named theorem with explicit assumptions, audited dependencies and a separate kernel check. |

A local improvement and an official record need different evidence.
Check the governing leaderboard for the exact category. Separate pending
submissions from accepted publications and human runs from tool-assisted ones.

## Compare the same event

- Keep one row per game, release, rule set and objective. Cite the author,
  URL, version and date. Record the game digest, controller, emulator,
  settings, input, legal start, first finish event and scoring rule.
- Record the clock, rate, origin and which boundary steps count. Stepping
  once produces image index 0 in a zero-based capture. Image index 1,800
  then corresponds to 1,801 elapsed frames. Keep polls distinct from frames.
- Use the actual win event, timer or score. A recording may continue after
  the finish or stop before it. Keep integer counts and subtract before
  rounding. Leave an unknown margin unset.

## Try to make the grader fail

1. State the rules and hypothesis before searching. Check the full input
   history, including extra setup inputs. Derive the score from replay.
2. Run a known success and a near miss. Check immediately before and after
   the proposed finish. Compare a memory shortcut with an independent
   observation. A single screenshot cannot locate the first qualifying step.
3. Replay accepted candidates from the legal start in fresh processes.
   Challenge them with another implementation or a small exhaustive check.
   State the bounds of a failed search.
4. In CI, replay the best accepted input. Under unchanged rules the best
   result must tie or improve. Preserve prior evidence when rules change
   and give the new rules a version.

Keep commercial images, saves, raw memory dumps, credentials and personal
paths out of Git. Release only cleared evidence. A theorem about a route
graph needs a separate argument connecting its edges to machine behavior.
