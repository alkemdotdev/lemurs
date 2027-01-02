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
NESEMU_LEGACY = ("scroll", "background", "sprites", "headless")
NESEMU_CASES = ("scroll", "background", "sprites", "cpu", "dma", "palette", "audio")
NESEMU_MODES = ("state", "raw", "rgb", "av")
NESEMU_ACCELERATORS = {"Lemurs native", "Lemurs event-driven"}
NESEMU_BUILTINS = {NESEMU_BASELINE, "Lemurs Lean", *NESEMU_ACCELERATORS}
# An archived record keeps the BloodNES revision that it measured.
BLOODNES = re.compile("BloodNES [0-9a-f]{7}")
RGB_FORMATS = ("RGB565", "RGB888", "0RGB1555", "XRGB8888", "RGBA8888")
# Seven scenes, four outputs and up to 31 rounds can exceed the old 1 MB limit.
MAX_HISTORY_BYTES = 8_000_000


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
    title = (
        "Dash, NES emulation and trace processing time" if suite else "Dash trace time"
    )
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
            payload = stream.read(MAX_HISTORY_BYTES + 1)
        if len(payload) > MAX_HISTORY_BYTES:
            raise ValueError(f"record exceeds {MAX_HISTORY_BYTES} bytes")
        return history_record(json.loads(payload), path.name)
    except KeyError as error:
        raise ValueError(f"{path.name}: missing benchmark field {error}") from error
    except (TypeError, ValueError, OSError, EOFError, zlib.error) as error:
        raise ValueError(f"{path.name}: invalid benchmark record ({error})") from error


def nesemu_audio_matches(report, row, mode):
    samples = row["audio_frames"]
    rate = row["audio_rate_hz"]
    peak = row.get("audio_peak") if report["schema"] == 2 else 0
    if (
        type(samples) is not int
        or type(rate) not in (int, float)
        or type(peak) is not int
        or not 0 <= peak <= 32768
    ):
        return False
    if mode != "av":
        return samples == rate == peak == 0
    if report["schema"] == 1:
        return 0 < samples < 2**64 and 0 < rate <= 1_000_000
    # Match Entry::record. A partial 48kHz buffer can straddle a frame.
    target = report["frames"] * 799
    return (
        rate == 48000
        and samples > 0
        and abs(samples - target) <= target // 100 + 1024
        and (peak > 0) == (report["workload"] == "ntsc-audio-v1")
    )


