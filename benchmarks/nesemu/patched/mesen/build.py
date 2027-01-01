#!/usr/bin/env python3
"""Build a separate silent Mesen worker and optionally compare it with stock."""

import argparse
import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
BENCH = HERE.parents[1]
sys.path.insert(0, str(BENCH))
import build_cores

SCENES = ("scroll", "background", "sprites", "cpu", "dma", "palette", "audio")
NAME = "Mesen 0.9.9 patched"
BINARY = "bench-mesen-patched"


def verify(stock: Path, patched: Path, worker: Path, scenes: Path) -> None:
    """Use fresh processes and compare every byte. Never time these checks."""
    for scene in SCENES:
        image = scenes / f"{scene}.nes"
        for mode, stride in (("state", 0), ("raw", 1), ("rgb", 4)):
            baseline, trial = (
                subprocess.check_output([exe, image, mode], timeout=30)
                for exe in (stock, patched)
            )
            frame_size = 17 * 8 + 2048 + 256 * 240 * stride
            if len(baseline) != 60 * frame_size or len(trial) != len(baseline):
                raise ValueError(f"{scene} {mode}: incomplete observation")
            if baseline != trial:
                offset = next(
                    i for i, (a, b) in enumerate(zip(baseline, trial)) if a != b
                )
                raise ValueError(
                    f"{scene} {mode}: first difference on frame {offset // frame_size + 1}, "
                    f"byte {offset % frame_size}"
                )
            args = [] if mode == "raw" else [f"--{mode}"]
            sample = json.loads(
                subprocess.check_output([worker, image, "60", *args], timeout=30)
            )
            if sample["audio_frames"] or sample["name"] != NAME:
                raise ValueError(f"{scene} {mode}: invalid timing worker")
        print(f"{NAME}: {scene} matched stock for 60 frames in all three modes")


def build(out: Path, jobs: int, scenes: Path | None) -> None:
    out.mkdir(parents=True, exist_ok=True)
    direct = BENCH / "direct"
    source = build_cores.CORES["mesen"]
    with tempfile.TemporaryDirectory(dir=out) as temporary:
        tmp = Path(temporary)
        root = build_cores.fetch_source("mesen", tmp)
        retro = root / Path(source.makefile).parent
        compiler = build_cores.make_args("mesen")
        flags = dict(item.split("=", 1) for item in compiler)
        make = [
            "make",
            "-s",
            f"-j{jobs}",
            *compiler,
            f"GIT_VERSION={source.revision[:7]}",
        ]
        # Only these translation units differ. Keep the original object files
        # for the control build before applying the patch to the temporary tree.
        original = {}
        if scenes:
            files = ["../Core/PPU.o", "../Core/SoundMixer.o"]
            subprocess.run([*make, *files], cwd=retro, check=True)
            for path in files:
                obj = (retro / path).resolve()
                original[obj] = obj.replace(tmp / obj.name)

        subprocess.run(
            ["patch", "-p1", "-F", "0", "-i", HERE / "output.patch"],
            cwd=root,
            check=True,
        )
        subprocess.run(make, cwd=retro, check=True)
        objects = sorted(
            obj
            for part in ("Core", "Utilities", "SevenZip")
            for obj in (root / part).rglob("*.o")
        )
        stub = tmp / "main.o"
        subprocess.run(
            [
                flags["CC"],
                "-std=c11",
                "-O2",
                f'-DENGINE="{NAME}"',
                '-DMODES="raw rgb state"',
                "-c",
                direct / "main.c",
                "-o",
                stub,
            ],
            check=True,
        )
        link = [
            flags["CXX"],
            "-O3",
            "-flto",
            "-std=c++11",
            "-DLIBRETRO",
            "-pthread",
            "-I",
            direct,
            "-I",
            retro,
        ]
        binary = tmp / BINARY
        subprocess.run(
            [*link, HERE / "mesen.cpp", stub, *objects, "-lm", "-o", binary], check=True
        )
        if scenes:
            control = tmp / "stock"
            candidate = tmp / "patched"
            stock_objects = [original.get(obj, obj) for obj in objects]
            subprocess.run(
                [
                    *link,
                    "-DLEMURS_STOCK",
                    HERE / "check.cpp",
                    *stock_objects,
                    "-lm",
                    "-o",
                    control,
                ],
                check=True,
            )
            subprocess.run(
                [*link, HERE / "check.cpp", *objects, "-lm", "-o", candidate],
                check=True,
            )
            verify(control, candidate, binary, scenes)
        print(f"{hashlib.sha256(binary.read_bytes()).hexdigest()}  {BINARY}")
        binary.replace(out / BINARY)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, required=True)
    parser.add_argument("--verify", type=Path, metavar="SCENE_DIR")
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("expected a positive job count")
    try:
        build(args.out_dir.resolve(), args.jobs, args.verify)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"build_mesen_patched: {error}")
