#!/usr/bin/env python3
"""Run all NES diagnostics with the same pinned inputs and trusted local workers."""

import argparse
import json
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import nes_diagnostics as suite


def collect(args, roms):
    suffix = "dylib" if sys.platform == "darwin" else "so"
    cores = {name: args.cores / f"{name}_libretro.{suffix}" for name in suite.LIBRETRO}
    workers = {
        name: args.workers / ("bench-" + ("xnes" if name == "x-nes" else name))
        for name in suite.WORKERS
    }
    blood = args.cores / "test-bloodnes"
    for file in [blood, *cores.values(), *workers.values()]:
        if not file.is_file():
            raise ValueError(f"missing trusted NES worker: {file}")
    for group in suite.GROUPS:
        entries = suite.cases(group)
        if not args.roms:
            with ThreadPoolExecutor(args.jobs) as pool:
                list(pool.map(lambda item: suite.download(roms, item), entries))
        for engine in suite.PROFILES:
            target = args.out / group / f"{engine}.json"
            cmd = [
                sys.executable,
                suite.ROOT / "infra/nes_diagnostics.py",
                roms,
                "--engine",
                engine,
                "--group",
                group,
                "--report",
                target,
                "--portable",
                "--jobs",
                str(args.jobs),
            ]
            if engine in cores:
                cmd.extend(["--core", cores[engine]])
            if engine in workers:
                cmd.extend(["--worker", workers[engine]])
            if engine == "bloodnes":
                cmd.extend(["--bloodnes", blood])
            print(f"{group} · {engine}", flush=True)
            process = subprocess.run(cmd, check=False)
            if not target.is_file():
                raise ValueError(f"missing report for {engine}")
            report = json.loads(target.read_text())
            if report["status"] not in ("pass", "failed") or process.returncode != int(
                report["status"] != "pass"
            ):
                raise ValueError(f"could not run {group} on {engine}")
            if len(report["cases"]) != len(entries) or (
                engine == "lean" and report["status"] != "pass"
            ):
                raise ValueError(
                    f"incomplete suite or reference regression for {engine}"
                )
    subprocess.run(
        [
            sys.executable,
            suite.ROOT / "infra/nes_coin.py",
            args.coin,
            "--out",
            args.out / "coin",
            "--core",
            *cores.values(),
            "--worker-bin",
            blood,
            *workers.values(),
        ],
        check=True,
    )
    reports = [json.loads(p.read_text()) for p in args.out.glob("*/*.json")]
    if (
        len(reports) != len(suite.PROFILES) * 3
        or len({(r["revision"], r["dirty"]) for r in reports}) != 1
    ):
        raise ValueError(
            "missing reports or checkout changed while running diagnostics"
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--coin", type=Path, required=True, help="Original AccuracyCoin.nes"
    )
    parser.add_argument(
        "--cores",
        type=Path,
        required=True,
        help="Trusted libretro and BloodNES binaries",
    )
    parser.add_argument(
        "--workers", type=Path, required=True, help="Trusted Rust worker binaries"
    )
    parser.add_argument("--out", type=Path, required=True, help="New report directory")
    parser.add_argument(
        "--roms",
        type=Path,
        help="Local test cartridge root. By default, fetch pinned public tests once.",
    )
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    if not 1 <= args.jobs <= 8:
        parser.error("expected 1 to 8 workers")
    args.out.mkdir(parents=True)
    with tempfile.TemporaryDirectory() as tmp:
        collect(args, args.roms or Path(tmp))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f"nes_matrix: {exc}")
