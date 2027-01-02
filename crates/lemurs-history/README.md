# Read and compare Lemurs benchmark trials

**TL;DR** Filter the [benchmark history](https://lemurs.alkem.dev/docs/benchmarks/) by workload, emulator and CPU, then inspect every trial in Rust, JSON or a spreadsheet.

## Choose a workload

Run these commands in a Lemurs checkout.

```sh
mkdir -p .local
cargo lemurs history --workload frame_ns --format csv > .local/frame.csv
cargo lemurs history --workload ntsc-scroll-v1 --engine "Lemurs Lean" --mode raw > .local/scroll.json
cargo lemurs history --input .local/scroll.json --format csv > .local/scroll.csv
```

| Option | Meaning |
| --- | --- |
| `--input` | Read portable JSON from a file or use `-` for stdin. Defaults to the bundled snapshot. |
| `--workload` | Use an exact ID. For example, `frame_ns` measures one Lean NES frame. |
| `--engine` | Match an engine by its name of today, also in older records. |
| `--mode` | Choose `micro`, `state`, `raw`, `rgb` or `av`. |
| `--cpu` | Match the full CPU model string. |
| `--format` | Export portable `json` or one `csv` row per trial. |

Open the JSON file on the history page to examine the same selection.
The browser keeps imported data in the current tab. Both readers order runs
by UTC measurement time. Keep the ISO timestamp's `T` and timezone and use
explicit JSON `null` for missing metadata. Core timings preserve the engine
that ran each workload. Lean ran Dash, CPU, PPU and frame trials. Rust ran
trace parsing and comparison.

## Check a new measurement

Run the existing [benchmark suite](../../benchmarks/README.md) from a clean
checkout. Convert the output to portable JSON with the standard library
archive validator. The converter also accepts downloaded `.json.gz` measurements.

```sh
python3 infra/benchmarks.py
python3 infra/benchmark_history.py .local/benchmarks/raw.json > .local/local-history.json
cargo lemurs history --input .local/local-history.json --workload cpu_ns
```

## Compare runs in Rust

Use `History::read` on a portable JSON export. Each value measures elapsed
nanoseconds. For a scene, multiply its frame count by 1,000,000,000 and divide
by the median nanoseconds to get frames per second.

```rust
use lemurs_history::History;
use std::fs::File;

fn main() -> std::io::Result<()> {
    let history = History::read(File::open(".local/scroll.json")?)?;
    for run in &history.runs {
        for row in &run.measurements {
            if let (Some(frames), Some(ns)) = (row.frames, row.median_ns()) {
                let fps = f64::from(frames) * 1e9 / ns;
                println!("{} {} {fps:.2} frames/s", run.revision, row.engine);
            }
        }
    }
    Ok(())
}
```

- Use both `Run::same_environment` and `Measurement::same_workload` across commits.
  Early measurements lack a CPU model. Inspect their paired samples only.
- Core benchmarks contain 3 rounds of 11 trials per revision. When a compatible
  baseline exists, `slower_in_all_rounds` flags a longer median in every round.
  This is a reason to retest. Shared runners can have different loads.
- NES scene trials measure the tested revision only. Compare engines on the
  same output and scene. Use the raw archive to inspect untimed engines and
  output validation. The portable file contains measured timings only.

## Refresh published data

```sh
python3 infra/benchmark_history.py --refresh > .local/history.json
cargo lemurs history --input .local/history.json --format csv > .local/history.csv
```

The [snapshot](../../site/src/lib/benchmark-history.json) contains up to 128 revisions
and fits in 8MB. The public refresh reads [GitHub Releases](https://github.com/alkemdotdev/lemurs/releases/tag/benchmark-history-1)
without credentials. It checks the digest of each new asset and validates the
full report before projecting its trial times. It selects the first nonempty
asset per revision. The page links back to that original file.

Cloudflare Pages tries a refresh only during a production build. It uses
the bundled history offline or if the refresh fails. The time budget favors
recent captures. A build may finish before CI publishes its own measurements.
Check the latest measured date in the page header.
