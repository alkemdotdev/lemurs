"""Build the standalone Kung Fu state runner, archive and optional tests."""

import argparse
import os
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

import specialize

HERE = Path(__file__).resolve().parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path, help="private directory for binaries")
    parser.add_argument(
        "--plain", action="store_true", help="keep the original C block transfers"
    )
    parser.add_argument(
        "--check", action="store_true", help="also run cartridge-free tests"
    )
    args = parser.parse_args()
    os.umask(0o077)
    args.out.mkdir(parents=True, exist_ok=True)
    cc = shlex.split(os.environ.get("CC", "cc"))
    ar = shlex.split(os.environ.get("AR", "ar"))
    libs = [] if sys.platform == "darwin" else ["-lcrypto"]
    source = specialize.SOURCE.read_bytes()
    direct = specialize.translate(source)

    with tempfile.TemporaryDirectory(dir=args.out) as work:
        tmp = Path(work).resolve()

        def run(*cmd):
            subprocess.run(cmd, cwd=tmp, check=True)

        flags = [*cc, "-std=c11", "-Wall", "-Wextra"]
        if args.plain:
            flags.append("-O1")
        else:
            (tmp / "compiled.inc").write_text(direct)
            flags.extend(["-O2", "-DKF_DIRECT", "-I", tmp])
        run(*flags, "-c", HERE / "game.c", HERE / "image.c", HERE / "main.c")
        run(*ar, "rcs", "libkungfu.a", "game.o", "image.o")
        run(*cc, "main.o", "libkungfu.a", *libs, "-o", "game")
        if args.check:
            run(
                *cc,
                "-std=c11",
                "-Wall",
                "-Wextra",
                "-O0",
                HERE / "test.c",
                "-o",
                "test",
            )
            run(tmp / "test")
            run(sys.executable, "-B", HERE / "verify.py", "--self-test")
            try:
                specialize.translate(source + b" ")
            except ValueError:
                pass
            else:
                raise ValueError("changed source accepted")
        for name in ("libkungfu.a", "game"):
            os.replace(tmp / name, args.out / name)


if __name__ == "__main__":
    main()
