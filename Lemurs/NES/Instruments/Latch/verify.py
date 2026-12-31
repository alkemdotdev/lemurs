# /// script
# requires-python = ">=3.10"
# dependencies = ["jsonschema==4.25.1"]
# ///
"""Run both emulators and match each row to the native, unfiltered display."""

import argparse
import hashlib
import subprocess
import tempfile
from pathlib import Path

from record import FIELDS, HERE, SCHEMA, validate

# Explicit display colors for the Lean capture. The test compares NES codes first.
PALETTE = {0x0F: "000000", 0x30: "ffffff", 0x2C: "41d5ed", 0x28: "f7c34b"}
ROWS = [8, 10, 12, 14, 17, 19, 22, 24]


def render(chr_rom: bytes, readings: dict[str, str]) -> bytearray:
    """Independently lay out the expected text using the cartridge's glyphs."""
    frame = bytearray([0x0F]) * (256 * 240)

    def draw(x: int, y: int, text: str, color: int) -> None:
        for column, char in enumerate(text):
            tile = ord(char) * 16
            for row, mask in enumerate(chr_rom[tile : tile + 8]):
                offset = (y * 8 + row) * 256 + (x + column) * 8
                for bit in range(8):
                    if mask & (128 >> bit):
                        frame[offset + bit] = color

    draw(7, 4, "NTSC NES LATCH V1", 0x2C)
    for name, row in zip(FIELDS, ROWS, strict=True):
        draw(10, row, name, 0x30)
        draw(20, row, readings[name], 0x28)
    return frame


def verify(name: str, capture: bytes, image: bytes) -> None:
    readings = validate((HERE / f"{name}.json").read_bytes(), "emulator")
    if len(capture) != 8 + 256 * 240:
        raise ValueError(f"{name}: expected eight bytes and a full native frame")
    for field, byte in zip(FIELDS, capture[:8], strict=True):
        if readings[field] != f"{byte:02X}":
            raise ValueError(
                f"{name} {field}: expected {readings[field]}, got {byte:02X}"
            )
    pixels = capture[8:]
    expected = render(image[-8192:], readings)
    if pixels != expected:
        offset = next(i for i, code in enumerate(pixels) if code != expected[i])
        raise ValueError(
            f"{name} pixel ({offset % 256},{offset // 256}): "
            f"expected {expected[offset]:02X}, got {pixels[offset]:02X}"
        )
    if name == "lean":
        rgba = b"".join(bytes.fromhex(PALETTE[code] + "ff") for code in pixels)
        pam = subprocess.check_output(
            ["dwebp", HERE / "screen.webp", "-quiet", "-pam", "-o", "-"]
        )
        if pam.partition(b"ENDHDR\n")[2] != rgba:
            raise ValueError("screen.webp differs from Lean frame 8")
    print(f"{name} frame 8: {capture[:8].hex(' ')}; all {len(pixels):,} pixels match")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    path = parser.parse_args().image
    image = path.read_bytes()
    if hashlib.sha256(image).hexdigest() != SCHEMA["properties"]["sha256"]["const"]:
        parser.error("expected the NTSC latch v1 image")
    with tempfile.TemporaryDirectory() as tmp:
        for name, command in [
            ("lean", ["lake", "exe", "nes-latch"]),
            (
                "tetanes",
                [
                    "cargo",
                    "run",
                    "--locked",
                    "-p",
                    "lemurs-nes-tetanes",
                    "--example",
                    "latch",
                    "--",
                ],
            ),
        ]:
            output = Path(tmp) / name
            subprocess.run([*command, path, output], check=True)
            verify(name, output.read_bytes(), image)


if __name__ == "__main__":
    main()
