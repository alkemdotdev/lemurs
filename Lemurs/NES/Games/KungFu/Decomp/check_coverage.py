"""Compare US execution with Map.json. The default report contains counts and hashes."""

import argparse
import json
import os
import subprocess
import tempfile
from collections import Counter
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
ENGINE = GAME.parents[1] / "crates/accelerator"
ROWS = 14256
BASE = 0x8000


def digest(data):
    return sha256(data).hexdigest()


def build(target):
    # Rust resolves the accelerator's existing nested modules from its src directory.
    # Add a main function with access to the private CPU, leaving all sources intact.
    src = ENGINE / "src"
    root = (src / "lib.rs").read_bytes() + b'\ninclude!(env!("TRACE"));\n'
    subprocess.run(
        ["rustc", "--edition=2024", "-O", "-o", target, "-"],
        cwd=src,
        input=root,
        check=True,
        env=dict(
            os.environ, OUT_DIR=str(ENGINE / "wasm"), TRACE=str(HERE / "Coverage.rs")
        ),
    )


def controls():
    yield "demo", bytes(8200)
    for n, name in enumerate(("pause-1A", "loss-1B", "loss-2A", "loss-2B")):
        pads = bytearray(14000)
        for i in range(n):
            pads[19 + 21 * i] = 4
        pads[19 + 21 * n] = 8
        if not n:
            pads[800] = pads[930] = 8
        yield name, bytes(pads)


def check_control(name, ram):
    # A title demo also visits play mode. Check that each input reached
    # the intended menu choice, player and loss or pause state.
    for row, address, expected in {
        "demo": [(613, 0x537, 15), (1939, 0x537, 0)],
        "pause-1A": [(801, 0x366, 1), (931, 0x366, 0), (2778, 0x51, 4)],
        "loss-1B": [(41, 0x54, 1), (41, 0x53, 1), (2366, 0x51, 4)],
        "loss-2A": [(62, 0x54, 2), (1113, 0x55, 1), (5329, 0x5D, 0)],
        "loss-2B": [(83, 0x54, 3), (1047, 0x55, 1), (4823, 0x5D, 0)],
    }.get(name, []):
        actual = ram[(row - 1) * 2048 + address]
        if actual != expected:
            raise ValueError(
                f"{name} row {row}, RAM ${address:04X}: expected {expected}, saw {actual}"
            )


def variations(original):
    """Keep the same input outside the selected movie rows."""
    definitions = subprocess.check_output(
        [
            "node",
            "--input-type=module",
            "-e",
            "import {trials} from './experiments.ts'; console.log(JSON.stringify(trials))",
        ],
        cwd=GAME / "film",
    )
    edits = {
        k: row["edits"] for k, row in json.loads(definitions).items() if k != "skim"
    }
    edits["guard"] = [(12899, 64, 66)]
    for name, changes in edits.items():
        revised = bytearray(original)
        for row, old, new in changes:
            if not 1 <= row <= ROWS or revised[row - 1] != old:
                raise ValueError(f"{name}: unexpected original input on row {row}")
            if new & 12 or new & 48 == 48 or new & 192 == 192:
                raise ValueError(f"{name}: invalid control on row {row}")
            revised[row - 1] = new
        yield "edit-" + name, bytes(revised)


def inputs(args):
    splits = json.loads((GAME / "splits.json").read_text())
    known = {r["padsSha256"]: k for k, r in splits.items() if "padsSha256" in r}
    cases = {}
    for p in args.pads:
        pads = p.read_bytes()
        name = known.get(digest(pads))
        if len(pads) != ROWS or name is None:
            raise ValueError("expected a 14,256-row stream pinned in splits.json")
        if name in cases:
            raise ValueError(f"duplicate recording {name}")
        cases[name] = pads
    if args.controls:
        cases.update(controls())
    if args.variations:
        if "Skim" not in cases:
            raise ValueError("--variations requires the 3:30.287 two-frame turn")
        cases.update(variations(cases["Skim"]))
    if not cases:
        raise ValueError("supply a .pads stream or --controls")
    references = {}
    for path in args.reference:
        data = path.read_bytes()
        key = digest(data)
        name = next(
            (n for n in cases if splits.get(n, {}).get("ramSha256") == key), None
        )
        if name is None or name in references or len(data) != ROWS * 2048:
            raise ValueError("expected one pinned RAM file per selected reference")
        references[name] = data
    return cases, references


