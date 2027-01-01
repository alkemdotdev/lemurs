#!/usr/bin/env python3
"""Measure checked Lean and Rust workloads, or read archived main measurements."""

import argparse
import gzip
import hashlib
import json
import os
import platform
import re
import shutil
import statistics
import subprocess
import zlib
from datetime import UTC, datetime
from pathlib import Path

SAMPLES = 11
ROUNDS = 3
NESEMU_BASELINE = "TetaNES 1.0.0"
NESEMU_CASES = {
    key: f"ntsc-{key}-v1" for key in ("scroll", "background", "sprites", "headless")
}


ROOT = Path(__file__).resolve().parents[1]
SUITE = "lemurs-v2"
TRACE = "crates/lemurs-replay/examples/bench-trace.rs"
DASH = {"full_ns": "Full", "specialized_ns": "Specialized"}
NES = {"cpu_ns": "CPU", "ppu_ns": "PPU", "frame_ns": "Frame"}
RUST = {"parse_ns": "Parse", "compare_ns": "Compare"}
CASES = {
    "full_ns": "Dash full · 10,000 steps",
    "specialized_ns": "Dash shortcut · 10,000 steps",
    "cpu_ns": "CPU · 20,480 instructions",
    "ppu_ns": "PPU · 82,181 dots",
    "frame_ns": "NES · 1 frame",
    "parse_ns": "Parse · 4,096 rows",
    "compare_ns": "Compare · 4,096 rows",
}


def run(executable, steps=None, keys=DASH):
    result = subprocess.run(
        [executable] + ([str(steps)] if steps else []),
        capture_output=True,
        text=True,
        check=False,
        timeout=300,
    )
    if result.returncode:
        raise RuntimeError(f"{executable.name} failed: {result.stderr.strip()}")
    lines = result.stdout.splitlines()
    if len(lines) != SAMPLES:
        raise ValueError("benchmark must emit exactly 11 samples")
    samples = []
    for line in lines:
        values = line.split()
        if len(values) != len(keys) or any(
            not re.fullmatch("[1-9][0-9]*", v) for v in values
        ):
            raise ValueError(f"invalid timing sample for {list(keys)}")
        samples.append(dict(zip(keys, map(int, values), strict=True)))
    return samples


def slower(runs, key):
    """Flag a direction that repeats across independent invocations."""
    head, base = runs
    for i in range(0, ROUNDS * SAMPLES, SAMPLES):
        a, b = (
            statistics.median(s[key] for s in r["samples"][i : i + SAMPLES])
            for r in (head, base)
        )
        if a <= b:
            return False
    return True


