#!/usr/bin/env python3
"""Compare each timed patched slot with the exact missing stock slot."""

import argparse
import json
from pathlib import Path

from build import HERE, SCENES


def slot(entry):
    return entry["name"], entry["mode"]


def check(folder):
    baseline = "TetaNES 1.0.0"
    names = {}
    total = 0
    for scene in SCENES:
        stock = json.loads((HERE.parent / "example" / scene / "raw.json").read_text())
        report = json.loads((folder / scene / "raw.json").read_text())
        for key in ("rom_sha256", "workload", "schema", "baseline"):
            if report[key] != stock[key]:
                raise ValueError(f"{scene}: stock {key} mismatch")
        expected = {slot(e) for e in stock["engines"] if e["status"] == "unsupported"}
        remaining = expected.copy()
        reference = {"state", "raw", "rgb", "av"}
        for e in report["engines"]:
            name, mode = slot(e)
            if names.setdefault(name, e["sha256"]) != e["sha256"]:
                raise ValueError(f"{scene}: {name} changed binaries")
            if e["kind"] == "patched" and name.endswith(" patched"):
                if e["status"] == "unavailable" and not e["samples"]:
                    continue
                original = name.removesuffix(" patched")
                if name == "Monsoon 0.2.5 audio patched" and mode == "av":
                    original = "Monsoon 0.2.5"
                if (original, mode) not in remaining:
                    raise ValueError(
                        f"{scene}: unexpected or duplicate result for {name} {mode}"
                    )
                remaining.remove((original, mode))
            elif name == baseline and e["kind"] == "native" and mode in reference:
                reference.remove(mode)
            else:
                raise ValueError(f"{scene}: invalid worker identity {name} {mode}")
            if (
                e["status"] != "measured"
                or not e["samples"]
                or len(e["samples"]) != report["rounds"]
            ):
                raise ValueError(f"{scene}: incomplete timing for {name} {mode}")
        if remaining or reference:
            raise ValueError(
                f"{scene}: missing {sorted(remaining)} or baseline {sorted(reference)}"
            )
        total += len(expected)
    print(f"Patched workers covered all {total} unsupported stock measurements.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("results", type=Path)
    check(parser.parse_args().results)
