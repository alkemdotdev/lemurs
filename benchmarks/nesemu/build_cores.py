#!/usr/bin/env python3
"""Fetch, verify and build pinned libretro NES cores locally on macOS or Linux."""

import argparse
import hashlib
import platform
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import NamedTuple

ROOT = Path(__file__).resolve().parents[2]


class Source(NamedTuple):
    repository: str
    revision: str
    archive_sha256: str
    makefile: str


# Each digest covers the complete codeload archive, before extraction.
CORES = {
    "quicknes": Source(
        "QuickNES_Core",
        "a3bcb8f7f30a4480d2ca20ecfcf1ab2fea995ee6",
        "dd5e1515d2b450cc63ddd29a466c9254e4cbebeecd32d5496bfa4a1e29928ffa",
        "Makefile",
    ),
    "fceumm": Source(
        "libretro-fceumm",
        "dac51b8e48afffb0532190972b94e4a5aea7d6f1",
        "bff61a947eb9bc59e90104fce2f0baf04abb55c49fea1f46ed38df2d16503baa",
        "Makefile.libretro",
    ),
    "nestopia": Source(
        "nestopia",
        "f7f5868259ded630f4d6a6cb5837d11425b37864",
        "564da39bdc4883ed003fda312db3e98fa7064b01cb98a703f8b57f31696f5cf1",
        "libretro/Makefile",
    ),
    "mesen": Source(
        "Mesen",
        "db07fcfce64cb09e95b4c61bff39d94c457eeddb",
        "3060a8dc05e27291a3c997a6f823c1969540e54eb7523489f5392a1b9f47a527",
        "Libretro/Makefile",
    ),
}


def build(name: str, destination: Path, jobs: int) -> None:
    source = CORES[name]
    url = f"https://codeload.github.com/libretro/{source.repository}/tar.gz/{source.revision}"
    print(f"Building {name} from {url}", flush=True)
    if sys.platform == "darwin":
        suffix = "dylib"
        compiler = ["platform=osx", "CC=/usr/bin/clang", "CXX=/usr/bin/clang++"]
        if name == "mesen":
            # Upstream defaults to an obsolete i386 universal build on Intel Macs.
            compiler.append(f"ARCHFLAGS=-arch {platform.machine()}")
    else:
        suffix = "so"
        compiler = ["platform=unix", "CC=gcc", "CXX=g++"]
    with tempfile.TemporaryDirectory(dir=destination) as tmp:
        archive = Path(tmp) / "source.tar.gz"
        curl = ["curl", "-q", "-fsS", "--retry", "2", "--max-time", "120"]
        subprocess.run([*curl, "-o", archive, url], check=True)
        observed = hashlib.sha256(archive.read_bytes()).hexdigest()
        if observed != source.archive_sha256:
            raise ValueError(
                f"{name} archive SHA-256 mismatch: expected {source.archive_sha256}, got {observed}"
            )
        subprocess.run(["tar", "-xzf", archive, "-C", tmp], check=True)
        root = Path(tmp) / f"{source.repository}-{source.revision}"
        makefile = root / source.makefile
        # Otherwise the upstream makefiles may embed the parent Lemurs checkout's SHA.
        commit = f"GIT_VERSION={source.revision[:7]}"
        subprocess.run(
            ["make", "-s", f"-j{jobs}", "-f", makefile.name, *compiler, commit],
            cwd=makefile.parent,
            check=True,
        )
        library = makefile.parent / f"{name}_libretro.{suffix}"
        digest = hashlib.sha256(library.read_bytes()).hexdigest()
        library.replace(destination / library.name)
        print(f"{digest}  {library.name}", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cores", nargs="*", help="Default: " + " ".join(CORES))
    parser.add_argument(
        "--jobs", type=int, default=2, help="Parallel compiler jobs (default 2)"
    )
    parser.add_argument(
        "--out-dir", type=Path, default=ROOT / ".local/bench-nesemu/cores"
    )
    args = parser.parse_args()
    if sys.platform not in ("darwin", "linux"):
        parser.error("the pinned source builds require macOS or Linux")
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    for name in args.cores:
        if name not in CORES:
            parser.error(f"unknown core {name!r}, choose from {', '.join(CORES)}")
    args.out_dir.mkdir(parents=True, exist_ok=True)
    for name in args.cores or CORES:
        build(name, args.out_dir.resolve(), args.jobs)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"build_cores: {error}")
