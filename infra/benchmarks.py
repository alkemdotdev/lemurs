#!/usr/bin/env python3
"""Run paired Dash traces and produce a local CI artifact and summary."""

import argparse
import json
import os
import platform
import re
import statistics
import subprocess
from pathlib import Path

SAMPLES = 11
ROUNDS = 3


def run(executable, steps):
    result = subprocess.run(
        [executable, str(steps)],
        capture_output=True,
        text=True,
        check=True,
        timeout=300,
    )
    lines = result.stdout.splitlines()
    if len(lines) != SAMPLES:
        raise ValueError("benchmark must emit exactly 11 samples")
    samples = []
    for line in lines:
        if not re.fullmatch(r"[1-9][0-9]* [1-9][0-9]*", line):
            raise ValueError("invalid timing sample")
        full, specialized = map(int, line.split())
        samples.append({"full_ns": full, "specialized_ns": specialized})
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
    variants = [("full_ns", "Full"), ("specialized_ns", "Specialized")]
    rows = [
        (r["label"], label, statistics.median(s[key] for s in r["samples"]))
        for r in runs
        for key, label in variants
    ]
    maximum = max(v for _, _, v in rows)
    height = 96 + 48 * len(rows)
    svg = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="860" height="{height}" viewBox="0 0 860 {height}" role="img" aria-label="Median time per Dash trace in nanoseconds">',
        '<rect width="100%" height="100%" fill="#211b19"/>',
        '<text x="26" y="43" fill="#e6cda6" font-family="Georgia,serif" font-weight="bold" font-size="30">Dash trace time</text>',
        f'<text x="27" y="70" fill="#d4bfa3" font-family="Arial,sans-serif" font-size="17">Median of {SAMPLES * ROUNDS} runs · {data["steps"]:,} steps per trace</text>',
    ]
    for n, col in enumerate(["#c18f45", "#b46233", "#a54636", "#793f49", "#425f65"]):
        svg.append(
            f'<path d="M550 {n * 7 - 28}h80c70 0 70 46 150 46h80" fill="none" stroke="{col}" stroke-width="7"/>'
        )
    summary = [
        "# Dash trace benchmark",
        "",
        f"**TL;DR** Both models produced identical positions for every measured {data['steps']:,}-step trace.",
        "",
        "| Revision | Trace | Median | Samples |",
        "| --- | --- | ---: | ---: |",
    ]
    for i, (revision, label, value) in enumerate(rows):
        y = 88 + i * 48
        width = 400 * value / maximum
        color = "#c18f45" if i % 2 == 0 else "#d4bfa3"
        svg += [
            f'<text x="26" y="{y + 18}" fill="#e6cda6" font-family="Arial,sans-serif" font-size="18">{revision} · {label}</text>',
            f'<rect x="245" y="{y}" width="{width:.4f}" height="24" fill="{color}"/>',
            f'<text x="828" y="{y + 18}" text-anchor="end" fill="#e6cda6" font-family="monospace" font-size="17">{value:,}ns</text>',
        ]
        summary.append(
            f"| {revision} | {label} | {value:,}ns | {SAMPLES * ROUNDS} runs |"
        )
    svg.append("</svg>")
    summary += ["", "```text"]
    for rev, name, value in rows:
        bar = "█" * round(32 * value / maximum) or "▏"
        summary.append(f"{rev + ' ' + name:22} {bar} {value:,}ns")
    summary += [
        "```",
        "",
        "Each run alternates which model goes first. Each process measures 11 pairs after 2 warmups.",
    ]
    if len(runs) == 1:
        summary += [
            "",
            "No comparable base measurement. This run establishes a starting point.",
        ]
    else:
        summary += [
            "",
            "Both revisions ran on the same runner. Times are advisory. A trace mismatch fails the check.",
        ]
        for key, label in variants:
            if slower(runs, key):
                summary += [
                    "",
                    f"**Retest the {label.lower()} trace.** Its median took longer in all {ROUNDS} comparisons.",
                ]
    return "\n".join(svg) + "\n", "\n".join(summary) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--head", required=True)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--out-dir", required=True, type=Path)
    parser.add_argument("--baseline")
    parser.add_argument("--baseline-revision")
    parser.add_argument("--steps", type=int, default=10000)
    args = parser.parse_args()
    if bool(args.baseline) != bool(args.baseline_revision):
        parser.error("--baseline and --baseline-revision must be supplied together")
    if not 1 <= args.steps <= 100000:
        parser.error("--steps must be between 1 and 100000")
    for revision in [args.revision] + (
        [args.baseline_revision] if args.baseline else []
    ):
        if not re.fullmatch(r"[0-9a-f]{40}", revision):
            parser.error("revisions must be full lowercase Git SHA-1s")
    runs = [{"label": "Head", "revision": args.revision, "samples": []}]
    executables = [args.head]
    if args.baseline:
        runs.append(
            {"label": "Baseline", "revision": args.baseline_revision, "samples": []}
        )
        executables.append(args.baseline)
    for iteration in range(ROUNDS):
        order = range(len(runs)) if iteration % 2 == 0 else reversed(range(len(runs)))
        for i in order:
            runs[i]["samples"].extend(run(executables[i], args.steps))
    data = {
        "schema": 1,
        "workload": "toy/dash-v1",
        "lean_toolchain": (Path(__file__).resolve().parents[1] / "lean-toolchain")
        .read_text()
        .strip(),
        "clock": "Lean IO.monoNanosNow",
        "unit": "ns",
        "steps": args.steps,
        "warmups_per_invocation": 2,
        "samples_per_invocation": SAMPLES,
        "environment": {
            "system": platform.system(),
            "machine": platform.machine(),
            "cpu_count": os.cpu_count(),
            "python": platform.python_version(),
        },
        "runs": runs,
    }
    svg, summary = render(data)
    args.out_dir.mkdir(parents=True, exist_ok=True)
    (args.out_dir / "raw.json").write_text(
        json.dumps(data, indent=2) + "\n", encoding="utf-8"
    )
    (args.out_dir / "timing.svg").write_text(svg, encoding="utf-8")
    (args.out_dir / "summary.md").write_text(summary, encoding="utf-8")


if __name__ == "__main__":
    main()
