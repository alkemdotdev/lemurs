"""Compare the native and fast NES searches for two Kung Fu input windows."""

import argparse
import hashlib
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]
EXPECTED = "f2153cc73155bebcae5b7a95fac69fc596aa4e6d0e75537a5e52ebb9918bc471"


def run(*args):
    subprocess.run(args, check=True, cwd=ROOT)


def compile_fast(work):
    # Use the exact artifacts emitted by Cargo for this build. The comparator
    # needs Machine: Eq + Hash, which is absent on earlier engine revisions.
    records = subprocess.check_output(
        [
            "cargo",
            "build",
            "--locked",
            "--release",
            "-p",
            "lemurs-nes-kungfu-search",
            "--lib",
            "--bin",
            "route",
            "--message-format=json-render-diagnostics",
        ],
        cwd=ROOT,
        text=True,
    )
    libraries = {}
    for line in records.splitlines():
        event = json.loads(line)
        if event["reason"] == "compiler-artifact":
            for filename in event["filenames"]:
                if filename.endswith(".rlib"):
                    libraries[event["target"]["name"]] = Path(filename)
    flags = ["--edition=2024", "-C", "opt-level=3"]
    if sys.platform == "darwin":
        flags.extend(["-C", "linker=/usr/bin/clang"])
    for name in ["lemurs_nes_accelerator", "lemurs_nes_kungfu_search", "sha2", "hex"]:
        lib = libraries[name]
        flags.extend(["-L", f"dependency={lib.parent}", "--extern", f"{name}={lib}"])
    rust = HERE / "EmulatedWindows.rs"
    run("rustc", rust, *flags, "--test", "-o", work / "tests")
    run(work / "tests")
    run("rustc", rust, *flags, "-o", work / "emulated")


def compare(expected, observed):
    if expected == observed:
        return
    for i, (a, b) in enumerate(zip(expected.splitlines(), observed.splitlines()), 1):
        if a != b:
            raise ValueError(f"CSV line {i}: native {a!r}, NES {b!r}")
    raise ValueError(f"CSV length: native {len(expected)}, NES {len(observed)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rom", type=Path)
    parser.add_argument(
        "pads", type=Path, help="raw P1 input from the two-frame turn run"
    )
    parser.add_argument("build", type=Path, help="directory with libkungfu.a")
    parser.add_argument(
        "--headers", type=Path, help="alternate Headless source directory"
    )
    parser.add_argument(
        "--compare", action="store_true", help="also run the NES with exact state joins"
    )
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        run(
            os.environ.get("CXX", "c++"),
            "-std=c++17",
            "-O3",
            "-Wall",
            "-Wextra",
            "-I",
            args.headers.resolve() if args.headers else HERE.parent / "Headless",
            HERE / "NativeWindows.cpp",
            args.build.resolve() / "libkungfu.a",
            *([] if sys.platform == "darwin" else ["-lcrypto"]),
            "-o",
            work / "native",
        )
        result = subprocess.check_output([work / "native", args.rom, args.pads])
        if args.compare:
            compile_fast(work)
            other = subprocess.check_output([work / "emulated", args.rom, args.pads])
            compare(result, other)
            print("Both engines agree at every row on the nine-field histograms.")
        seen = hashlib.sha256(result).hexdigest()
        if seen != EXPECTED:
            raise ValueError(f"histogram SHA-256: expected {EXPECTED}, saw {seen}")
        print(
            f"Verified {len(result.splitlines()) - 1} weighted observations, SHA-256 {seen}"
        )


if __name__ == "__main__":
    main()
