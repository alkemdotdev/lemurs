#!/usr/bin/env python3
"""Build the patched NES workers separately and require the seven stock controls."""

import argparse
import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
GROUPS = ("blood", "fceumm", "mesen", "nestopia", "rust", "monsoon")
SCENES = ("scroll", "background", "sprites", "cpu", "dma", "palette", "audio")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out-dir", required=True, type=Path, help="New worker directory"
    )
    parser.add_argument(
        "--group", action="append", choices=GROUPS, help="Build a subset"
    )
    args = parser.parse_args()
    output = args.out_dir.resolve()
    if output.exists():
        parser.error("choose a new directory for patched workers")
    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["lake", "build", "bench-nesemu-lean"], cwd=ROOT, check=True)
    lean = ROOT / ".lake/build/bin/bench-nesemu-lean"
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        scenes = Path(temp) / "scenes"
        workers = Path(temp) / "workers"
        scenes.mkdir()
        workers.mkdir()
        for scene in SCENES:
            image = scenes / f"{scene}.nes"
            subprocess.run([lean, "image", scene, image], cwd=ROOT, check=True)
            stock = json.loads(
                (HERE.parent / "example" / scene / "raw.json").read_text()
            )
            if hashlib.sha256(image.read_bytes()).hexdigest() != stock["rom_sha256"]:
                raise ValueError(f"{scene}: the stock and patched cartridges differ")
        for group in dict.fromkeys(args.group or GROUPS):
            print(f"Checking {group} against the pinned source", flush=True)
            subprocess.run(
                [
                    sys.executable,
                    HERE / group / "build.py",
                    "--out-dir",
                    workers,
                    "--verify",
                    scenes,
                ],
                check=True,
                cwd=ROOT,
            )
        workers.rename(output)


if __name__ == "__main__":
    main()
