# Profile Super Mario Bros. on the NTSC NES

**TL;DR** Compare native execution with Lean on the same inputs, then measure wall time separately from the game clock.

## Record a run

Use the [registered World cartridge and NTSC movie](../../Lemurs/NES/Games/SMB1/Baseline.md).
Run from the repository root. Keep the image, controllers and captures local.
Build the executables before timing. The first native build calls the Lean
generator through Lake.

```sh
cargo build --locked -p lemurs-cli
cargo build --locked --release -p lemurs-nes-smb1-reference -p lemurs-nes-accelerator
lake build nes-smb1
lake exe nes-frame-check
out=$(mktemp -d)
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE" --engine compare
cargo lemurs replay nes/smb1 --rom "$SMB1_ROM" --movie "$MOVIE" \
  --engine native --profile "$out/run.json"
node infra/profile_charts.ts "$out/run.json" "$out/report"
```

| File | How to use it |
| --- | --- |
| `run.json` | Retain the engine, headless setting and measured nanoseconds per batch of up to 120 pictures. Supply a new path for every recording. |
| `report/timeline.svg` | Find a slow range of pictures or a sustained slowdown. The dashed line is 10× the nominal NTSC rate. |
| `report/breakdown.svg` | Separate engine execution and state transfer from the Lean judge. The second plot magnifies the smaller cost. |
| `report/trace.json` | Open in a local Perfetto viewer. Select a batch for its picture numbers and measured costs. |

The trace puts measured batches back to back. It has no invented times
for individual instructions or pictures. The first batch includes any
wait for the worker. The profiler omits movie decoding, final serialization
and gaps between measurements. For end-to-end timing, use the wall time
of the entire CLI command. Use `pictures` from its receipt as the numerator.
The score uses `value_frames`, which can omit setup or confirmation.

## Compare event-driven and native playback

