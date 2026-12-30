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

## Compare traces by cycle, instruction or frame

A matching program counter does not guarantee matching memory or input.
Try the two synthetic CPU traces in [reference.json](examples/reference.json)
and [candidate.json](examples/candidate.json) from the repository root.

```sh
pair=crates/lemurs-replay/examples
cargo lemurs compare "$pair/reference.json" "$pair/candidate.json" \
  --level cycle --clock cpu/reset --field pc
```

The command checks only the program counter (`pc`). Replace the options
after the filenames to change what the comparison requires.

| Options | Result |
| --- | --- |
| `--level cycle --clock cpu/reset --field pc` | Both cycles match on `pc`. The report names the clock and says input was ignored. |
| `--field pc --field ram` | Cycle 2 differs in `ram`, 1 versus 2. |
| `--field pc --input` | Cycle 2 differs in raw input, 0 versus 1. |
| `--field flags` | Cycle 1 lacks `flags` in both traces. |
| `--field pc --clock ppu/reset` | Both files use `cpu/reset`. Neither meets the requested clock. |

### Record a trace

Each version 1 file contains a nonempty list of rows. Record one row **after**
each completed step, with no gaps. Row 1 follows the first step. Give each
trace a `level` of `cycle`, `instruction` or `frame`. Choose a `clock` identifier
that names the device, starting point and sampling convention.

```json
{
  "version": 1,
  "level": "cycle",
  "clock": "cpu/reset",
  "rows": [
    {"input": 0, "fields": {"pc": 42, "ram": 1}},
    {"input": 0, "fields": {"pc": 42, "ram": 1}}
  ]
}
```

Both clocks and levels must match. Use `--level` and `--clock` to require specific
values even when the two files agree. The comparator trusts the producers to
record every event at the declared point. It never fills gaps or resamples.

- Omit `--field` to compare all fields present on either side of each row.
  Repeat it with distinct names to require those fields on every row.
- Names and clock identifiers are case sensitive. Empty names, leading or
  trailing whitespace and control characters are invalid.
- Use an exact signed or unsigned 64-bit integer, string, boolean or null
  for each field and input. Use strings for exact decimals.
  A missing field differs from null.
- Add `--input` to check raw input before the selected fields. Otherwise
  the error still shows both inputs for context. Fields compare in name order.
- Invalid data, different lengths and any mismatch return a nonzero exit code.
  Both files must be regular files. The CLI decodes both traces in memory.
- A pair of legacy arrays still represents completed frames. Neither declares
  a clock. They cannot pair with a versioned file or satisfy `--clock`.

For example, the [first frame trace](examples/frames-a.json) and
[second frame trace](examples/frames-b.json) use legacy arrays. Their
`y` values agree. Comparing `x` detects a difference on frame 2.

```sh
pair=crates/lemurs-replay/examples
cargo lemurs compare "$pair/frames-a.json" "$pair/frames-b.json" --field y
cargo lemurs compare "$pair/frames-a.json" "$pair/frames-b.json" --field x
```

Rust callers can parse each saved trace with `trace::Trace::from_json`,
optionally pin the reference clock with `require_clock`, then call `compare`.
For native values, `compare::first_difference_by` stops at the first difference
and keeps both rows without serializing them.