def render(data):
    runs = data["runs"]
    suite = data["schema"] == 2
    variants = data["cases"] if suite else DASH
    rows = [
        (r["label"], label, statistics.median(s[key] for s in r["samples"]))
        for key, label in variants.items()
        for r in runs
    ]
    title = "Dash, NES emulation and trace processing time" if suite else "Dash trace time"
    paired = suite and len(runs) == 2
    subtitle = (
        f"Head {runs[0]['revision'][:7]} vs. baseline {runs[1]['revision'][:7]} · Each workload has its own scale"
        if paired
        else (
            f"Revision {runs[0]['revision'][:7]} · One scale for all workloads"
            if suite
            else f"{data['steps']:,} steps per trace"
        )
    )
    origin = 405 if suite else 245
    count = len(runs) if paired else len(rows)
    height = 96 + 48 * len(rows)
    size = 23 if suite else 30
    svg = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="860" height="{height}" viewBox="0 0 860 {height}" role="img" aria-label="Median time per {"workload" if suite else "Dash trace"} in nanoseconds">',
        '<rect width="100%" height="100%" fill="#211b19"/>',
        f'<text x="26" y="43" fill="#e6cda6" font-family="Georgia,serif" font-weight="bold" font-size="{size}">{title}</text>',
        f'<text x="27" y="70" fill="#d4bfa3" font-family="Arial,sans-serif" font-size="17">Median of {SAMPLES * ROUNDS} runs · {subtitle}</text>',
    ]
    for n, col in enumerate(["#c18f45", "#b46233", "#a54636", "#793f49", "#425f65"]):
        svg.append(
            f'<path d="M550 {n * 7 - 28}h80c70 0 70 46 150 46h80" fill="none" stroke="{col}" stroke-width="7"/>'
        )
    summary = [
        "# Checked workloads" if suite else "# Dash trace benchmark",
        "",
        "**TL;DR** All seven workloads passed their output checks, and timings are advisory."
        if suite
        else f"**TL;DR** Both models produced identical positions for every measured {data['steps']:,}-step trace.",
        "",
        *[
            f"- {r['label']} `{r['revision']}`"
            + (" (local changes)" if r.get("dirty") else "")
            for r in runs
        ],
        "",
    ]
    if paired:
        summary += [
            f"Median of {ROUNDS * SAMPLES} runs per revision.",
            "",
            "| Workload | Baseline | Head | Change |",
            "| --- | ---: | ---: | ---: |",
        ]
        for head, base in zip(rows[::2], rows[1::2], strict=True):
            delta = head[2] - base[2]
            change = (
                "Tied"
                if delta == 0
                else f"{abs(delta):,}ns {'longer' if delta > 0 else 'shorter'}"
            )
            summary.append(f"| {head[1]} | {base[2]:,}ns | {head[2]:,}ns | {change} |")
    else:
        summary += ["| Workload | Median | Samples |", "| --- | ---: | ---: |"]
        for _, label, value in rows:
            summary.append(f"| {label} | {value:,}ns | {SAMPLES * ROUNDS} runs |")
    bars = []
    for i, (revision, label, value) in enumerate(rows):
        y = 88 + i * 48
        start = i - i % count
        maximum = max(v for _, _, v in rows[start : start + count])
        width = (645 - origin) * value / maximum
        bar = "█" * round(24 * value / maximum) or "▏"
        bars.append(f"{revision + ' ' + label:38} {bar} {value:,}ns")
        color = "#c18f45" if i % 2 == 0 else "#d4bfa3"
        svg += [
            f'<text x="26" y="{y + 18}" fill="#e6cda6" font-family="Arial,sans-serif" font-size="18">{revision} · {label}</text>',
            f'<rect x="{origin}" y="{y}" width="{width:.4f}" height="24" fill="{color}"/>',
            f'<text x="828" y="{y + 18}" text-anchor="end" fill="#e6cda6" font-family="monospace" font-size="17">{value:,}ns</text>',
        ]
    svg.append("</svg>")
    if suite:
        summary += ["", subtitle, "", "```text", *bars, "```"]
    summary += [
        "",
        "Each process measures 11 samples after 2 warmups. Dash alternates the two models.",
    ]
    if len(runs) == 1:
        summary += [
            "",
            "No comparable base measurement. "
            + data.get("baseline_note", "This run establishes a starting point."),
        ]
    else:
        summary += [
            "",
            "Both revisions ran on the same runner. Times are advisory. A trace mismatch fails the check.",
        ]
        for key, label in variants.items():
            if slower(runs, key):
                summary += [
                    "",
                    f"**Retest {label}.** Its median took longer in all {ROUNDS} comparisons.",
                ]
    return "\n".join(svg) + "\n", "\n".join(summary) + "\n"


def command(root, *args):
    return subprocess.check_output(args, text=True, cwd=root).strip()


def fingerprint(root):
    """The measured implementations may change. The inputs and timers may not."""
    digest = hashlib.sha256()
    for name in (
        "benchmarks/Dash.lean",
        "benchmarks/NES.lean",
        TRACE,
        "infra/benchmarks.py",
    ):
        digest.update(hashlib.sha256((root / name).read_bytes()).digest())
    return digest.hexdigest()


def toolchains(root):
    return {
        "lean": command(root, "lean", "--version"),
        "rust": command(root, "rustc", "--version"),
        "cargo": command(root, "cargo", "--version"),
    }


def compatible(head, base):
    try:
        if fingerprint(base) != fingerprint(head):
            return False
        for name in ("lean-toolchain", "rust-toolchain.toml"):
            if (base / name).read_bytes() != (head / name).read_bytes():
                return False
    except FileNotFoundError:
        return False
    return toolchains(base) == toolchains(head)