def nesemu_twice_median(report, engine, mode):
    """Check output at every repetition, including the untimed warmup alignment."""
    name = engine["name"]
    rows = engine["samples"]
    size = (0, 0) if mode == "state" else (256, 240)
    formats = {"state": ("State",), "raw": ("PPU",)}.get(mode, RGB_FORMATS)
    if len(rows) != report["rounds"]:
        raise ValueError(f"missing NES trial for {name} ({mode})")
    for i, row in enumerate(rows, 1):
        if (
            not isinstance(row, dict)
            or row["name"] != name
            or type(row["elapsed_ns"]) is not int
            or not 0 < row["elapsed_ns"] < 2**64
            or type(row["width"]) is not int
            or type(row["height"]) is not int
            or (row["width"], row["height"]) != size
            or type(row["warmup"]) is not int
            or not 24 <= row["warmup"] <= 64
            or row["warmup"] != rows[0]["warmup"]
            or row["video_format"] not in formats
            or row["video_format"] != rows[0]["video_format"]
            or not nesemu_audio_matches(report, row, mode)
            or row["audio_rate_hz"] != rows[0]["audio_rate_hz"]
        ):
            raise ValueError(f"invalid NES trial {i} for {name} ({mode})")
    # Twice the median preserves half-nanosecond medians for even round counts.
    times = sorted(row["elapsed_ns"] for row in rows)
    return times[(len(times) - 1) // 2] + times[len(times) // 2]


def nesemu_cell(report, engine, mode):
    """A failed or unsupported cell has an explanation, never a speed."""
    name = engine["name"]
    rows = engine["samples"]
    matrix = report["schema"] == 2
    result = {"output": engine["kind"], "sha256": engine["sha256"]}
    if matrix:
        status = engine.get("status")
        result["status"] = status
        if "libretro_sha256" in engine:
            result["libretro_sha256"] = engine["libretro_sha256"]
        if status != "measured":
            # Early schema 2 accelerators tracked timing without producing PCM.
            no_mixer = (
                not report.get("native_audio")
                and name in NESEMU_ACCELERATORS
                and mode == "av"
                and status in ("unsupported", "unavailable")
            )
            if name in NESEMU_BUILTINS and not no_mixer:
                raise ValueError(
                    f"missing required NES measurement for {name} ({mode})"
                )
            reason = engine.get("reason")
            if (
                status not in ("failed", "inconclusive", "unsupported", "unavailable")
                or not isinstance(reason, str)
                or not reason.strip()
                or rows
                or "compared_frames" in engine
            ):
                raise ValueError(f"invalid unmeasured NES result for {name} ({mode})")
            return {**result, "reason": reason}, None
        if "reason" in engine:
            raise ValueError(
                f"unexpected reason on NES measurement for {name} ({mode})"
            )

    bloodnes = BLOODNES.fullmatch(name)
    if mode == "raw" and (bloodnes or "libretro_sha256" in engine):
        compared = engine.get("compared_frames")
        if type(compared) is not int or compared != min(600, report["frames"]):
            label = "BloodNES" if bloodnes else name
            raise ValueError(f"missing or invalid {label} pixel check")
        result["compared_frames"] = compared
    elif "compared_frames" in engine or (not matrix and bloodnes):
        raise ValueError("unexpected NES comparison evidence")

    median = nesemu_twice_median(report, engine, mode)
    result["video_format"] = rows[0]["video_format"]
    result["audio_rate_hz"] = rows[0]["audio_rate_hz"]
    result["frames_per_second"] = report["frames"] * 2_000_000_000 / median
    if matrix:
        result["audio_peak"] = max(row["audio_peak"] for row in rows)
    return result, median


def with_current_names(report):
    """Read an archived record under the engine names of today.

    The archive never changes, but an engine can get a new name. TetaNES and both
    Rust engines share one executable. If it holds exactly one name that is unknown
    today and one of today's engines is missing, both are the same engine.
    """
    engines = report["engines"]
    host = {e["sha256"] for e in engines if e["name"] == NESEMU_BASELINE}
    former = {e["name"] for e in engines if e["sha256"] in host} - NESEMU_BUILTINS
    missing = NESEMU_ACCELERATORS - {e["name"] for e in engines}
    if len(former) != 1 or len(missing) != 1:
        return report
    [old], [new] = former, missing

    def rename(row):
        return {**row, "name": new} if row["name"] == old else row

    engines = [
        {**rename(e), "samples": [rename(row) for row in e["samples"]]} for e in engines
    ]
    return {**report, "engines": engines}


def nesemu_history(report, revision):
    """Group trials by scene and output before looking up a baseline."""
    schema = report["schema"]
    matrix = schema == 2
    scenes = NESEMU_CASES if matrix else NESEMU_LEGACY
    if (
        type(schema) is not int
        or schema not in (1, 2)
        or (
            "native_audio" in report
            and (not matrix or report["native_audio"] is not True)
        )
        or report["workload"] not in {f"ntsc-{key}-v1" for key in scenes}
        or report["commit"] != revision
        or report["dirty"] is not False
        or not re.fullmatch("[0-9a-f]{64}", report["rom_sha256"])
        or type(report["frames"]) is not int
        or not 1 <= report["frames"] <= 65511
        or type(report["rounds"]) is not int
        or not 1 <= report["rounds"] <= 31
        or not isinstance(report["engines"], list)
        or not report["engines"]
    ):
        raise ValueError("incompatible NES emulator measurement")
    report = with_current_names(report)
    if matrix:
        for field in ("cpu", "platform", "rustc", "lean"):
            value = report.get(field)
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"missing NES {field}")
    modes = {}
    identities = {}
    companions = {}
    binaries = {}
    medians = {}
    for engine in report["engines"]:
        name = engine["name"]
        kind = engine["kind"]
        if matrix:
            mode = engine.get("mode")
        elif report["workload"] == "ntsc-headless-v1":
            mode = "state"
        else:
            mode = "av" if kind == "libretro" else "raw"
        if (
            not isinstance(name, str)
            or not name.strip()
            or mode not in NESEMU_MODES
            or kind not in ("native", "libretro", "worker")
            or (
                not matrix
                and (kind == "worker" or (kind == "libretro" and mode != "av"))
            )
            or (
                (name in NESEMU_BUILTINS or BLOODNES.fullmatch(name))
                and kind != "native"
            )
            or not isinstance(engine["samples"], list)
            or not isinstance(engine["sha256"], str)
            or not re.fullmatch("[0-9a-f]{64}", engine["sha256"])
        ):
            raise ValueError("invalid NES engine or mode")
        group = modes.setdefault(mode, {})
        if name in group or (not matrix and name in identities):
            raise ValueError(f"duplicate NES engine {name} ({mode})")
        # Direct hosts share their paired library's engine identity but have
        # their own executable. Either mode can appear first or stand alone.
        digest = engine["sha256"]
        identity = (kind, digest)
        if "libretro_sha256" in engine:
            library = engine["libretro_sha256"]
            if (
                not matrix
                or kind != "worker"
                or mode not in ("raw", "rgb")
                or engine.get("status") not in ("measured", "failed")
                or not isinstance(library, str)
                or not re.fullmatch("[0-9a-f]{64}", library)
                or library == digest
                or companions.setdefault(name, digest) != digest
            ):
                raise ValueError(f"invalid NES companion for {name} ({mode})")
            identity = ("libretro", library)
        if identities.setdefault(name, identity) != identity:
            raise ValueError(f"changed NES engine binary for {name} ({mode})")
        if matrix:
            # Native, event-driven and TetaNES share one Rust host. Optional
            # binaries (including companion hosts) belong to one engine only.
            for binary in {digest, identity[1]}:
                owner = binaries.setdefault(binary, name)
                if name != owner and not {owner, name} <= NESEMU_BUILTINS:
                    raise ValueError(f"duplicate NES binary for {owner} and {name}")
        group[name], medians[mode, name] = nesemu_cell(report, engine, mode)

    result = {
        key: report[key]
        for key in ("workload", "rom_sha256", "cpu", "frames", "rounds")
    }
    if matrix:
        missing = NESEMU_BUILTINS.difference(identities)
        if missing:
            raise ValueError(f"missing NES engines: {', '.join(sorted(missing))}")
        for mode, group in modes.items():
            absent = identities.keys() - group.keys()
            if absent:
                raise ValueError(
                    f"missing NES {mode} results: {', '.join(sorted(absent))}"
                )
        result["modes"] = modes
        if report.get("native_audio"):
            result["native_audio"] = True
    else:
        # Retain the original flat readback shape for schema 1.
        result["engines"] = {k: v for group in modes.values() for k, v in group.items()}

    # Early single-scene archives had no baseline. Legacy libretro trials
    # also lack a TetaNES baseline for RGB with audio. Never mix outputs.
    if matrix or "baseline" in report or report["workload"] != "ntsc-scroll-v1":
        if (
            report.get("baseline") != NESEMU_BASELINE
            or NESEMU_BASELINE not in identities
        ):
            raise ValueError("missing or incorrect NES baseline")
        result["baseline"] = NESEMU_BASELINE
        for mode, group in modes.items():
            reference = medians.get((mode, NESEMU_BASELINE))
            if reference is None:
                continue
            for name, speed in group.items():
                if (median := medians[mode, name]) is not None:
                    speed["speed_ratio"] = reference / median
    return result


