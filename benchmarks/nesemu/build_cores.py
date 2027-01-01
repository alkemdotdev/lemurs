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


def direct_host(name: str, root: Path, digest: str, destination: Path) -> None:
    """Use the same compiled objects and pin the sibling library in the worker."""
    host = Path(__file__).resolve().parent / "direct"
    profiles = {
        "quicknes": ("QuickNES 1.0-WIP", "raw"),
        "fceumm": ("FCEUmm (SVN)", "raw rgb"),
        "nestopia": ("Nestopia 2.0.0", "raw rgb"),
    }
    if name not in profiles:
        return
    label, modes = profiles[name]
    label += CORES[name].revision[:7]
    cc, cxx = (
        ("/usr/bin/clang", "/usr/bin/clang++")
        if sys.platform == "darwin"
        else ("gcc", "g++")
    )
    stub = root.parent / "main.o"
    subprocess.run(
        [
            cc,
            "-O2",
            "-std=c11",
            f'-DENGINE="{label}"',
            f'-DMODES="{modes}"',
            f'-DLIBRARY_HASH="{digest}"',
            "-c",
            host / "main.c",
            "-o",
            stub,
        ],
        check=True,
    )
    output = destination / f"bench-{name}"
    if name == "quicknes":
        objects = sorted((root / "nes_emu").glob("*.o"))
        link = [
            cc,
            "-std=c11",
            "-D__LIBRETRO__",
            "-DHAVE_HDPACK",
            "-I.",
            "-I./nes_emu",
            "-I./libretro",
            "-I./libretro/libretro-common/include",
            host / "quicknes.c",
        ]
    elif name == "fceumm":
        objects = sorted((root / "src").rglob("*.o"))
        link = [
            cc,
            "-std=c11",
            "-I./src",
            "-I./src/drivers/libretro/libretro-common/include",
            host / "fceumm.c",
        ]
    else:
        objects = sorted((root / "source/core").rglob("*.o"))
        link = [
            cxx,
            "-std=c++11",
            "-fno-rtti",
            "-D__LIBRETRO__",
            "-DNST_NO_ZLIB",
            "-I./source",
            host / "nestopia.cpp",
        ]
    if not objects:
        raise ValueError(f"missing {name} objects from the libretro build")
    binary = root.parent / output.name
    subprocess.run(
        [*link, "-O2", "-DNDEBUG", stub, *objects, "-lm", "-lz", "-o", binary],
        cwd=root,
        check=True,
    )
    binary.replace(output)
    print(
        f"{hashlib.sha256(output.read_bytes()).hexdigest()}  {output.name}", flush=True
    )


def fetch_source(name: str, directory: Path) -> Path:
    """Verify the pinned archive before unpacking it into a fresh directory."""
    source = CORES[name]
    url = f"https://codeload.github.com/libretro/{source.repository}/tar.gz/{source.revision}"
    print(f"Building {name} from {url}", flush=True)
    archive = directory / "source.tar.gz"
    curl = ["curl", "-q", "-fsS", "--retry", "2", "--max-time", "120"]
    subprocess.run([*curl, "-o", archive, url], check=True)
    observed = hashlib.sha256(archive.read_bytes()).hexdigest()
    if observed != source.archive_sha256:
        raise ValueError(
            f"{name} archive SHA-256 mismatch: expected {source.archive_sha256}, got {observed}"
        )
    subprocess.run(["tar", "-xzf", archive, "-C", directory], check=True)
    return directory / f"{source.repository}-{source.revision}"


def make_args(name: str) -> list[str]:
    if sys.platform == "darwin":
        compiler = ["platform=osx", "CC=/usr/bin/clang", "CXX=/usr/bin/clang++"]
        if name == "mesen":
            # Upstream defaults to an obsolete i386 universal build on Intel Macs.
            compiler.append(f"ARCHFLAGS=-arch {platform.machine()}")
    else:
        compiler = ["platform=unix", "CC=gcc", "CXX=g++"]
    return compiler


def build(name: str, destination: Path, jobs: int, direct: bool = False) -> None:
    source = CORES[name]
    compiler = make_args(name)
    suffix = "dylib" if sys.platform == "darwin" else "so"
    with tempfile.TemporaryDirectory(dir=destination) as tmp:
        root = fetch_source(name, Path(tmp))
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
        if direct:
            direct_host(name, root, digest, destination)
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
    parser.add_argument(
        "--direct",
        action="store_true",
        help="Also build direct raw and RGB workers from the same core objects",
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
        build(name, args.out_dir.resolve(), args.jobs, args.direct)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"build_cores: {error}")
