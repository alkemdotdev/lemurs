# /// script
# requires-python = ">=3.10"
# dependencies = ["jsonschema==4.25.1"]
# ///
"""Validate a transcribed NTSC latch screen without uploading or storing it."""

import argparse
import json
from pathlib import Path
from typing import Any, NoReturn

from jsonschema import Draft202012Validator

HERE = Path(__file__).resolve().parent
SCHEMA = json.loads((HERE / "record.schema.json").read_text(encoding="utf-8"))
VALIDATOR = Draft202012Validator(SCHEMA)
FIELDS = SCHEMA["properties"]["readings"]["required"]


def unique(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("duplicate JSON key")
    return result


def invalid_number(_: str) -> NoReturn:
    raise ValueError("use whole seconds as decimal digits or null")


def validate(raw: bytes, expected_kind: str) -> dict[str, str]:
    if len(raw) > 16384:
        raise ValueError("expected a single record of at most 16 KiB")
    record = json.loads(
        raw.decode("utf-8"),
        object_pairs_hook=unique,
        parse_float=invalid_number,
        parse_constant=invalid_number,
    )
    for issue in VALIDATOR.iter_errors(record):
        # Report the field and failed rule without echoing private inputs.
        raise ValueError(f"{issue.json_path}: failed {issue.validator} check")
    if record["profile"]["kind"] != expected_kind:
        raise ValueError(f"expected a declared {expected_kind} profile")
    return record["readings"]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("record", type=Path)
    parser.add_argument("--expect", required=True, choices=["hardware", "emulator"])
    args = parser.parse_args()
    try:
        with args.record.open("rb") as stream:
            readings = validate(stream.read(16385), args.expect)
    except (ValueError, RecursionError) as error:
        parser.error(str(error))
    except OSError as error:
        parser.error(error.strerror or "cannot read record")
    print(f"Validated declared {args.expect} record")
    print(" ".join(f"{name}={readings[name]}" for name in FIELDS))


if __name__ == "__main__":
    main()
