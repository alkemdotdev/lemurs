#!/usr/bin/env python3
"""Compare the board descriptions with other emulators, without any game image.

Each cartridge holds numbered banks and a program that runs in the console's RAM. The
program writes to the addresses that a description decodes, and to their neighbors.
After each step it notes which banks, name tables, bytes or interrupts answer. Every
engine plays the same cartridge. For each difference this prints the fewest writes that
cause it. The page of the board decides who is right, since any engine can be wrong.

The choices are the same on every run, so save the output and compare it after a change.
"""

import argparse
import hashlib
import json
import random
import re
import subprocess
import sys
import tempfile
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import NamedTuple

if __package__:
    from .nes_diagnostics import ROOT, build
else:
    from nes_diagnostics import ROOT, build

# The program runs at $0200 and its steps follow it. Notes fill the RAM from $0500.
CODE, NOTES, END = 0x200, 0x500, 0x800
DONE, COUNT, EVENT = 0x10, 0x20, 0x22
# Each KiB has its number here. The rest of an even KiB is $FF, so it takes no part in
# a bus conflict. An odd KiB holds the program.
NUMBER, BOOT = 0x3F0, 0x7A0
# KiB of program and pattern ROM, pattern RAM and work RAM. Small cartridges come first.
SETUPS = (
    (128, 64, 0, 8),
    (128, 0, 8, 8),
    (256, 128, 0, 8),
    (512, 256, 8, 32),
    (2048, 512, 0, 8),
)
MARK = 0xC5  # The second byte that the program writes to pattern RAM


class Kind(NamedTuple):
    """Bytes of a note, the most steps, and the pictures that they take."""

    note: int
    steps: int
    frames: int


KINDS = {"banks": Kind(33, 23, 20), "timers": Kind(3, 14, 60)}


class Board(NamedTuple):
    mapper: int
    submapper: int
    name: str
    marks: tuple
    conflicts: bool

    def __str__(self):
        return f"{self.mapper}.{self.submapper}"


class Step(NamedTuple):
    """Writes as (address, value), then an address to read for its effect, one below
    $6000 whose answer counts, and one for the PPU to fetch."""

    writes: tuple
    touch: int = 0x8100
    look: int = 0x4100
    fetch: int = 0

    def __str__(self):
        return " ".join(f"${a:04x}={v:02x}" for a, v in self.writes)


# The cartridge


class Program:
    """6502 instructions with labels."""

    def __init__(self, origin):
        self.origin, self.code = origin, bytearray()
        self.labels, self.holes = {}, []

    def __call__(self, *parts):
        """Add bytes. A name leaves an address, and with a dash the offset of a branch."""
        for part in parts:
            if isinstance(part, int):
                self.code.append(part)
            else:
                self.holes.append((len(self.code), part))
                self.code += bytes(1 if part[0] == "-" else 2)

    def at(self, label):
        self.labels[label] = self.origin + len(self.code)

    def store(self, address, value):
        self(0xA9, value, 0x8D, *address.to_bytes(2, "little"))

    def assemble(self):
        for place, name in self.holes:
            if name[0] == "-":
                offset = self.labels[name[1:]] - self.origin - place - 1
                self.code[place : place + 1] = offset.to_bytes(1, "little", signed=True)
            else:
                self.code[place : place + 2] = self.labels[name].to_bytes(2, "little")
        return bytes(self.code)


