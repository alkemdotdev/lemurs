#!/usr/bin/env python3
"""Build Nestopia's state-only benchmark without replacing the stock core."""

import argparse
import hashlib
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
BENCH = HERE.parents[1]
HOST = BENCH / "direct"
sys.path.insert(0, str(BENCH))
from build_cores import CORES, fetch_source, make_args

SCENES = ("scroll", "background", "sprites", "cpu", "dma", "palette", "audio")


def build(out: Path, tmp: Path, verify: Path | None) -> None:
    source = CORES["nestopia"]
    root = fetch_source("nestopia", tmp)
    makefile = root / source.makefile
    flags = make_args("nestopia")
    compilers = dict(arg.split("=", 1) for arg in flags)
    revision = source.revision[:7]
    make = ["make", "-s", "-j2", "-f", makefile.name, *flags, f"GIT_VERSION={revision}"]
    core = root / "source/core"
    cxx = [
        compilers["CXX"],
        "-std=c++11",
        "-fno-rtti",
        "-D__LIBRETRO__",
        "-DNST_NO_ZLIB",
        "-DNDEBUG",
        "-O2",
        "-I",
        root / "source",
        "-I",
        HOST,
    ]

    def link(target, *inputs):
        objects = sorted(core.rglob("*.o"))
        if not objects:
            raise ValueError("Nestopia produced no core objects")
        subprocess.run(
            [*cxx, *inputs, *objects, "-lm", "-lz", "-o", target], check=True
        )

    def patch(filename, unit):
        subprocess.run(
            ["patch", "-f", "-F", "0", "-p1", "-i", HERE / filename],
            cwd=root,
            check=True,
        )
        subprocess.run(
            [*make, "-B", f"../source/core/{unit}.o"], cwd=makefile.parent, check=True
        )

    subprocess.run(make, cwd=makefile.parent, check=True)
    if verify:
        link(tmp / "stock", HERE / "control.cpp")

    patch("headless.patch", "NstPpu")
    stub = tmp / "main.o"
    subprocess.run(
        [
            compilers["CC"],
            "-O2",
            "-std=c11",
            f'-DENGINE="Nestopia 2.0.0{revision} patched"',
            '-DMODES="state"',
            "-c",
            HOST / "main.c",
            "-o",
            stub,
        ],
        check=True,
    )
    binary = tmp / "bench-nestopia-patched"
    link(binary, HERE / "state.cpp", stub)

    if verify:
        # Only the probe gets the audio assertion. The timed build uses
        # Nestopia's stock APU with its usual null-sound path.
        patch("verify-audio.patch", "NstApu")
        link(tmp / "probe", HERE / "control.cpp")
        for scene in SCENES:
            rom = verify / f"{scene}.nes"
            stock = subprocess.check_output([tmp / "stock", rom, "stock"], timeout=30)
            probe = subprocess.check_output([tmp / "probe", rom], timeout=30)
            if not stock or stock != probe:
                raise ValueError(
                    f"Nestopia {scene}: stock and patched state traces differ"
                )
            subprocess.run([binary, rom, "600", "--state"], check=True, timeout=30)
            print(
                f"Nestopia {scene}: states and clocks matched for warmup + 600 frames"
            )

    binary.replace(out / binary.name)
    print(
        f"{hashlib.sha256((out / binary.name).read_bytes()).hexdigest()}  {binary.name}"
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, required=True)
    parser.add_argument(
        "--verify",
        type=Path,
        metavar="SCENE_DIR",
        help="Compare all seven local benchmark ROMs against stock",
    )
    args = parser.parse_args()
    out = args.out_dir.resolve()
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        build(out, Path(tmp), args.verify)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"build Nestopia: {error}")
