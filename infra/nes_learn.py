#!/usr/bin/env python3
"""Learn which register bits select which banks of a board, from an emulator that runs it.

Use this for a board that no page describes. It plays the cartridges of `nes_probe.py`,
which hold numbered banks and no game. Name the registers in the order of their writes:

  infra/nes_learn.py 428 --core fceumm=LIBRARY --data 6001 --data 6002 --data 8000
  infra/nes_learn.py 280 --core fceumm=LIBRARY --lines 8000:0-11 --size 512,0,8,0
  infra/nes_learn.py 472 --core fceumm=LIBRARY --bank 6 --bank 0 --data 6000

Each case starts from power-on and writes random values. The tool then flips one bit at a
time and notes which address lines of the chips change. It prints each line as a function
of the bits that matter. An emulator can be wrong, so look for a second witness.
"""

import argparse
import random
import sys
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from functools import partial
from pathlib import Path
from typing import NamedTuple

if __package__:
    from . import nes_probe as probe
else:
    import nes_probe as probe


class Input(NamedTuple):
    """One register. `writes` gives the writes that store a value in it."""

    name: str
    bits: tuple
    writes: object


def address(text):
    value = int(text, 16)
    if not 0x4020 <= value <= 0xFFFF:
        raise argparse.ArgumentTypeError("expected an address from 4020 to ffff")
    return value


def data(text):
    """A register that takes the data."""
    place = address(text)
    bits = tuple(f"{text}.{bit}" for bit in range(8))
    return Input(text, bits, lambda value: [(place, value)])


def lines(text):
    """A register that takes address lines, such as 8000:0-11."""
    base, _, span = text.partition(":")
    first, _, last = span.partition("-")
    place, first, last = address(base), int(first), int(last or first)
    if not 0 <= first <= last <= 14:
        raise argparse.ArgumentTypeError("expected lines such as 8000:0-11")
    bits = tuple(f"A{line}" for line in range(first, last + 1))
    return Input(text, bits, lambda value: [(place ^ value << first, 0)])


def bank(text):
    """One of the eight bank registers of an MMC3."""
    index = int(text)
    if not 0 <= index < 8:
        raise argparse.ArgumentTypeError("expected a register from 0 to 7")
    bits = tuple(f"R{index}.{bit}" for bit in range(8))
    return Input(f"R{index}", bits, lambda value: [(0x8000, index), (0x8001, value)])


def fixed(text):
    """A write that stays the same, such as a001=80."""
    place, _, value = text.partition("=")
    write = (address(place), int(value, 16))
    return Input(text, (), lambda _: [write])


def size(text):
    setup = tuple(int(part) for part in text.split(","))
    if len(setup) != 4:
        raise argparse.ArgumentTypeError("expected KiB of PRG,CHR,pattern RAM,work RAM")
    return setup


def outputs(note):
    """Split a note into the state of single address lines."""
    found = {}
    for part, value in note.items():
        chip, _, window = part.partition(" $")
        if chip in ("program", "patterns") and isinstance(value, int):
            # The number counts KiB, so its bit 0 is line A10.
            first = 13 if chip == "program" else 10
            for line in range(first, 21):
                level = value >> line - 10 & 1
                found[f"{chip} ${window} A{line}"] = level if value >> 14 else "open"
        elif chip != "register" and part != "pattern RAM":
            found[part] = probe.show(value)
    return found


def cases(inputs, contexts, rng):
    """Random values, each followed by its neighbors that differ in one bit."""
    for _ in range(contexts):
        start = [rng.randrange(1 << len(one.bits)) for one in inputs]
        yield start
        for i, one in enumerate(inputs):
            for bit in range(len(one.bits)):
                yield [value ^ (i == j) << bit for j, value in enumerate(start)]


