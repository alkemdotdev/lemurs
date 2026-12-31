"""Assemble the original NTSC NROM-256 cartridge and verify its full iNES image."""

import argparse
import hashlib
import json
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent


def build() -> bytes:
    schema = json.loads((HERE / "record.schema.json").read_text(encoding="utf-8"))
    expected = schema["properties"]["sha256"]["const"]
    with tempfile.TemporaryDirectory() as tmp:
        obj = Path(tmp) / "latch.o"
        rom = Path(tmp) / "latch.nes"
        subprocess.run(["ca65", HERE / "latch.s", "-o", obj], check=True)
        subprocess.run(["ld65", "-C", HERE / "board.cfg", obj, "-o", rom], check=True)
        image = rom.read_bytes()
    actual = hashlib.sha256(image).hexdigest()
    if actual != expected:
        raise ValueError(f"expected latch.nes SHA-256 {expected}, got {actual}")
    return image


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path(".local/latch.nes"))
    output = parser.parse_args().output
    try:
        image = build()
        output.parent.mkdir(parents=True, exist_ok=True)
        if output.exists():
            if output.read_bytes() != image:
                parser.error("output already exists with different contents")
        else:
            with output.open("xb") as stream:
                stream.write(image)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    print(f"{hashlib.sha256(image).hexdigest()}  {output}")


if __name__ == "__main__":
    main()
