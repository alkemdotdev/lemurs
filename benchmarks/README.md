# Measure Dash, NES execution and Rust traces

**TL;DR** Run `python3 infra/benchmarks.py` to check seven workloads and see how long each takes on your machine.

See the [NES emulator benchmarks](https://lemurs.alkem.dev/docs/nes-benchmarks/) for measured speed and correctness results.

For cross-emulator speed, run `cargo lemurs bench-nesemu` on the
[seven NTSC scenes and four output modes](nesemu/). The history reader includes an
optional `nesemu_cases` field for these measurements.

For complete NTSC runs, use the [replay profiler](replay/). It produces
a speed timeline, a breakdown of the time spent in the engine and the
judge, and a trace for Perfetto.

## Run the same inputs twice

Run the command from the repository root. Add `--base-dir ../other-checkout`
to measure another checkout on the same machine. The command builds the Lean
executables with Lake and the Rust example with `cargo build --release --locked`.
It writes `summary.md`, `timing.svg` and `raw.json` under `.local/benchmarks/`.
Use `--out-dir` to keep separate runs.

| Workload | One timed sample | Check after the timer stops |
| --- | --- | --- |
| Dash full and shortcut | 10,000 steps each, interrupts off | All 10,000 positions agree. |
| CPU | 20,480 instructions on a flat bus with the NES profile | All registers and the 256 written bytes match after 16 sweeps. |
| PPU | 82,181 dots from pre-render dot 0 to scanline 240, dot 0 | All 61,440 palette codes and emphasis values match a striped field with one sprite. |
| NES frame | 1 call to `Console.runFrame` from the same synthetic scene | The image matches, A reaches RAM and the CPU stops at `$8008` after 27,394 cycles, at dot 1. |
| Rust parse | Decode 4,096 JSON observations | Compare the level, clock, inputs and both fields against generated rows. |
| Rust compare | Compare two decoded traces, including disposal of consumed rows | The first difference is register A at instruction 4,096, from 255 to 0. |

The fixtures need no cartridge file. Dash moves right every third step and
varies the phase. The NES program holds the controller strobe high. Each
sample starts from the same prepared machine and alternates A up and down.
These are model checks against synthetic expectations. They establish no
hardware timing or game speed claim.

## Read a comparison

CI measures the tested commit and its first parent. Each round launches fresh
processes with 2 warmups and 11 timed samples. Three rounds alternate which
revision goes first. Dash also alternates the two models within each process.
Startup, fixture generation and output checks fall outside the timers.

The table gives the median of 33 samples per workload in host nanoseconds.
For a pair, each workload gets its own bar scale. A longer median in all
3 rounds earns a retest note. Timing stays advisory until we measure runner
noise. Incorrect output fails the job. If a harness or toolchain changes,
CI records a first measurement and skips the comparison.

## Read main history

Open [Benchmark history](https://lemurs.alkem.dev/docs/benchmarks/) to compare
commits on matching machines. Use the [Rust library and CLI](../crates/lemurs-history/README.md)
to filter the same trials, import a local measurement or export CSV.

Actions keeps the report and raw samples for up to 90 days. After a successful
push check on `main`, a separate job saves the first measurement of the push
tip as `<commit>.json.gz` under [Releases](https://github.com/alkemdotdev/lemurs/releases).
Pull requests and manual runs only produce Actions artifacts. Reruns keep
the first completed nonempty asset. If an [interrupted upload](https://docs.github.com/en/rest/releases/assets#upload-a-release-asset)
reserves an empty filename, rerun the archive job. It adds
`<commit>-<run>-<attempt>.json.gz` without replacing any file. An unexpected
state stops the job for inspection.

The read-only check validates the compressed record with the same reader used
below. The archive job verifies the raw file's SHA-256 before writing. It runs
no code from the artifact and never checks out the project with write access.

The first 900 first-parent commits belong to `benchmark-history-1`, the next
900 to `benchmark-history-2`, and so on. This leaves room for 100 recovery
assets per prerelease under
[GitHub's 1,000-asset limit](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases#storage-and-bandwidth-quotas).
Archiving requires permission to create tags and append assets to published
releases. Repository-wide immutable releases would prevent appends.

From a checkout containing the measured main commit, download one sample
or pass several downloaded files to the reader.

```sh
sha=$(git rev-parse origin/main)
count=$(git rev-list --first-parent --count "$sha")
tag="benchmark-history-$(( (count - 1) / 900 + 1 ))"
id=$(gh release view "$tag" --json databaseId --jq .databaseId)
name=$(gh api --paginate "repos/{owner}/{repo}/releases/$id/assets?per_page=100" |
  jq -esr --arg sha "$sha" '
    [.[][] | select(.name | test("^" + $sha + "(-[0-9]+-[0-9]+)?[.]json[.]gz$"))
           | select(.state == "uploaded" and .size > 0)] | min_by(.id).name')
gh release download "$tag" -p "$name" -D .local/history
python3 infra/benchmarks.py --history .local/history/*.json.gz
```

The reader prints one JSON line per file with the measured commit, UTC start,
runner, tools, workload fingerprint and head medians. Match these conditions
before comparing historical runs. Inspect the paired samples in the original
file for a same-runner comparison. The archive starts with the first successful
main run of this workflow. Skipped commits have no entry.