def learn(play, inputs, contexts=24, seed=1):
    """Return the relevant bits of each output and its value for every setting of them.
    `play` maps a list of writes to a note. A setting with two values shows that
    something else matters too, such as a lock or an input that nobody named."""
    rng = random.Random(seed)
    names = [name for one in inputs for name in one.bits]
    chosen = list(cases(inputs, contexts, rng))
    extra = [
        [rng.randrange(1 << len(one.bits)) for one in inputs]
        for _ in range(8 * contexts)
    ]
    seen = [
        outputs(note)
        for note in play(
            [
                [
                    write
                    for one, value in zip(inputs, values)
                    for write in one.writes(value)
                ]
                for values in chosen + extra
            ]
        )
    ]
    settings = [
        [
            value >> bit & 1
            for one, value in zip(inputs, values)
            for bit in range(len(one.bits))
        ]
        for values in chosen + extra
    ]
    relevant, group = defaultdict(set), len(names) + 1
    for start in range(0, len(chosen), group):
        for bit in range(len(names)):
            for part, value in seen[start].items():
                if seen[start + 1 + bit].get(part) != value:
                    relevant[part].add(bit)
    tables = {}
    for part in seen[0]:
        bits = sorted(relevant[part])
        table = defaultdict(set)
        for setting, note in zip(settings, seen):
            table[tuple(setting[bit] for bit in bits)].add(note.get(part))
        tables[part] = ([names[bit] for bit in bits], dict(table))
    return tables


def describe(names, table):
    """Write a truth table as the shorter list of settings that give 1 or 0."""
    if any(len(values) > 1 for values in table.values()):
        return f"[{' '.join(names)}] and something that is not listed here"
    values = {setting: next(iter(found)) for setting, found in table.items()}
    kinds = set(values.values())
    if len(kinds) == 1:
        return str(kinds.pop())
    missing = "" if len(values) == 1 << len(names) else ", not every setting seen"
    if kinds != {0, 1}:
        rows = "; ".join(
            f"{''.join(map(str, setting))} gives {value}"
            for setting, value in sorted(values.items())
        )
        return f"[{' '.join(names)}] {rows}{missing}"
    if len(names) == 1:
        return names[0] if values.get((1,)) else f"not {names[0]}"
    sides = {
        level: ["".join(map(str, s)) for s, v in sorted(values.items()) if v == level]
        for level in (1, 0)
    }
    level = min(sides, key=lambda one: len(sides[one]))
    return f"[{' '.join(names)}] {level} for {' '.join(sides[level])}{missing}"


def join(parts):
    """Name lines once for all the windows that share them."""
    windows = defaultdict(list)
    for part in parts:
        chip, _, rest = part.partition(" $")
        window, _, line = rest.partition(" ")
        windows[chip, line].append(window)
    every = {"program": 4, "patterns": 8, "work": 2}
    return ", ".join(
        f"{chip} {line}".strip()
        + ("" if len(found) == every.get(chip, 1) else " at $" + " $".join(found))
        for (chip, line), found in windows.items()
    )


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("board", help="such as 428 or 176.1")
    parser.add_argument(
        "--core", type=probe.library, required=True, metavar="NAME=PATH"
    )
    for name, kind, text in (
        ("--data", data, "a register that takes the data, by its address"),
        ("--lines", lines, "a register that takes address lines, such as 8000:0-11"),
        ("--bank", bank, "a bank register of an MMC3, from 0 to 7"),
        ("--write", fixed, "a write that stays the same, such as a001=80"),
    ):
        parser.add_argument(
            name, dest="inputs", type=kind, action="append", default=[], help=text
        )
    parser.add_argument("--size", type=size, default=(2048, 512, 0, 8))
    parser.add_argument("--contexts", type=int, default=24)
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    if not any(one.bits for one in args.inputs):
        parser.error("name at least one register")
    mapper, _, sub = args.board.partition(".")
    board = probe.Board(int(mapper), int(sub or 0), "", (), False)
    exe, (core, library) = probe.build("boards", "native"), args.core

    def one(writes):
        # The steps of one cartridge follow each other, so the last one sees every write.
        rows = [tuple(writes[i : i + 16]) for i in range(0, len(writes), 16)]
        steps = [probe.Step(row) for row in rows]
        cartridge = probe.image(board, args.size, "banks", steps)
        return probe.play(exe, core, library, cartridge, "banks", len(steps))[-1]

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        try:
            tables = learn(partial(pool.map, one), args.inputs, args.contexts)
        except probe.Refused:
            parser.exit(1, f"{core} does not run board {args.board}\n")
    print(f"{args.board} in {Path(library).name}")
    same = defaultdict(list)
    for part, (names, table) in tables.items():
        same[describe(names, table)].append(part)
    for text, parts in same.items():
        print(f"{join(parts)}\n    {text}")


if __name__ == "__main__":
    sys.exit(main())