Use the same movie, machine profile and output selection for both engines.
Run `--engine compare-event-driven` before timing. Then alternate `--engine native`
and `--engine event-driven` in fresh processes. Keep the same profiling settings.
The [event-driven engine](../../Lemurs/NES/crates/accelerator/#event-driven-nes-execution)
groups work between hardware events. The speedup depends on the recording.

![Super Mario Bros. Any% median replay time with full NTSC video](event-driven-any.svg)

| Engine | Four trials | Median | Speed |
| --- | --- | ---: | ---: |
| Native | 10.55s, 8.65s, 8.80s, 8.64s | 8.725s | 1.00× |
| Event-driven | 5.27s, 5.02s, 5.01s, 4.98s | 5.015s | 1.74× |

We timed the prebuilt CLI on an Apple M3 Max with the same Any% input
and 6,056 rendered frames. The first and third pairs ran native first.
Each command includes setup, movie decoding, Lean finish checks and
profile output. Host load varied. The [wall times](batch-times.json)
cover this separate comparison only.

The [timeline](event-driven-any-timeline.svg) and [breakdown](event-driven-any-breakdown.svg)
use the [first event-driven trial](event-driven-any.json). The slowest interval
covered frames 3,601–3,720 during ending confirmation. That profile
excludes movie decoding and final output.

## Debug a mismatch

1. Check the SHA-256 values, both controller ports, region, clock and
   startup profile. Start fresh. Never edit the input to rescue a replay.
2. Use `--engine compare` for the first different picture, field or pixel.
   Check the same CPU instruction before blaming a one-byte difference
   at a sampling boundary. A missed poll can change every later input.
3. Add `--headless` to compare without full video planes. The game still
   checks the ending in a 24-row strip. If only headless playback fails,
   compare the last state-only picture and the first requested video rows.
4. Isolate the smallest cause with a synthetic case in
   [Check.lean](../../Lemurs/NES/Accelerator/Check.lean) or the
   [Rust tests](../../Lemurs/NES/crates/accelerator/src/). Keep a neighboring
   case that must still pass. Recheck switching back to full video.

## Measure an optimization

Change one choice per trial. Alternate baseline and candidate order and
record every trial. Reject a candidate that changes registers, timing, RAM,
pixels or emphasis before comparing speed. A faster frame rate can reflect
host scheduling, power policy, a different capture mode or a smaller trace.
Use the same work and the same output setting on both sides.

For hotspots, sample the native worker during the slow range. For example,
on macOS run `sample "$WORKER_PID" 5 1 -file "$out/worker.txt"` with the PID
of your own `lemurs-nes-accelerator` child. On Linux use a local sampling
profiler such as `perf`. Check whether the top stack frames represent CPU
work or time blocked on I/O. Compiler inlining can charge work to its caller.
Keep samples private. Share reviewed totals and charts.

## Lean execution time

We first tried simplifying the Lean bus. These isolated experiments used
the [synthetic scene](../NES.lean), 27,394 CPU cycles per sample and 84
samples per variant. A complete NTSC picture at 10× has a 1.664ms budget.
The shorter test scene already exceeds it.

| Lean experiment | Median | Checks |
| --- | ---: | --- |
| Reference console | 16.576ms | Complete fixture |
| Inline bus operations | 16.073ms | Same result |
| Specialize bus calls | 15.274ms | Same result |
| Specialize and delete video and audio processing | 2.851ms | Invalid replay, diagnostic only |

The last experiment helped locate costs. It cannot run a game correctly.
Headless mode keeps both chips active. The [accelerator](../../Lemurs/NES/crates/accelerator/)
generates CPU dispatch and lookup tables from Lean and uses Rust for the
execution loop. The native worker returns to the same Lean finish judge.

We tried ten code layout changes on a 1,180-picture prefix of M1715.
Each candidate had to match a 390-picture output comparison before the
timed trials. We alternated baseline and candidate order in three pairs
and required a median improvement above 2.5% with two wins. Inlining the
video tick reduced median time by 3.4%. Marking infrequent register updates
cold saved another 7.5% in the next comparison. We discarded the other
eight changes. The final checks cover the full recordings.

## Super Mario Bros. replay speed on NTSC NES

![Native replay speed across three complete runs per category](speed.svg)

The [measurement table](measurements.json) contains wall times in seconds
for three fresh processes per input on an Apple M3 Max. The CLI and native
worker were already built. The middle trial reverses the recording order.
All frames render, including unscored setup and ending confirmation. Other
work on the machine varied. These results describe this host and workload.

| Category | Pictures | Full trials | Median | Headless trial |
| --- | ---: | --- | ---: | ---: |
| Any% | 6,056 | 8.74s, 6.84s, 6.85s | 884.1 frames/s | 6.37s |
| Any% (no ACE) | 18,577 | 24.66s, 20.69s, 20.62s | 897.9 frames/s | 19.08s |
| Warpless | 67,827 | 1m14.41s, 1m14.60s, 1m13.32s | 911.5 frames/s | 1m8.99s |

We ran one extra trial per input with `--headless`. The clock and ending
agreed with the full replay in all three. A single trial per input gives
a first measurement. Repeat paired trials before estimating a speedup.

The separate comparison ran longer to check the entire tail of each
recording. Across 92,839 pictures the two engines agreed on the CPU state
at each boundary, clocks, all 2,048 bytes of work RAM, colors and emphasis.
We also compared headless state with full output and checked 3,891 selected
row windows against the corresponding full pictures. These checks cover
the recorded inputs and the [frame contract](../../Lemurs/NES/crates/accelerator/).
They leave other programs and intermediate bus cycles open.

## Replay speed and time by category

The full-video plots use the middle run by wall time. The headless plots
use one separate run per category. Each timeline shows frames per second.
Each time plot separates emulation and transfer from Lean finish checks.

| Category | Full video | Headless |
| --- | --- | --- |
| Any% | [Speed](any-timeline.svg) · [Time](any-breakdown.svg) | [Speed](any-headless-timeline.svg) · [Time](any-headless-breakdown.svg) |
| Any% (no ACE) | [Speed](no-ace-timeline.svg) · [Time](no-ace-breakdown.svg) | [Speed](no-ace-headless-timeline.svg) · [Time](no-ace-headless-breakdown.svg) |
| Warpless | [Speed](timeline.svg) · [Time](breakdown.svg) | [Speed](warpless-headless-timeline.svg) · [Time](warpless-headless-breakdown.svg) |

![Super Mario Bros. Warpless replay speed on NTSC NES with full video](timeline.svg)

![Time spent running the engine and judging the Warpless finish](breakdown.svg)

[An earlier Warpless profile](slow-run.svg) averaged 416 frames/s over
the whole command while other jobs ran. The decline was gradual. That
trial did not meet the 10× goal. Batch timings alone cannot establish
which process or hardware limit caused it.

![Native worker sample breakdown with two output settings](hotspots.svg)

The two 5s samples used different readers and different parts of Warpless.
Pipe reads and writes accounted for 2,098 of 3,588 samples while exporting
both video planes for verification, and 151 of 4,148 during selective
transfer. Neither ratio is a CPU utilization percentage. The comparison
motivates inspecting the transport before rewriting the renderer.

Rebuild the figures with `node benchmarks/replay/render.ts`. The six
category profiles and the [earlier run](slow-run.json) contain only
aggregate timings and measurement settings. Run `node --test infra/profile_charts.test.ts`
to check the profile format, plot scales and trace spans.
