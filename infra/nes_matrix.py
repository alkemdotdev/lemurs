#!/usr/bin/env python3
"""Run all NES diagnostics with the same pinned inputs and trusted local workers."""

import argparse
import json
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

if __package__:
    from . import nes_diagnostics as suite
else:
    import nes_diagnostics as suite

LEMURS = ("lean", *suite.NATIVE)


def check_reports(folder, engines):
    revisions = set()
    for engine in engines:
        for group, expected in (("suite", 68), ("sprites", 16), ("coin", 147)):
            path = folder / group / f"{engine}.json"
            report = json.loads(path.read_text())
            if report["engine"] != engine or report["total"] != expected:
                raise ValueError(f"incorrect engine or count in {path}")
            revisions.add((report["revision"], report["dirty"]))
            if engine in LEMURS:
                rows = report["tests" if group == "coin" else "cases"]
                ids = [row["address" if group == "coin" else "rom"] for row in rows]
                if (
                    report["status"] != "pass"
                    or report["passed"] != expected
                    or len(rows) != expected
                    or len(set(ids)) != expected
                    or any(row["status"] != "pass" for row in rows)
                ):
                    raise ValueError(f"{engine} did not pass every {group} check")
    if len(revisions) != 1:
        raise ValueError("checkout changed while running diagnostics")


def external(args):
    if args.lemurs_only:
        return {}, {}, None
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
    return cores, workers, blood


def collect(args, roms):
    engines = LEMURS if args.lemurs_only else tuple(suite.PROFILES)
    cores, workers, blood = external(args)
    for group in suite.GROUPS:
        entries = suite.cases(group)
        if not args.roms:
            with ThreadPoolExecutor(args.jobs) as pool:
                list(pool.map(lambda item: suite.download(roms, item), entries))
        for engine in engines:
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
            if len(report["cases"]) != len(entries):
                raise ValueError(f"incomplete {group} report for {engine}")
    cmd = [
        sys.executable,
        suite.ROOT / "infra/nes_coin.py",
        args.coin,
        "--out",
        args.out / "coin",
    ]
    if args.lemurs_only:
        cmd.append("--lemurs-only")
    else:
        cmd.extend(
            ["--core", *cores.values(), "--worker-bin", blood, *workers.values()]
        )
    subprocess.run(cmd, check=True)
    check_reports(args.out, engines)
    for engine in LEMURS:
        print(f"{engine} passed 231/231 NES checks")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--coin", type=Path, required=True, help="Original AccuracyCoin.nes"
    )
    parser.add_argument(
        "--lemurs-only",
        action="store_true",
        help="Require all 231 checks on Lean and both Rust engines, without external cores",
    )
    parser.add_argument(
        "--cores",
        type=Path,
        help="Trusted libretro and BloodNES binaries",
    )
    parser.add_argument("--workers", type=Path, help="Trusted Rust worker binaries")
    parser.add_argument("--out", type=Path, required=True, help="New report directory")
    parser.add_argument(
        "--roms",
        type=Path,
        help="Local test cartridge root. By default, fetch pinned public tests once.",
    )
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    if args.lemurs_only and (args.cores or args.workers):
        parser.error("--lemurs-only excludes --cores and --workers")
    if not args.lemurs_only and not (args.cores and args.workers):
        parser.error("supply --cores and --workers or use --lemurs-only")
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