def mapped(prg, widths):
    starts = set()
    for row in json.loads((HERE / "Map.json").read_text())["ranges"]:
        if row["kind"] != "code":
            continue
        pc = row["start"]
        while pc < row["end"]:
            width = widths[prg[pc - BASE]]
            if not width or pc + width > row["end"]:
                raise ValueError(f"invalid instruction at ${pc:04X}")
            starts.add(pc)
            pc += width
    return starts


def measure(prg, starts, widths, edges, entries, reads):
    pcs = {a for a, b in edges}
    bad = pcs - starts
    if bad:
        raise ValueError(f"executed ${min(bad):04X} outside mapped instruction starts")
    fetched = {x for pc in pcs for x in range(pc, pc + widths[prg[pc - BASE]])}
    return {
        "mappedStarts": len(starts),
        "executedStarts": len(pcs),
        "instructionBytes": len(fetched),
        "prgDataAddresses": len(reads),
        "alsoReadAsData": len(fetched & reads),
        "instructions": sum(edges.values()),
        "interrupts": sum(entries.values()),
        "edges": len(edges),
        "jsrTargets": len({b for a, b in edges if prg[a - BASE] == 0x20}),
        "indirectJumpTargets": len({b for a, b in edges if prg[a - BASE] == 0x6C}),
    }


def inspect(args, target):
    if args.graph and args.graph.exists():
        raise ValueError("choose a new private graph file")
    rom = args.rom.read_bytes()
    image = digest(rom)
    if image != json.loads((GAME / "cartridge.json").read_text())["file_sha256"]:
        raise ValueError("expected the pinned US iNES image")
    cases, references = inputs(args)
    build(target)
    prg = rom[16 : 16 + 32768]
    edges, entries, reads = Counter(), Counter(), set()
    results = {}
    for name, pads in cases.items():
        raw = subprocess.run(
            [target], input=rom + pads, stdout=subprocess.PIPE, check=True
        ).stdout
        n = len(pads) * 2048
        ram, widths = raw[:n], raw[n : n + 256]
        if len(widths) != 256 or len(raw) == n + 256:
            raise ValueError(f"{name}: incomplete tracer output")
        check_control(name, ram)
        starts = mapped(prg, widths)
        one, irq, data = Counter(), Counter(), set()
        for line in raw[n + 256 :].splitlines():
            kind, *values = line.split()
            if kind == b"read":
                data.add(int(values[0]))
            elif kind in (b"interrupt", b"edge"):
                a, b, count = map(int, values)
                (irq if kind == b"interrupt" else one)[a, b] += count
            else:
                raise ValueError("unknown tracer record")
        result = measure(prg, starts, widths, one, irq, data)
        result.update(rows=len(pads), padsSha256=digest(pads), ramSha256=digest(ram))
        if name in references:
            reference = references[name]
            if reference[2048:] != ram[2048:]:
                i = next(i for i in range(2048, n) if reference[i] != ram[i])
                raise ValueError(
                    f"{name} row {i // 2048 + 1}, RAM ${i % 2048:04X}: expected {reference[i]}, saw {ram[i]}"
                )
            result.update(
                row1Equal=reference[:2048] == ram[:2048], matchedRowsFrom2=ROWS - 1
            )
        results[name] = result
        edges.update(one)
        entries.update(irq)
        reads.update(data)
    total = measure(prg, starts, widths, edges, entries, reads)
    report = {
        "romSha256": image,
        "neutralPicturesPerBoot": 2,
        "cases": results,
        "total": total,
    }
    if args.graph:

        def triples(counter):
            return [[a, b, n] for (a, b), n in sorted(counter.items())]

        graph = {
            "report": report,
            "pcs": sorted({a for a, b in edges}),
            "reads": sorted(reads),
            "edges": triples(edges),
            "interrupts": triples(entries),
        }
        with open(
            args.graph, "x", opener=lambda path, flags: os.open(path, flags, 0o600)
        ) as output:
            json.dump(graph, output)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rom", type=Path)
    parser.add_argument("pads", nargs="*", type=Path)
    parser.add_argument(
        "--controls", action="store_true", help="include demo and all four menu choices"
    )
    parser.add_argument(
        "--variations",
        action="store_true",
        help="include six film edits and Mr. X guard",
    )
    parser.add_argument(
        "--reference",
        action="append",
        default=[],
        type=Path,
        help="independent 2 KiB RAM rows pinned in splits.json",
    )
    parser.add_argument(
        "--graph", type=Path, help="write a new private address and count file"
    )
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory() as d:
            print(json.dumps(inspect(args, Path(d) / "coverage"), indent=2))
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
