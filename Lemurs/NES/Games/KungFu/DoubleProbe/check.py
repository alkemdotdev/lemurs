"""Check the Wizard swap on the US ROM and four legal floor 4 inputs."""

import hashlib
import os
import subprocess
import sys
import tempfile
from pathlib import Path

GAME = Path(__file__).resolve().parent.parent
ENGINE = GAME.parents[1] / "crates/accelerator"
IMAGE = "ba57badd19db565481c5d9d7f86bfa0a919725a9661144d69925f501c9a0f4a1"
RECORDINGS = (
    ("pass", "6ef42cd55425c2a771bcd94f00df3a18f59d8ef9dbeaa63fd7b7499df42ea0fb"),
    ("miss", "b2cf4af351b3138aaedf03dbce6edadaba73f02f4979034105126b8d6c24ff59"),
    ("right", "c615bd7d8edbbac33bd82e836dcd74e315cfd24159d31af8fe0d52e43458187c"),
    ("left", "ca611a530d60de4f59c93e64ad0541c8d1f783d5b6f3d145641576e377e21355"),
)


def checked(data, expected):
    digest = hashlib.sha256(data).hexdigest()
    if digest != expected:
        raise ValueError(f"expected SHA-256 {expected}, got {digest}")
    return data


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: python3 -B check.py US.nes TWO_FRAME_TURN.pads")
    rom = checked(Path(sys.argv[1]).read_bytes(), IMAGE)
    seed = Path(sys.argv[2]).read_bytes()
    # Both the original controller recording and its neutral-padded copy
    # share this prefix. Check the full edited streams before replay.
    common = seed[:9788] + bytes([64]) * 235
    keep_right = common + bytes(1440) + bytes([128]) * 730
    reverse = keep_right[:11747] + bytes([64]) * 183
    # Hold each mask through the one-based row at the left.
    passing = bytearray(common)
    for end, mask in (
        (11396, 0),
        (11422, 128),
        (11454, 64),
        (11495, 128),
        (11797, 32),
        (11833, 64),
        (12338, 128),
    ):
        passing.extend([mask] * (end - len(passing)))
    miss = passing.copy()
    miss[11798 - 1] = 32  # One more frame of Down before Left.
    recordings = []
    for (name, digest), pads in zip(
        RECORDINGS, (passing, miss, keep_right, reverse), strict=True
    ):
        if not pads.lstrip(b"\0").startswith(b"\x08"):
            raise ValueError("expected Start alone")
        start = pads.index(8)
        for row, pad in enumerate(pads[start + 1 :], start + 2):
            if pad & 12 or pad & 48 == 48 or pad & 192 == 192:
                raise ValueError(f"row {row}: menu action or opposing directions")
        recordings.append((name, checked(pads, digest)))
    with tempfile.TemporaryDirectory() as temp:
        binary = Path(temp) / "double"
        src = ENGINE / "src"
        text = (src / "lib.rs").read_bytes() + b'\ninclude!(env!("PROBE"));\n'
        subprocess.run(
            ["rustc", "--edition=2024", "-O", "-o", binary, "-"],
            input=text,
            cwd=src,
            check=True,
            env=dict(
                os.environ,
                OUT_DIR=str(ENGINE / "wasm"),
                PROBE=str(GAME / "DoubleProbe/Trace.rs"),
            ),
        )
        subprocess.run([binary, "compare"], input=rom, check=True)
        for name, pads in recordings:
            subprocess.run([binary, name], input=rom + pads, check=True)


if __name__ == "__main__":
    main()