def program(kind):
    """Return the code and the addresses of its two interrupt handlers."""
    table, out, left, page = 0x00, 0x02, 0x04, 0x05
    p = Program(CODE)
    for address, value in ((0x2000, 0), (0x2001, 0), (0x4015, 0), (0x4017, 0x40)):
        p.store(address, value)
    p(0xA9, 0, 0x85, DONE, 0x85, EVENT)
    p(0xAD, "first", 0x85, table, 0xAD, "second", 0x85, table + 1)
    p(0xA9, NOTES & 255, 0x85, out, 0xA9, NOTES >> 8, 0x85, out + 1)
    p(0xA2, 8)  # Eight pictures. One board ignores its latch until a capacitor charges.
    p.at("warm")
    p(0x2C, 2, 0x20, 0x10, 0xFB, 0xCA, 0xD0, "-warm")
    p.at("step")
    if kind == "timers":
        # Draw, so that line counters run. Start each step at the next picture. An NMI
        # tells when, because a poll of $2002 can miss it.
        p.store(0x2001, 0x18)
        p(0x2C, 2, 0x20)
        p.store(0x2000, 0x88)
        p(0xA5, EVENT + 3)
        p.at("picture")
        p(0xC5, EVENT + 3, 0xF0, "-picture")
        p.store(0x2000, 8)
    p(0x20, "next", 0xC9, 0xFF, 0xD0, "-go", 0xA9, 0xA5, 0x85, DONE)
    p.at("end")
    p(0x4C, "end")
    p.at("go")
    p(0x85, left)
    p.at("write")  # Patch a STA, so that no dummy read touches the board.
    p(0xA5, left, 0xF0, "-probe", 0xC6, left)
    p(0x20, "next", 0x8D, "low", 0x20, "next", 0x8D, "high", 0x20, "next", 0x8D)
    p.at("low")
    p(0)
    p.at("high")
    p(0x80, 0x4C, "write")
    p.at("probe")
    if kind == "timers":
        timer(p, left)
    else:
        banks(p, out, page)
    p.at("next")  # The next byte of the steps
    p(0xA0, 0, 0xB1, table, 0xE6, table, 0xD0, 2, 0xE6, table + 1, 0x60)
    p.at("put")  # The next note
    p(0xA0, 0, 0x91, out, 0xE6, out, 0xD0, 2, 0xE6, out + 1, 0x60)
    p.at("first")  # Where the steps begin
    p.labels["second"] = p.labels["first"] + 1
    p("steps")
    p.at("steps")
    return p.assemble(), p.labels["nmi"], p.labels["irq"]


def timer(p, save):
    """Count loops of 8 CPU cycles until the board interrupts, or give up."""
    p(0xA9, 0, 0x85, EVENT, 0x85, COUNT, 0x85, COUNT + 1, 0x58)
    p.at("wait")
    p(0xE6, COUNT, 0xD0, "-wait", 0xE6, COUNT + 1, 0xA5, COUNT + 1)
    p(0x29, 0x1F, 0xD0, "-wait", 0x78)
    for place in range(EVENT, EVENT + 3):
        p(0xA5, place, 0x20, "put")
    p(0x4C, "step")
    p.at("irq")  # Note the count. Keep interrupts masked after the return.
    p(0x85, save, 0xA5, COUNT, 0x85, EVENT + 1, 0xA5, COUNT + 1, 0x85, EVENT + 2)
    p(0xA9, 1, 0x85, EVENT, 0x68, 0x09, 4, 0x48, 0xA5, save, 0x40)
    p.at("nmi")
    p(0xE6, EVENT + 3, 0x40)


def banks(p, out, page):
    """Note a register, the program and RAM windows, the patterns and the name tables."""
    p(0x20, "load", 0x20, "load", 0x20, "put")
    p(0x20, "next", 0x8D, 6, 0x20, 0x20, "next", 0x8D, 6, 0x20)  # One PPU fetch
    p(0x2C, 7, 0x20, 0x2C, 7, 0x20)
    for window in (0x8000, 0xA000, 0xC000, 0xE000, 0x6000, 0x7000):
        for place in (window | NUMBER, window | NUMBER | 1):
            p(0xAD, *place.to_bytes(2, "little"), 0x20, "put")
    # Mark the eight pattern windows. Only RAM takes the marks.
    p(0xA2, 0)
    p.at("mark")
    p(0x8E, 6, 0x20, 0xA9, 0, 0x8D, 6, 0x20, 0x8A, 0x45, out, 0x8D, 7, 0x20)
    p(0xA9, MARK, 0x8D, 7, 0x20, 0xE8, 0xE8, 0xE8, 0xE8, 0xE0, 0x20, 0xD0, "-mark")
    p(0xA9, 0, 0x85, page)
    p.at("window")
    p(0xA5, page, 0x8D, 6, 0x20, 0xA9, 0, 0x8D, 6, 0x20, 0x2C, 7, 0x20)
    p(0xAD, 7, 0x20, 0x20, "put", 0xAD, 7, 0x20, 0x20, "put")
    p(0xA5, page, 0x18, 0x69, 4, 0x85, page, 0xC9, 0x20, 0xD0, "-window")
    for reading in (False, True):  # Number the four name tables, then read them back.
        p(0xA2, 0)
        p.at(f"name{reading}")
        p(0x8A, 0x0A, 0x0A, 0x09, 0x23, 0x8D, 6, 0x20, 0xA9, 0x80, 0x8D, 6, 0x20)
        if reading:
            p(0x2C, 7, 0x20, 0xAD, 7, 0x20, 0x20, "put", 0xE8)
        else:
            p(0xE8, 0x8E, 7, 0x20)
        p(0xE0, 4, 0xD0, f"-name{reading}")
    p(0x4C, "step")
    p.at("load")
    p(0x20, "next", 0x8D, "from", 0x20, "next", 0x8D, "page", 0xAD)
    p.at("from")
    p(0)
    p.at("page")
    p(0x80, 0x60)
    p.at("irq")
    p.at("nmi")
    p(0x40)