def nesemu_cases_history(reports, revision):
    if not isinstance(reports, dict) or "scroll" not in reports:
        raise ValueError("missing NES scroll report")
    schema = reports["scroll"]["schema"]
    scenes = NESEMU_CASES if schema == 2 else NESEMU_LEGACY
    if reports.keys() != set(scenes):
        raise ValueError(f"expected NES cases {', '.join(scenes)}")
    cases = {}
    for key in scenes:
        report = reports[key]
        if (
            report["schema"] != schema
            or report["workload"] != f"ntsc-{key}-v1"
            or report.get("baseline") != NESEMU_BASELINE
        ):
            raise ValueError(f"incorrect workload or baseline for NES {key}")
        try:
            cases[key] = nesemu_history(report, revision)
        except ValueError as exc:
            raise ValueError(f"NES {key}: {exc}") from exc
        fields = (
            "frames",
            "rounds",
            "cpu",
            "platform",
            "rustc",
            "lean",
            "native_audio",
        )
        if any(report.get(k) != reports["scroll"].get(k) for k in fields):
            raise ValueError(f"inconsistent NES {key} measurements")
        if schema == 2:
            groups = cases[key]["modes"]
            if groups.keys() != set(NESEMU_MODES):
                raise ValueError(f"missing NES {key} output mode")
            for mode, group in groups.items():
                reference = cases["scroll"]["modes"][mode]
                if group.keys() != reference.keys() or any(
                    row.get(field) != reference[name].get(field)
                    for name, row in group.items()
                    for field in ("output", "sha256", "libretro_sha256")
                ):
                    raise ValueError(
                        f"inconsistent NES {key} engine set or binaries ({mode})"
                    )
    if schema == 1 and cases["headless"]["rom_sha256"] != cases["scroll"]["rom_sha256"]:
        raise ValueError("headless and scroll must use the same cartridge")
    if schema == 2 and len({case["rom_sha256"] for case in cases.values()}) != len(
        scenes
    ):
        raise ValueError("each NES scene must use a distinct cartridge")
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
        help="Include one bench-nesemu raw.json or all scene reports from the same clean head",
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
                    key: json.loads(path.read_text(encoding="utf-8"))
                    for key in (*NESEMU_CASES, "headless")
                    if (path := args.nesemu / key / "raw.json").is_file()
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