def build(root):
    subprocess.run(["lake", "build", "bench-dash", "bench-nes"], cwd=root, check=True)
    output = command(
        root,
        "cargo",
        "build",
        "--locked",
        "--release",
        "-p",
        "lemurs-replay",
        "--example",
        "bench-trace",
        "--message-format=json-render-diagnostics",
    )
    # Copy before building the other revision, even with a shared CARGO_TARGET_DIR.
    rust = root / ".local/benchmarks/bench-trace"
    rust.parent.mkdir(parents=True, exist_ok=True)
    products = [json.loads(line) for line in output.splitlines()]
    [binary] = [
        p["executable"]
        for p in products
        if p.get("executable") and p["target"]["name"] == "bench-trace"
    ]
    shutil.copy2(binary, rust)
    folder = root / ".lake/build/bin"
    return [
        (folder / "bench-dash", 10000, DASH),
        (folder / "bench-nes", None, NES),
        (rust, None, RUST),
    ]


def measure(roots):
    runs = []
    executables = []
    for root, label in zip(roots, ("Head", "Baseline")):
        runs.append(
            {
                "label": label,
                "revision": command(root, "git", "rev-parse", "HEAD"),
                "dirty": bool(command(root, "git", "status", "--porcelain")),
                "samples": [],
            }
        )
        executables.append(build(root))
    for iteration in range(ROUNDS):
        order = range(len(runs)) if iteration % 2 == 0 else reversed(range(len(runs)))
        for i in order:
            groups = [run(*args) for args in executables[i]]
            for rows in zip(*groups, strict=True):
                runs[i]["samples"].append(
                    {k: v for row in rows for k, v in row.items()}
                )
    return runs


def read_history(path):
    """Validate the complete archive before computing any medians."""
    try:
        with gzip.open(path) as stream:
            payload = stream.read(1_000_001)
        if len(payload) > 1_000_000:
            raise ValueError("record exceeds 1 MB")
        return history_record(json.loads(payload), path.name)
    except KeyError as error:
        raise ValueError(f"{path.name}: missing benchmark field {error}") from error
    except (TypeError, ValueError, OSError, EOFError, zlib.error) as error:
        raise ValueError(f"{path.name}: invalid benchmark record ({error})") from error


