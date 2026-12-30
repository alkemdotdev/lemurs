# Stop a replay at the first validated finish

**TL;DR** Check each recorded input before the emulator applies it, then inspect the completed frame and stop at the first accepted finish.

Use `replay_with_input_check` when the category restricts inputs. Use
`replay` when all raw inputs are legal or a prior check covered this exact
recording. Both functions ask the caller to create one fresh machine.

## Try a finish and a near miss

This toy machine scores at exactly 3 points. The rule allows 0, 1 or 2
points per input. The machine clamps larger values to 2, so judging only
the final position could accept an illegal input.

| Recording | Completed frames | Result |
| --- | ---: | --- |
| Empty | 0 frames | Incomplete |
| `1, 1` | 2 frames | Incomplete at 2 points |
| `2, 2` | 2 frames | Incomplete at 4 points |
| `1, 2, 255` | 2 frames | Finish at 3 points. The last byte stays unread. |
| `1, 255, 2` | 1 frame | Reject 255 before frame 2 starts |

```rust
use lemurs_replay::{Decision, Outcome, ReplayError, replay_with_input_check};
use std::convert::Infallible;

let run = |inputs: &[u8]| replay_with_input_check(
    || Ok::<_, Infallible>(0_u8),
    inputs.iter().copied(),
    |_, &raw, _| {
        if raw <= 2 { Ok(()) } else { Err(raw) }
    },
    |points, raw| {
        *points += raw.min(2);
        Ok::<_, Infallible>(())
    },
    |&points, _| Ok::<_, Infallible>(if points == 3 {
        Decision::Finish(points)
    } else {
        Decision::Continue
    }),
);

assert_eq!(run(&[]), Ok(Outcome::Exhausted { frames: 0 }));
assert_eq!(run(&[1, 1]), Ok(Outcome::Exhausted { frames: 2 }));
assert_eq!(run(&[2, 2]), Ok(Outcome::Exhausted { frames: 2 }));
assert_eq!(run(&[1, 2, 255]), Ok(Outcome::Finished { frames: 2, score: 3 }));
assert_eq!(run(&[1, 255, 2]), Err(ReplayError::InvalidInput { frame: 2, error: 255 }));
```

Run `cargo test --locked -p lemurs-replay` to execute the example and the
ordering tests.

## Find the first failure

| Stage | Evidence available | If it fails |
| --- | --- | --- |
| Initialize | Caller-supplied machine profile | Return `Init` without requesting an input |
| Check input | Machine before the step, raw input and one-based frame number | Return `InvalidInput` before the step |
| Advance | Mutable machine and accepted input | Return `Step` without judging a partial frame |
| Validate | Read-only machine after the step and the same frame number | Return `Validate` without a score |

The checks can keep state across frames. Return `Decision::Continue` for
a valid unfinished frame. Reject ambiguous evidence with a validation
error. A finish or failure leaves every subsequent input unread. If the
rules cover the whole recording, validate the unused tail separately.

The adapter must advance exactly one frame per successful step. The game
owns the legal start, input restrictions, finish event, clock and ranking
rule. Use the frame count for ordering. A score may use a different clock.
## Compare two observations

The [first synthetic trace](examples/frames-a.json) and
[second trace](examples/frames-b.json) have matching Y positions.
Their X positions first differ on frame 2. From the root, run the
following commands. The first succeeds and the second exits 1.

```sh
dir=crates/lemurs-replay/examples
cargo lemurs compare "$dir/frames-a.json" "$dir/frames-b.json" --field y
cargo lemurs compare "$dir/frames-a.json" "$dir/frames-b.json" --field x
```

Each file holds a nonempty JSON array of named objects, one per
completed frame. For example,

```json
[{"input": 128, "fields": {"x": 42, "moving": true}}]
```

- Repeat `--field` to compare more values. Omit it to compare all fields.
  The first mismatch uses frame order, then alphabetical field order.
  Both sides must supply each selected field.
- Input provides context. Include it in `fields` too if it must match.
- Use unique, nonempty names with no control characters or surrounding
  whitespace. The reader rejects duplicate JSON keys and selectors.
- Use strings, booleans, null or signed or unsigned 64-bit integers.
  Quote decimal values to preserve them exactly. Missing differs from null.
- The CLI validates both complete documents before comparing the rows.
  A mismatch, unequal lengths or unreadable input returns a failure.

Rust callers can use `first_difference_by` on native values without creating
JSON in the replay loop. The comparator stops at the first difference and
keeps both rows so a grader can explain what changed.
