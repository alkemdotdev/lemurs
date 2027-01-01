#!/usr/bin/env python3
"""Build the pinned FCEUmm state-only experiment outside the stock tree."""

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
from build_cores import CORES, fetch_source, make_args

SOURCE = CORES["fceumm"]
VERSION = SOURCE.revision[:7]
LABEL = f"FCEUmm (SVN){VERSION} patched"
SCENES = ("scroll", "background", "sprites", "cpu", "dma", "palette", "audio")


def compile_core(root: Path, jobs: int) -> None:
    subprocess.run(
        [
            "make",
            "-s",
            f"-j{jobs}",
            "-f",
            SOURCE.makefile,
            *make_args("fceumm"),
            f"GIT_VERSION={VERSION}",
        ],
        cwd=root,
        check=True,
    )


def link(root: Path, target: Path, *, stock=False, audit=False) -> None:
    cc = "/usr/bin/clang" if sys.platform == "darwin" else "gcc"
    host = BENCH / "direct"
    subprocess.run(
        [
            cc,
            "-std=c11",
            "-O2",
            "-DNDEBUG",
            f'-DENGINE="{LABEL}"',
            '-DMODES="state"',
            *(["-DSTOCK_CONTROL"] if stock else []),
            "-I",
            host,
            "-Isrc",
            "-Isrc/drivers/libretro/libretro-common/include",
            HERE / "state.c",
            HERE / "verify.c" if audit else host / "main.c",
            *sorted((root / "src").rglob("*.o")),
            "-lm",
            "-lz",
            "-o",
            target,
        ],
        cwd=root,
        check=True,
    )


def verify(work: Path, scenes: Path, worker: Path) -> None:
    for scene in SCENES:
        rom = scenes / f"{scene}.nes"
        a, b = (
            subprocess.check_output([work / binary, rom], timeout=60)
            for binary in ("stock", "patched")
        )
        if not a or len(a) != len(b) or len(a) % 629:
            raise ValueError(f"{scene}: incomplete state trace")
        if a != b:
            offset = next(i for i, (x, y) in enumerate(zip(a, b)) if x != y)
            frame, pos = divmod(offset, len(a) // 629)
            raise ValueError(
                f"{scene}: frame {frame + 1}, state byte {pos}: "
                f"stock {a[offset]:02x}, patched {b[offset]:02x}"
            )
        result = json.loads(
            subprocess.check_output([worker, rom, "600", "--state"], timeout=60)
        )
        expected = {
            "name": LABEL,
            "warmup": 29,
            "width": 0,
            "height": 0,
            "video_format": "State",
            "audio_frames": 0,
            "audio_peak": 0,
            "audio_rate_hz": 0,
        }
        if result.pop("elapsed_ns", 0) <= 0 or result != expected:
            raise ValueError(f"{scene}: invalid result {result}")
        print(f"{scene}: 629 matching state samples, no framebuffer writes or audio")


def build(out: Path, jobs: int, scenes: Path | None) -> None:
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out.resolve()) as directory:
        work = Path(directory)
        root = fetch_source("fceumm", work)
        if scenes:
            compile_core(root, jobs)
            link(root, work / "stock", stock=True, audit=True)
            # Rebuild the changed object even on coarse timestamp filesystems.
            (root / "src/ppu.o").unlink()
        subprocess.run(
            ["patch", "-p1", "-i", HERE / "state.patch"], cwd=root, check=True
        )
        compile_core(root, jobs)
        worker = work / "bench-fceumm-patched"
        link(root, worker)
        if scenes:
            link(root, work / "patched", audit=True)
            verify(work, scenes, worker)
        worker.replace(out / worker.name)
        print(
            f"{hashlib.sha256((out / worker.name).read_bytes()).hexdigest()}  {worker.name}"
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--verify", type=Path, metavar="SCENE_DIR")
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    try:
        build(args.out_dir, args.jobs, args.verify)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"FCEUmm build failed: {exc}")