def nesemu_history(report, revision):
    """Keep continuous playback separate from the original microbenchmarks."""
    frames = report["frames"]
    rounds = report["rounds"]
    headless = report["workload"] == NESEMU_CASES["headless"]
    size = (0, 0) if headless else (256, 240)
    if (
        report["schema"] != 1
        or report["workload"] not in NESEMU_CASES.values()
        or report["commit"] != revision
        or report["dirty"] is not False
        or not re.fullmatch("[0-9a-f]{64}", report["rom_sha256"])
        or type(frames) is not int
        or not 1 <= frames <= 65511
        or type(rounds) is not int
        or not 1 <= rounds <= 31
    ):
        raise ValueError("incompatible NES emulator measurement")
    speeds = {}
    medians = {}
    if not isinstance(report["engines"], list) or not report["engines"]:
        raise ValueError("missing NES emulator samples")
    for engine in report["engines"]:
        name = engine["name"]
        rows = engine["samples"]
        if (
            not isinstance(name, str)
            or not name.strip()
            or name in speeds
            or engine["kind"] not in ("native", "libretro")
            or (headless and engine["kind"] != "native")
            or not re.fullmatch("[0-9a-f]{64}", engine["sha256"])
            or not isinstance(rows, list)
            or len(rows) != rounds
        ):
            raise ValueError("invalid NES engine or missing trial")
        compared = engine.get("compared_frames")
        if name == "BloodNES 3493200":
            if (
                headless
                or engine["kind"] != "native"
                or type(compared) is not int
                or compared != min(600, frames)
            ):
                raise ValueError("missing or invalid BloodNES pixel check")
        elif compared is not None:
            raise ValueError("unexpected NES comparison evidence")
        formats = ("State",) if headless else ("PPU",)
        if engine["kind"] == "libretro":
            formats = ("RGB565", "XRGB8888", "0RGB1555")
        for row in rows:
            if (
                row["name"] != name
                or type(row["elapsed_ns"]) is not int
                or not 0 < row["elapsed_ns"] < 2**64
                or type(row["width"]) is not int
                or type(row["height"]) is not int
                or (row["width"], row["height"]) != size
                or type(row["warmup"]) is not int
                or not 24 <= row["warmup"] <= 64
                or row["warmup"] != rows[0]["warmup"]
                or type(row["audio_frames"]) is not int
                or row["audio_frames"] < 0
                or (row["audio_frames"] > 0) != (engine["kind"] == "libretro")
                or type(row["audio_rate_hz"]) not in (float, int)
                or not 0 <= row["audio_rate_hz"] <= 1_000_000
                or (row["audio_rate_hz"] > 0) != (engine["kind"] == "libretro")
                or row["video_format"] not in formats
                or row["video_format"] != rows[0]["video_format"]
                or row["audio_rate_hz"] != rows[0]["audio_rate_hz"]
            ):
                raise ValueError(f"invalid NES trial for {name}")
        # Keep twice the median as an integer, including half-nanosecond medians.
        times = sorted(row["elapsed_ns"] for row in rows)
        medians[name] = times[(rounds - 1) // 2] + times[rounds // 2]
        speeds[name] = {
            "output": engine["kind"],
            "video_format": rows[0]["video_format"],
            "audio_rate_hz": rows[0]["audio_rate_hz"],
            "sha256": engine["sha256"],
            "frames_per_second": frames * 2_000_000_000 / medians[name],
        }
        if compared is not None:
            speeds[name]["compared_frames"] = compared
    result = {
        "workload": report["workload"],
        "rom_sha256": report["rom_sha256"],
        "cpu": report["cpu"],
        "frames": frames,
        "rounds": rounds,
        "engines": speeds,
    }
    # Only the original standalone scroll format omitted the baseline.
    if "baseline" in report or report["workload"] != NESEMU_CASES["scroll"]:
        baseline = report.get("baseline")
        if (
            baseline != NESEMU_BASELINE
            or baseline not in speeds
            or speeds[baseline]["output"] != "native"
        ):
            raise ValueError("missing or incorrect NES baseline")
        result["baseline"] = baseline
        for name, speed in speeds.items():
            speed["speed_ratio"] = medians[baseline] / medians[name]
    return result


def nesemu_cases_history(reports, revision):
    if not isinstance(reports, dict) or reports.keys() != NESEMU_CASES.keys():
        raise ValueError(
            "expected scroll, background, sprites and headless NES reports"
        )
    cases = {}
    for key, workload in NESEMU_CASES.items():
        report = reports[key]
        if report["workload"] != workload or report.get("baseline") != NESEMU_BASELINE:
            raise ValueError(f"incorrect workload or baseline for NES {key}")
        cases[key] = nesemu_history(report, revision)
    scroll = cases["scroll"]
    for key, case in cases.items():
        if any(case[k] != scroll[k] for k in ("frames", "rounds", "cpu")):
            raise ValueError(f"inconsistent NES {key} frames, rounds or CPU")
    if cases["headless"]["rom_sha256"] != scroll["rom_sha256"]:
        raise ValueError("headless and scroll must use the same cartridge")
    return cases


def history_record(data, filename):
    if (
        data["schema"] != 2
        or data["workload"] != SUITE
        or data["unit"] != "ns"
        or data["cases"] != CASES
        or data["samples_per_invocation"] != SAMPLES
        or data["rounds"] != ROUNDS
        or data["warmups_per_invocation"] != 2
    ):
        raise ValueError("incompatible benchmark format")
    if (
        not re.fullmatch("[0-9a-f]{64}", data["fingerprint"])
        or not datetime.fromisoformat(data["measured_at"]).tzinfo
    ):
        raise ValueError("invalid fingerprint or timestamp")
    for section, fields in {
        "environment": ("system", "machine", "python", "runner"),
        "toolchains": ("lean", "rust", "cargo"),
        "clock": ("lean", "rust"),
        "build": ("lean", "rust"),
    }.items():
        for field in fields:
            value = data[section][field]
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"invalid {section}.{field}")
    runs = data["runs"]
    if not isinstance(runs, list) or len(runs) not in (1, 2):
        raise ValueError("expected head and optional baseline")
    for run, label in zip(runs, ("Head", "Baseline")):
        if (
            run["label"] != label
            or run["dirty"] is not False
            or not re.fullmatch("[0-9a-f]{40}", run["revision"])
        ):
            raise ValueError(f"invalid {label} revision or dirty tree")
        samples = run["samples"]
        if not isinstance(samples, list) or len(samples) != ROUNDS * SAMPLES:
            raise ValueError(f"expected {ROUNDS * SAMPLES} {label} samples")
        for i, row in enumerate(samples, 1):
            if (
                not isinstance(row, dict)
                or row.keys() != CASES.keys()
                or any(type(v) is not int or v <= 0 for v in row.values())
            ):
                raise ValueError(f"invalid {label} sample {i}")
    revision = runs[0]["revision"]
    if not re.fullmatch(revision + r"(-[0-9]+-[0-9]+)?[.]json[.]gz", filename):
        raise ValueError("filename does not match measured revision")
    samples = runs[0]["samples"]
    result = {
        "revision": revision,
        "measured_at": data["measured_at"],
        "workload": data["workload"],
        "fingerprint": data["fingerprint"],
        "environment": data["environment"],
        "toolchains": data["toolchains"],
        "median_ns": {key: statistics.median(s[key] for s in samples) for key in CASES},
    }
    if "nesemu_cases" in data:
        if "nesemu" in data:
            raise ValueError("ambiguous NES benchmark format")
        result["nesemu_cases"] = nesemu_cases_history(data["nesemu_cases"], revision)
    elif "nesemu" in data:
        result["nesemu"] = nesemu_history(data["nesemu"], revision)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=ROOT / ".local/benchmarks")
    parser.add_argument(
        "--base-dir", type=Path, help="Checkout to measure on this machine"
    )
    parser.add_argument(
        "--history", type=Path, nargs="+", help="Print one JSON line per .json.gz asset"
    )
    parser.add_argument(
        "--nesemu",
        type=Path,
        metavar="PATH",
        help="Include one bench-nesemu raw.json or a directory with scroll, "
        "background, sprites and headless reports for the same clean head",
    )
    args = parser.parse_args()
    if args.history:
        for path in args.history:
            try:
                print(json.dumps(read_history(path)))
            except ValueError as error:
                parser.error(str(error))
        return
    roots = [ROOT]
    note = "No base requested."
    if args.base_dir:
        if not args.base_dir.is_dir():
            parser.error("--base-dir must name an existing checkout")
        if compatible(ROOT, args.base_dir):
            roots.append(args.base_dir.resolve())
        else:
            note = "The workload or toolchain changed. This is a first measurement."
    data = {
        "schema": 2,
        "measured_at": datetime.now(UTC).isoformat(),
        "workload": SUITE,
        "cases": CASES,
        "fingerprint": fingerprint(ROOT),
        "toolchains": toolchains(ROOT),
        "build": {"lean": "lake build", "rust": "cargo build --release --locked"},
        "clock": {"lean": "IO.monoNanosNow", "rust": "Instant"},
        "unit": "ns",
        "warmups_per_invocation": 2,
        "samples_per_invocation": SAMPLES,
        "rounds": ROUNDS,
        "environment": {
            "system": platform.system(),
            "machine": platform.machine(),
            "cpu_count": os.cpu_count(),
            "python": platform.python_version(),
            "runner": os.environ.get("ImageOS", "local"),
            "run_id": os.environ.get("GITHUB_RUN_ID"),
            "image_version": os.environ.get("ImageVersion"),
        },
        "runs": measure(roots),
    }
    if args.nesemu:
        revision = data["runs"][0]["revision"]
        try:
            if args.nesemu.is_dir():
                reports = {
                    key: json.loads(
                        (args.nesemu / key / "raw.json").read_text(encoding="utf-8")
                    )
                    for key in NESEMU_CASES
                }
                nesemu_cases_history(reports, revision)
                data["nesemu_cases"] = reports
            else:
                report = json.loads(args.nesemu.read_text(encoding="utf-8"))
                nesemu_history(report, revision)
                data["nesemu"] = report
        except (OSError, KeyError, TypeError, ValueError) as error:
            parser.error(f"--nesemu: {error}")
    if len(roots) == 1:
        data["baseline_note"] = note
    svg, summary = render(data)
    args.out_dir.mkdir(parents=True, exist_ok=True)
    (args.out_dir / "raw.json").write_text(
        json.dumps(data, indent=2) + "\n", encoding="utf-8"
    )
    (args.out_dir / "timing.svg").write_text(svg, encoding="utf-8")
    (args.out_dir / "summary.md").write_text(summary, encoding="utf-8")
    print(summary)


if __name__ == "__main__":
    main()