def encode(steps, kind):
    table = bytearray()
    for step in steps:
        table.append(len(step.writes))
        for address, value in step.writes:
            table += address.to_bytes(2, "little") + bytes([value])
        if kind == "banks":
            table += step.touch.to_bytes(2, "little") + step.look.to_bytes(2, "little")
            table += step.fetch.to_bytes(2, "big")
    return bytes(table) + b"\xff"


def shift(kib):
    """The NES 2.0 count of a RAM size."""
    return (kib * 16).bit_length() - 1 if kib else 0


def image(board, setup, kind, steps, noisy=False):
    """Build a cartridge that starts from any bank, because all 2 KiB of its ROM repeat.
    In a noisy one the ROM holds random bytes, which change what a bus conflict leaves."""
    prg, chr_rom, chr_ram, work = setup
    code, nmi, irq = program(kind)
    blob = code + encode(steps, kind)
    if len(blob) > NOTES - CODE or KINDS[kind].note * len(steps) > END - NOTES:
        raise ValueError("too many steps")
    fill = random.Random(7).randrange
    block = bytearray(fill(256) if noisy else 255 for _ in range(2048))
    block[0x400 : 0x400 + len(blob)] = blob
    boot = [0x78, 0xD8, 0xA2, 0xFF, 0x9A, 0xA2, 0]  # Copy three pages to the RAM.
    for page in range(3):
        boot += [0xBD, 0, 0xFC + page, 0x9D, 0, (CODE >> 8) + page]
    boot += [0xE8, 0xD0, 0xEB, 0x4C, CODE & 255, CODE >> 8]
    block[BOOT : BOOT + len(boot)] = bytes(boot)
    vectors = (nmi, 0xF800 + BOOT, irq)
    block[0x7FA:] = b"".join(v.to_bytes(2, "little") for v in vectors)
    rom = bytearray(block * (prg // 2)) + bytes(chr_rom * 1024)
    for bank in range(prg):
        place = bank * 1024 + NUMBER
        rom[place : place + 2] = (bank | 0x4000).to_bytes(2, "little")
    for bank in range(chr_rom):
        place = (prg + bank) * 1024
        rom[place : place + 2] = (bank | 0x8000).to_bytes(2, "little")
    halves, tiles = prg // 16, chr_rom // 8
    header = bytes(
        (
            halves & 255,
            tiles & 255,
            (board.mapper & 15) << 4 | (chr_rom > 0),  # Side by side with pattern ROM
            board.mapper & 0xF0 | 8,
            board.mapper >> 8 | board.submapper << 4,
            halves >> 8 | tiles >> 8 << 4,
            shift(work),
            shift(chr_ram),
        )
    )
    return b"NES\x1a" + header + bytes(4) + bytes(rom)


# The steps


def plan(board, kind, seed):
    """Choose a few addresses, mostly decoded ones, and write to them again and again."""
    rng = random.Random(f"{board} {kind} {seed}")
    near = (0, 0, 0, 0, 1, 1, 2, 3, 4, 8, 0x10, 0x100)
    # A description can decode an address by a shift, and then it names no constant.
    wide = [*range(0x4100, 0x8000, 0x100), *range(0x8000, 0x10000, 0x800)] * 2
    wide += [0x8000, 0xA000, 0xC000, 0xE000] * 8

    def address():
        if board.marks and rng.random() < 0.8:
            return min(rng.choice(board.marks) + rng.choice(near), 0xFFFF)
        return rng.choice(wide) + rng.choice((*near, rng.randrange(0x800)))

    pool = [address() for _ in range(10)]
    registers = [a for a in pool if a < 0x6000] or [0x4100, 0x5000]

    def write():
        value = rng.randrange(256) & rng.choice((255, 255, 0x7F, 0x3F, 15, 7, 3))
        where = rng.choice(pool) if rng.random() < 0.9 else address()
        serial = rng.random() < 0.12  # A register that takes one bit at a time
        if not serial and rng.random() < 0.1:  # One that takes the address
            where = min(where + rng.randrange(0x400), 0xFFFF)
        if board.conflicts and where >= 0x8000:
            where &= ~0x400  # The ROM holds $FF there.
        return (
            [(where, value >> i & 1) for i in range(5)] if serial else [(where, value)]
        )

    steps, room = [], NOTES - CODE - len(program(kind)[0]) - 1
    while len(steps) < KINDS[kind].steps:
        writes = [w for _ in range(rng.choice((1, 1, 2, 3, 4))) for w in write()]
        if rng.random() < 0.2:  # Show which RAM answers.
            place = rng.choice((0x6000, 0x7000)) + NUMBER + rng.randrange(2)
            writes.append((place, rng.randrange(256)))
        look = min(rng.choice(registers) + rng.choice((0, 0, 0, 1, 2, 3)), 0x5FFF)
        fetch = rng.choice((0, 0, 0x0FD8, 0x0FE8, 0x1FD8, 0x1FE8, 0x0FE0, 0x1FFF))
        step = Step(tuple(writes), rng.choice(pool), look, fetch)
        room -= len(encode([step], kind)) - 1
        if room < 0:
            break
        steps.append(step)
    return steps


# The engines


class Lost(Exception):
    """The program did not reach its end."""


class Refused(Exception):
    """The engine does not run the board."""


def play(exe, engine, core, cartridge, kind, count):
    """Return the notes that the program leaves in the console's RAM."""
    with tempfile.TemporaryDirectory() as folder:
        rom, out = Path(folder) / "probe.nes", Path(folder) / "seen"
        rom.write_bytes(cartridge)
        digest = hashlib.sha256(cartridge).hexdigest()
        command = [exe, "--engine", engine, "--sha256", digest]
        if core:
            command += ["--core", core]
        command += [rom, str(KINDS[kind].frames), out]
        result = subprocess.run(command, check=False, capture_output=True, timeout=120)
        if not out.is_file():
            lines = result.stderr.decode("utf-8", "replace").strip().splitlines()
            raise Lost(lines[-1].strip() if lines else f"exit {result.returncode}")
        seen = json.loads(out.read_text())
    if seen["outcome"] == "unsupported":
        raise Refused
    ram = bytes.fromhex(seen["ram"])
    if ram[DONE] != 0xA5:
        raise Lost("the program stopped early")
    size = KINDS[kind].note
    return [note(ram[NOTES + i * size :][:size], kind) for i in range(count)]


def note(data, kind):
    """Name the parts of one note."""

    def words(part):
        return [
            int.from_bytes(part[i : i + 2], "little") for i in range(0, len(part), 2)
        ]

    if kind == "timers":
        return {"interrupt": words(data[1:])[0] if data[0] else None}
    bank = words(data[1:29])
    tiles = bank[6:]
    return {
        **{f"program ${0x8000 + 0x2000 * i:04x}": bank[i] for i in range(4)},
        **{f"work ${0x6000 + 0x1000 * i:04x}": bank[4 + i] for i in range(2)},
        **{
            f"patterns ${0x400 * i:04x}": "RAM" if n >> 8 == MARK else n
            for i, n in enumerate(tiles)
        },
        # Windows on the same RAM show the mark that came last. Compare them together.
        "pattern RAM": tuple(n & 255 for n in tiles if n >> 8 == MARK),
        "names": tuple(data[29:33]),
        "register": data[0],
    }


def alike(part, ours, theirs):
    """Engines may take an interrupt two loops of 8 CPU cycles apart."""
    if part == "interrupt" and None not in (ours, theirs):
        return abs(ours - theirs) <= 2
    return ours == theirs


def compare(ours, theirs):
    """Return the first difference of each group of parts as (step, part, settled).
    A part is settled once both agreed on it. Before that, the cause can be what a chip
    holds at power-on, which most pages leave open."""
    settled, found = set(), {}
    for step, (mine, other) in enumerate(zip(ours, theirs)):
        for part, value in mine.items():
            if alike(part, value, other[part]):
                settled.add(part)
            elif part in settled or step == len(ours) - 1:
                found.setdefault(part.split(" $")[0], (step, part, part in settled))
    return found


def shrink(steps, still):
    """Drop steps and then writes for as long as `still` holds."""
    steps, size = list(steps), len(steps)
    while size := size // 2:
        at = 0
        while at < len(steps) - 1:
            # The last step shows the difference, so it stays.
            shorter = steps[:at] + steps[min(at + size, len(steps) - 1) :]
            if still(shorter):
                steps = shorter
            else:
                at += size
    for at, step in enumerate(steps):
        for write in range(len(step.writes) - 1, -1, -1):
            writes = steps[at].writes[:write] + steps[at].writes[write + 1 :]
            shorter = [*steps[:at], steps[at]._replace(writes=writes), *steps[at + 1 :]]
            if still(shorter):
                steps = shorter
    return steps


# The report


def show(value):
    """Name a bank by the KiB where it starts. Other values are open bus or a byte."""
    if value is None or value == ():
        return "none"
    if isinstance(value, int):
        kind, place = divmod(value, 0x4000)
        if kind in (1, 2) and place < 4096:
            return f"{'program' if kind == 1 else 'patterns'} {place} KiB"
        return f"${value:02x}"
    return value if isinstance(value, str) else " ".join(f"{n:02x}" for n in value)


class Probe:
    """One board on our engine and on the cores that can load it."""

    def __init__(self, exe, cores, board, kind):
        self.exe, self.cores, self.board, self.kind = exe, cores, board, kind
        self.scores = {core: Counter() for core in cores}
        self.cases, self.lost = {}, None

    def run(self, engine, setup, steps, noisy=False):
        cartridge = image(self.board, setup, self.kind, steps, noisy)
        core = self.cores.get(engine)
        return play(self.exe, engine, core, cartridge, self.kind, len(steps))

    def compare(self, seeds):
        """Play every cartridge. Keep the first case of each difference and core."""
        known = set()
        for setup in SETUPS[:2] if self.kind == "timers" else SETUPS:
            for steps in (plan(self.board, self.kind, seed) for seed in range(seeds)):
                try:
                    ours = self.run("native", setup, steps)
                except (Lost, Refused) as error:
                    self.lost = str(error) or "refused"
                    continue
                for core, score in self.scores.items():
                    try:
                        theirs = self.run(core, setup, steps)
                    except (Lost, Refused) as error:
                        score[type(error).__name__] += 1
                        continue
                    found = compare(ours, theirs)
                    score["differs" if found else "agrees"] += 1
                    for group, (step, part, settled) in found.items():
                        if (group, core) not in known:
                            known.add((group, core))
                            key = (setup, tuple(steps[: step + 1]), part, settled)
                            case = (*key, str(theirs[step][part]))
                            self.cases.setdefault(case, []).append(core)

    def smallest(self, case, cores):
        """Return the fewest steps that still tell these cores from ours, and the values."""
        setup, steps, part, settled, _ = case
        seen = {}

        def differs(steps):
            try:
                notes = [self.run(e, setup, steps) for e in ("native", *cores)]
            except (Lost, Refused):
                return False
            same = [alike(part, notes[0][-1][part], n[-1][part]) for n in notes[1:]]
            if settled:
                if len(steps) < 2:
                    return False
                same += [
                    not alike(part, notes[0][-2][part], n[-2][part]) for n in notes
                ]
            if any(same):
                return False
            seen.update(zip(("native", *cores), (n[-1][part] for n in notes)))
            return True

        return (shrink(steps, differs) if differs(list(steps)) else steps), seen

    def conflicts(self):
        """Tell for each engine whether the ROM changes what a board sees of a write."""
        rng = random.Random(str(self.board))
        high = [a for a in self.board.marks if a >= 0x8000] or [0x8000, 0xA000, 0xE000]
        steps = [
            Step(((rng.choice(high) & ~0x400, rng.randrange(256)),)) for _ in range(20)
        ]
        found = {}
        for engine in ("native", *self.cores):
            for setup in SETUPS[:2]:
                try:
                    quiet, noisy = (self.run(engine, setup, steps, n) for n in (0, 1))
                except (Lost, Refused):
                    continue
                found[engine] = found.get(engine, False) or any(
                    a[part] != b[part]
                    for a, b in zip(quiet, noisy)
                    for part in a
                    if part.startswith(("program", "patterns", "names"))
                )
        return found

    def report(self, seeds):
        """Return lines for this board, and whether a core agrees at every step."""
        self.compare(seeds)
        total = {core: s["agrees"] + s["differs"] for core, s in self.scores.items()}
        played = [f"{c} {self.scores[c]['agrees']}/{n}" for c, n in total.items() if n]
        lines = [f"{self.board} {self.board.name}, {self.kind}: {', '.join(played)}"]
        if self.lost:
            lines.append(f"  native: {self.lost}")
        for case, cores in self.cases.items():
            steps, seen = self.smallest(case, cores)
            part, settled = case[2:4]
            values = ", ".join(f"{engine} {show(v)}" for engine, v in seen.items())
            values = values or f"{', '.join(cores)} did not repeat this"
            moment = "" if settled else " since power-on"
            writes = " / ".join(str(step) for step in steps if step.writes)
            after = f" after {writes}" if writes else ""
            lines.append(f"  {part}{moment}{after}: {values}")
        if self.kind == "banks" and len(set((seen := self.conflicts()).values())) > 1:
            rows = ", ".join(f"{e} {'yes' if v else 'no'}" for e, v in seen.items())
            lines.append(f"  bus conflicts: {rows}")
        if not played:
            return lines, "refused"
        whole = any(n and self.scores[c]["agrees"] == n for c, n in total.items())
        return lines, "agrees" if whole else "differs"


def parse_table(text):
    """Read names, numbers and decoded addresses from the generated Rust table."""
    row = (
        r'Wiring \{ name: "((?:[^"\\]|\\.)*)", mapper: (\d+), submappers: &\[([\d, ]*)\], '
        r"parts: &\[[^\]]*\], marks: &\[([^\]]*)\], conflicts: (true|false)"
    )
    boards = [
        Board(int(mapper), int(sub), name, marks, conflicts == "true")
        for name, mapper, subs, found, conflicts in re.findall(row, text)
        for marks in [tuple(int(n, 0) for n in found.split(",") if n.strip())]
        for sub in subs.split(",")
    ]
    if not boards:
        raise ValueError("the generated table has no boards")
    return sorted(boards)


def chosen(boards, names):
    """Pick boards by mapper, by mapper.submapper or by a range such as 0-255."""

    def wanted(board, name):
        first, dash, last = name.partition("-")
        if dash:
            return int(first) <= board.mapper <= int(last)
        return name in (str(board), str(board.mapper))

    for name in names:
        if not any(wanted(board, name) for board in boards):
            raise ValueError(f"no board has the number {name}")
    return [b for b in boards if not names or any(wanted(b, n) for n in names)]


def library(text):
    name, equals, path = text.partition("=")
    if name not in ("mesen", "fceumm", "nestopia") or not equals:
        raise argparse.ArgumentTypeError("expected mesen, fceumm or nestopia=PATH")
    return name, str(Path(path).resolve(strict=True))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("boards", nargs="*", help="such as 4, 4.1 or 0-255")
    parser.add_argument(
        "--core",
        type=library,
        action="append",
        required=True,
        metavar="NAME=PATH",
        help="a trusted libretro library of mesen, fceumm or nestopia",
    )
    parser.add_argument("--kind", choices=KINDS, default="banks")
    parser.add_argument("--seeds", type=int, default=2, help="plans for each cartridge")
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run(["lake", "exe", "nes-codegen", folder], cwd=ROOT, check=True)
        boards = parse_table((Path(folder) / "boards_generated.rs").read_text("utf-8"))
    try:
        boards = chosen(boards, args.boards)
    except ValueError as error:
        parser.error(str(error))
    exe, results = build("boards", "native"), {}
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        probes = [Probe(exe, dict(args.core), board, args.kind) for board in boards]
        for one, (lines, result) in zip(
            probes, pool.map(lambda p: p.report(args.seeds), probes)
        ):
            print("\n".join(lines), flush=True)
            results.setdefault(result, []).append(str(one.board))
    print(f"\n{len(results.get('agrees', []))} boards agree with a core at every step.")
    for result, text in (("differs", "differ"), ("refused", "load in no core")):
        names = results.get(result, [])
        print(f"{len(names)} {text}{': ' if names else '.'}{' '.join(names)}")


if __name__ == "__main__":
    sys.exit(main())
