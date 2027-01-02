#!/usr/bin/env python3
"""Build and check a state-only worker from BloodNES 3493200."""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
BASE = HERE.parents[1]
sys.path.insert(0, str(BASE))
import build_bloodnes as stock

NAME = "bench-bloodnes-patched"
# The patch removes lines by number, so it stays at the source it was written for.
REVISION = "3493200aee26d956253ea4b31cf00a8d5b92d0b1"
SOURCE_SHA256 = "642b5deaee7a8ceed510a4c394e3aecca4893199e944c08bcd46674b7710ed05"
SCENES = ("scroll", "background", "sprites", "cpu", "dma", "palette", "audio")


def state_only(src: Path) -> None:
    """Remove the display sinks. Keep sprite-zero, fetch and timing code intact."""
    video = src / "video.blood"
    if (
        stock.sha256(video)
        != "abd55c5b827d50014ae06c5a040c7ddfcd2797b77673b43e0b3847f8645070d8"
    ):
        raise ValueError("expected the PPU that the state-only patch was written for")
    # Process from the bottom so removing one range cannot shift another.
    lines = video.read_text().splitlines(keepends=True)
    for first, last in [
        (819, 820),  # background-only tile writes
        (817, 817),  # sprite tile output
        (815, 815),  # sprite priority after the visible hit check
        (808, 808),  # palette
        (803, 803),  # grayscale mask
        (797, 798),  # full-tile destination
        (756, 760),  # forced-blank span fill
        (754, 754),  # span emphasis
        (661, 661),  # dot emphasis
        (637, 639),  # scalar palette selection and pixel store
        (635, 635),  # scalar sprite priority after the hit check
    ]:
        del lines[first - 1 : last]
    text = "".join(lines).replace("frame:zeros(61440)", "frame:[]")
    if (
        "frame:[]" not in text
        or "p.frame[" in text
        or "p.frame.items" in text
        or text.count("tint_span(") != 1
    ):
        raise ValueError("unexpected output sink in headless PPU")
    video.write_text(text)


def verify(root: Path, scenes: Path) -> None:
    baseline = root / "control"
    candidate = root / NAME
    for scene in SCENES:
        rom = scenes / f"{scene}.nes"
        if (
            stock.sha256(rom)
            != json.loads((BASE / "example" / scene / "raw.json").read_text())[
                "rom_sha256"
            ]
        ):
            raise ValueError(f"unexpected {scene} cartridge")

        # Compare local non-display state byte for byte, including the frame
        # at interrupt 24. Neither stream is printed, saved or timed.
        expected = subprocess.check_output(
            [baseline, rom, "240", "--verify-video"], timeout=60
        )
        actual = subprocess.check_output(
            [candidate, rom, "240", "--verify-state"], timeout=60
        )
        if not expected or len(expected) % 241 or len(expected) != len(actual):
            raise ValueError(f"{scene}: incomplete state comparison")
        size = len(expected) // 241
        if expected != actual:
            offset = next(i for i, (a, b) in enumerate(zip(expected, actual)) if a != b)
            raise ValueError(
                f"{scene}: state differs at interrupt {24 + offset // size}, "
                f"byte {offset % size}"
            )
        print(f"{scene}: 241 states matched ({len(actual)} bytes)", file=sys.stderr)


def build(root: Path, compiler: Path, scenes: Path | None) -> None:
    home = root / "home"
    home.mkdir()
    env = {
        "HOME": str(home),
        "TMPDIR": str(root),
        "PATH": str(compiler.parent) + os.pathsep + os.environ["PATH"],
    }
    if sys.platform == "darwin":
        env["BLOOD_CC"] = "/usr/bin/clang"
    version = subprocess.check_output([compiler, "--version"], env=env, text=True)
    if version.split()[:2] != ["blood", stock.VERSION]:
        raise ValueError(f"expected Blood {stock.VERSION}, got {version.strip()}")
    stock.fetch(
        f"https://codeload.github.com/AZHenley/bloodnes/tar.gz/{REVISION}",
        SOURCE_SHA256,
        root / "upstream",
    )
    package = root / "package"
    src = package / "src"
    src.mkdir(parents=True)
    upstream = root / "upstream" / f"bloodnes-{REVISION}" / "src"
    for path in upstream.glob("*.blood"):
        if path.name not in ("main.blood", "desktop.blood") and not path.name.endswith(
            "_tests.blood"
        ):
            path.rename(src / path.name)
    shutil.copyfile(BASE / "bloodnes/package.blood", package / "package.blood")
    shutil.copyfile(HERE / "main.blood", src / "main.blood")

    def compile_worker(name: str) -> None:
        subprocess.run(
            [
                compiler,
                "build",
                "bloodnes.main",
                "--release",
                "--opt",
                "3",
                "--lto",
                "full",
                "-o",
                root / name,
            ],
            cwd=package,
            env=env,
            check=True,
        )

    if scenes:
        compile_worker("control")
    state_only(src)
    compile_worker(NAME)
    if scenes:
        verify(root, scenes)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, required=True)
    parser.add_argument("--verify", type=Path, metavar="SCENE_DIR")
    parser.add_argument(
        "--compiler",
        metavar="PATH",
        help=f"use Blood {stock.VERSION} from this path instead of the pinned download",
    )
    args = parser.parse_args()
    if args.out_dir.is_symlink():
        parser.error("choose a real output directory")
    args.out_dir.mkdir(exist_ok=True, parents=True)
    folder = args.out_dir.resolve()
    output = folder / NAME
    if output.exists() or output.is_symlink():
        parser.error(f"refusing to overwrite {output}")
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        root = Path(tmp)
        compiler = stock.compiler_path(
            root, args.compiler or "blood", not args.compiler
        )
        build(root, compiler, args.verify)
        worker = root / NAME
        if (
            worker.is_symlink()
            or not worker.is_file()
            or not os.access(worker, os.X_OK)
        ):
            raise ValueError("Blood did not produce an executable worker")
        output.hardlink_to(worker)
        print(f"{stock.sha256(output)}  {NAME}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, tarfile.TarError, subprocess.SubprocessError) as err:
        sys.exit(f"build patched BloodNES: {err}")
