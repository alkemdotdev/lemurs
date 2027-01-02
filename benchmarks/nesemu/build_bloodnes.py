#!/usr/bin/env python3
"""Build a pinned BloodNES worker without SDL or a system-wide install."""

import argparse
import hashlib
import os
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
REVISION = "1fb093894b2a98ad3646dbaa3f463a1b373aadcc"
SOURCE_SHA256 = "9ba17dde236b3b18d0f74ddd578c67350ab30d1d81f0728e44ed580a1ce94c3d"
VERSION = "0.0.25"
COMPILERS = {
    "macos-arm64": "d480f13c805a11a829297fd5dcc9cb0cef71fbcbbacae87725dd3edaabdbe566",
    "linux-arm64": "68a0dd09f4386ee8a39c4120857e015fc94afa1830ca98341bb7a0fb294b2249",
    "linux-x86_64": "0c5e90877eda2a174500dbe02f37b35b0c5e771a7e60919b3eb42cb517fd7e84",
}


def sha256(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def fetch(url: str, digest: str, folder: Path) -> None:
    archive = folder.with_suffix(".tar.gz")
    with (
        urllib.request.urlopen(url, timeout=120) as response,
        archive.open("xb") as out,
    ):
        shutil.copyfileobj(response, out)
    actual = sha256(archive)
    if actual != digest:
        raise ValueError(f"{url}: expected SHA-256 {digest}, got {actual}")

    # Copy ordinary files only. Never follow a link from an archive.
    with tarfile.open(archive, "r:gz") as source:
        for member in source:
            name = Path(member.name)
            if name.is_absolute() or ".." in name.parts:
                raise ValueError(f"unexpected archive path {name}")
            if member.isdir():
                continue
            if not member.isfile():
                raise ValueError(f"expected a regular file at {name}")
            target = folder / name
            target.parent.mkdir(parents=True, exist_ok=True)
            with source.extractfile(member) as src, target.open("xb") as dst:
                shutil.copyfileobj(src, dst)
            if member.mode & 0o111:
                target.chmod(0o700)


def compiler_path(tmp: Path, compiler: str, download: bool) -> Path:
    if not download:
        binary = shutil.which(compiler)
        if not binary:
            raise ValueError(
                f"missing {compiler}, supply --compiler PATH or --fetch-compiler"
            )
        return Path(binary).resolve()
    system = "macos" if sys.platform == "darwin" else sys.platform
    arch = {"aarch64": "arm64"}.get(platform.machine(), platform.machine())
    host = f"{system}-{arch}"
    if host not in COMPILERS:
        raise ValueError(f"no compiler pin for {host}, supply --compiler PATH")
    url = f"https://github.com/anomalyco/blood/releases/download/v{VERSION}/blood-{VERSION}-{host}.tar.gz"
    fetch(url, COMPILERS[host], tmp / "compiler")
    return tmp / "compiler/blood"


def build(tmp: Path, compiler: Path, folder: Path) -> None:
    home = tmp / "home"
    home.mkdir()
    env = {
        "HOME": str(home),
        "TMPDIR": str(tmp),
        "PATH": str(compiler.parent) + os.pathsep + os.environ["PATH"],
    }
    if sys.platform == "darwin":
        env["BLOOD_CC"] = "/usr/bin/clang"
    version = subprocess.check_output(
        [compiler, "--version"], cwd=tmp, env=env, text=True
    )
    if version.split()[:2] != ["blood", VERSION]:
        raise ValueError(f"expected blood {VERSION}, got {version.strip()}")
    fetch(
        f"https://codeload.github.com/AZHenley/bloodnes/tar.gz/{REVISION}",
        SOURCE_SHA256,
        tmp / "upstream",
    )
    # Use the same core files as upstream's web/build.sh. Replace only the host.
    package = tmp / "package"
    src = package / "src"
    src.mkdir(parents=True)
    core = tmp / "upstream" / f"bloodnes-{REVISION}" / "src"
    for path in core.glob("*.blood"):
        if path.name not in ("desktop.blood", "main.blood") and not path.name.endswith(
            "_tests.blood"
        ):
            path.rename(src / path.name)
    shutil.copyfile(HERE / "bloodnes/package.blood", package / "package.blood")
    for entry, output in (
        ("main", folder / "bench-bloodnes"),
        ("diagnostic", folder / "test-bloodnes"),
    ):
        compile_worker(tmp, compiler, package, env, entry, output)


def compile_worker(
    tmp: Path,
    compiler: Path,
    package: Path,
    env: dict[str, str],
    entry: str,
    output: Path,
) -> None:
    shutil.copyfile(
        HERE / "bloodnes/src" / f"{entry}.blood", package / "src/main.blood"
    )

    worker = tmp / output.name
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
            worker,
        ],
        cwd=package,
        env=env,
        check=True,
    )
    if worker.is_symlink() or not worker.is_file() or not os.access(worker, os.X_OK):
        raise ValueError("Blood did not produce an executable worker")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out-dir", type=Path, default=HERE.parents[1] / ".local/bench-nesemu/cores"
    )
    choice = parser.add_mutually_exclusive_group()
    choice.add_argument(
        "--compiler",
        default="blood",
        metavar="PATH",
        help=f"Blood {VERSION} executable (default: blood on PATH)",
    )
    choice.add_argument(
        "--fetch-compiler",
        action="store_true",
        help=f"use a temporary copy of Blood {VERSION} from GitHub",
    )
    args = parser.parse_args()
    if args.out_dir.is_symlink():
        parser.error("choose a real output directory")
    args.out_dir.mkdir(parents=True, exist_ok=True)
    folder = args.out_dir.resolve()
    outputs = [folder / "bench-bloodnes", folder / "test-bloodnes"]
    for output in outputs:
        if output.is_symlink() or output.exists():
            parser.error(f"{output} already exists, choose a fresh --out-dir")
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        root = Path(tmp)
        build(root, compiler_path(root, args.compiler, args.fetch_compiler), folder)
        for output in outputs:
            output.hardlink_to(root / output.name)
            print(f"{sha256(output)}  {output.name}")


if __name__ == "__main__":
    try:
        main()
    except (
        OSError,
        ValueError,
        tarfile.TarError,
        subprocess.CalledProcessError,
    ) as err:
        sys.exit(f"build_bloodnes: {err}")
