#!/usr/bin/env python3
"""Collect one AccuracyCoin report per trusted engine, from a fresh boot each time."""

import argparse
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "image", type=Path, help="Local copy of the pinned AccuracyCoin.nes"
    )
    parser.add_argument("--out", type=Path, required=True, help="New report directory")
    parser.add_argument(
        "--worker-bin",
        nargs="+",
        type=Path,
        default=[],
        help="Trusted external workers, including test-bloodnes",
    )
    parser.add_argument(
        "--core", nargs="+", type=Path, default=[], help="Trusted libretro libraries"
    )
    parser.add_argument(
        "--lemurs-only", action="store_true", help="Only check the three Lemurs engines"
    )
    args = parser.parse_args()
    if args.lemurs_only and (args.core or args.worker_bin):
        parser.error("--lemurs-only excludes external engines")
    if args.out.exists():
        parser.error("--out must be a new directory")
    subprocess.run(["lake", "build", "nes-accuracy"], check=True, cwd=ROOT)
    engines = [
        ("lean", ROOT / ".lake/build/bin/nes-accuracy"),
        ("native",),
        ("event-driven",),
    ]
    if not args.lemurs_only:
        engines.append(("tetanes",))
    engines.extend(("libretro", lib.resolve()) for lib in args.core)
    engines.extend(("worker", exe.resolve()) for exe in args.worker_bin)
    command = [
        "cargo",
        "run",
        "--locked",
        "--release",
        "-q",
        "-p",
        "bench-nesemu",
        "--bin",
        "nes-coin",
        "--",
        args.image.resolve(),
        "--out",
    ]
    reports = {}
    # Write only after all engines finish, so each run sees the same checkout.
    with tempfile.TemporaryDirectory() as tmp:
        for index, engine in enumerate(engines):
            target = Path(tmp) / f"{index}.json"
            result = subprocess.run(
                [*command, target, *engine], check=False, timeout=600, cwd=ROOT
            )
            if not target.is_file():
                raise ValueError(f"{engine[0]} did not produce a report")
            row = json.loads(target.read_text())
            key = row["engine"]
            if not re.fullmatch("[a-z0-9-]+", key) or key in reports:
                raise ValueError(f"invalid or duplicate engine name {key!r}")
            if result.returncode != (0 if row["status"] == "pass" else 1):
                raise ValueError(f"{key} returned an inconsistent exit code")
            reports[key] = row
    if (
        len({(r["revision"], r["dirty"], r["rom_sha256"]) for r in reports.values()})
        != 1
    ):
        raise ValueError("different checkout or cartridge during comparison")
    args.out.mkdir(parents=True)
    for name, row in reports.items():
        (args.out / f"{name}.json").write_text(json.dumps(row, indent=2) + "\n")
    # A measurement may find genuine failures in another emulator. The Lean
    # and Rust gates stay strict even when comparing external engines.
    return int(
        any(reports[name]["status"] != "pass" for name in ("lean", "native", "event-driven"))
    )


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f"nes_coin: {exc}")
