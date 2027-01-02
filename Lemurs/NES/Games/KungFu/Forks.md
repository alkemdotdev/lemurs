# Kung Fu · Rejoin 36 input branches after the Giant fight

**TL;DR** When we changed one frame after the Giant fell, all 36 branches returned to the same state within 4 frames and the search emulated 261 frames instead of 6,804 frames.

The [two-frame turn](Tools.md) beats the Giant on frame 7,340 and enters
the stairs on frame 7,529. Save the machine after the knockout. Try all
36 legal button combinations on frame 7,341 and then return to the original
inputs. Keep the original run in slot 0.

![The 36 single-frame paths need only 261 emulated frames after rejoining. Holding each edit for 189 frames still costs 6,804 frames.](fork-steps.svg)

## Four frames bring the branches back together

| Last frame played | Machines left | Total frames emulated |
| --- | ---: | ---: |
| Frame 7,341 | 36 machines | 36 frames |
| Frame 7,342 | 2 machines | 72 frames |
| Frame 7,343 | 2 machines | 74 frames |
| Frame 7,344 | 1 machine | 76 frames |
| Frame 7,529 | 1 machine | 261 frames |

From frame 7,345 through frame 7,529, one machine supplies all 36 answers.
The search still returns a result for each input. It saves emulation work.
It establishes no faster finish.

Now hold each of the 35 edits through frame 7,529. Keep the original run
unchanged. All 36 machines stay distinct. Comparing them every frame
adds work without saving a single step.

## Choose when to compare the branches

The [example](crates/search/examples/forks.rs) checks four ways to run the
same 36 paths. Each begins with a warm checkpoint. The serial loop clones
it for each request. The [tree](../../../Core/crates/search/src/batch.rs)
forks only at a split, keeping one child on the original machine.
The directed acyclic graph (DAG) checks for equal states at every step.
The adaptive version doubles the interval after each round without a join,
up to 64 steps. A join or a new fork resets the interval to 1 step.

| 36 requests | Workers | Tap · steps | Tap · median | Hold · steps | Hold · median |
| --- | ---: | ---: | ---: | ---: | ---: |
| Serial | 1 worker | 6,804 frames | 1.856s | 6,804 frames | 2.129s |
| Tree | 2 workers | 6,804 frames | 951ms | 6,804 frames | 1.058s |
| DAG | 2 workers | 261 frames | 112ms | 6,804 frames | 3.826s |
| Adaptive | 2 workers | 295 frames | 84ms | 6,804 frames | 1.443s |

[All four trials per case](forks.csv) ran under heavy load. One adaptive
tap batch took 10ms and another took 133ms. The medians correspond to
429 tap requests/s for the adaptive version and 34 hold requests/s for
the tree. The frame counts repeated exactly. Repeat the timings on an
idle host before choosing a worker count.

The timer includes cloning and returning the complete terminal machines.
It excludes the common prefix, pool creation, a serial warm-up for each
matrix, result comparison and a final video check. Trials 1 and 3 used
the table order. Trials 2 and 4 reversed it. Each matrix had a peak
of 36 branches in parallel modes. No request failed or was pruned.

Each comparison checks the [whole machine](../../crates/accelerator/README.md#fork-a-checkpoint-and-resume-video),
the row and the first stair entry, life loss and floor change. Hashes select
candidates. An exact match is required before sharing later inputs.
After timing, the example replays both matrices with the DAG, requests
the next full picture for all 72 outputs and compares it with the serial
continuations. The [synthetic test](../../crates/accelerator/tests/fork_search.rs)
also compares resumed video and audio with uninterrupted scalar execution.

## Repeat the two input matrices

Use the [US cartridge](cartridge.json) and the [private BK2](runs.json)
whose SHA-256 starts with `409f18d4785b`. Its 13,091 decoded controller
bytes have SHA-256
`8224aad34323c336f3ccc9e2d4d5ca8f412293707c43c1ce75d9d2d2d7afc5c8`.
After 2 neutral pictures, count movie frames from 1, including lag.
Port 2 stays neutral. Other legal recordings can give different results.

```sh
cargo build --locked --release -p lemurs-nes-kungfu-search --example forks
bench=target/release/examples/forks
"$bench" "$ROM" "$MOVIE" 2 4
for last in 7341 7342 7343 7344; do
  "$bench" "$ROM" "$MOVIE" 1 1 "$last"
done
```

The two required numbers give the worker count and trial count. The optional
last frame defaults to frame 7,529. Check the `merges` column for the four
short runs. Subtracting it from 36 gives each row of the first table before
the final shared stretch.

We ran the fast engine from `6ef81cb` on an Apple M3 Max with 16 CPU cores
and 128 GiB of memory under Darwin 27.2.0, using Rust 1.99.1 in release
mode. The 1-minute load average rose from 449.79 to 456.68. The full
process took 52.820s of wall time, 6.530s of user CPU time and 170ms of
system CPU time. The prefix took 2.056s. Peak resident memory was
28,606,464 bytes.

<details>
<summary>Redraw the chart from the recorded frame counts</summary>

Run from the Lemurs root with the [figure dependencies](../../../../infra/figures.py).

```python
import csv
from infra import figures

game = "Lemurs/NES/Games/KungFu"
with open(f"{game}/forks.csv", newline="") as file:
    steps = {(r["case"], r["method"]): int(r["steps"]) for r in csv.DictReader(file)}
figures.bars(f"{game}/fork-steps.svg",
    "Kung Fu · Frames emulated after the Giant fight",
    "NES Game A · 36 paths from frame 7,341 through frame 7,529 · State only",
    [(title, steps[case, "tree"], steps[case, "dag"])
     for case, title in [("tap", "Change one frame"), ("hold", "Hold for 189 frames")]],
    unit=" frames", form="{:,}".format, names=("Fork once per input", "Rejoin matching states"),
    setup="Lemurs fast · Apple M3 Max · 2 workers · 4 trials with identical frame counts",
    note="Each batch keeps the original run and changes 35 inputs. The common prefix is excluded.")
```

</details>
