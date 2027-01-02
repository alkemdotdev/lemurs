"""Trace floor changes and stair entries at CPU write resolution in NTSC Kung Fu."""

import argparse
import json
import os
import subprocess
import sys
import tempfile
from collections import Counter
from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(GAME))
import check_floor

ENGINE = GAME.parents[1] / "crates/accelerator"


@dataclass(frozen=True)
class Write:
    row: int
    cycle: int
    pc: int
    address: int
    old: int
    new: int
    mode: int
    player: int
    one: int
    two: int
    floor: int
    boss: int
    health: int
    active: int
    state: int
    kind: int
    probe: int
    direction: int
    x: int
    down: int

    @property
    def cell(self):
        return self.address & 0x7FF

    def boss_hit(self):
        return (
            self.cell == 0x4A5
            and self.pc == 0xC476
            and self.mode == 2
            and self.kind == self.floor + 3
            and self.old < 128 <= self.new
        )

    def describe(self):
        return (
            f"row {self.row} cycle {self.cycle} PC ${self.pc:04X} "
            f"${self.address:04X} {self.old} -> {self.new}"
        )


def require(condition, message):
    if not condition:
        raise ValueError(message)


def build(target):
    src = ENGINE / "src"
    library = (src / "lib.rs").read_bytes() + b'\ninclude!(env!("TRACE"));\n'
    subprocess.run(
        ["rustc", "--edition=2024", "-O", "-o", target, "-"],
        cwd=src,
        input=library,
        check=True,
        env=dict(
            os.environ, OUT_DIR=str(ENGINE / "wasm"), TRACE=str(HERE / "Trace.rs")
        ),
    )


def trace(target, rom, pads):
    raw = subprocess.check_output([target], input=rom + pads)
    events, indices = [], {}
    last = {}
    for line in raw.decode("ascii").splitlines():
        if line.startswith("index "):
            pc, op, low, high, n = map(int, line.split()[1:])
            indices[pc] = (op, low, high, n)
            continue
        e = Write(*map(int, line.split()))
        require(not events or events[-1].cycle < e.cycle, f"unordered {e.describe()}")
        if e.cell in last:
            require(last[e.cell] == e.old, f"missed write before {e.describe()}")
        last[e.cell] = e.new
        events.append(e)
    return events, indices


def changes(events, cell):
    return [e for e in events if e.cell == cell and e.old != e.new]


def controls(target):
    # Two NROM programs leave the same floor value in RAM. One skips
    # the middle value. The other increments twice, retaining dummy writes.
    for mirror in (0x005F, 0x085F, 0x105F, 0x185F):
        for jumps in (True, False):
            code = bytes([0xA9, 0, 0x85, 0x5F])  # LDA #0, STA $5F
            if jumps:
                code += bytes([0xA9, 2, 0x8D]) + mirror.to_bytes(2, "little")
            else:
                code += (bytes([0xEE]) + mirror.to_bytes(2, "little")) * 2
            # $205F is a PPU register mirror, outside mirrored CPU RAM.
            code += bytes([0xA9, 7, 0x8D, 0x5F, 0x20])
            code += bytes([0x4C, len(code), 0x80])
            image = bytearray(40976)
            image[:6] = b"NES\x1a\x02\x01"
            image[16 : 16 + len(code)] = code
            image[16 + 0x7FFC : 16 + 0x7FFE] = b"\x00\x80"
            writes, _ = trace(target, image, b"")
            require(writes and writes[0].new == 0, "missing initialization")
            sample = writes[1:]
            expected = [(0, 2)] if jumps else [(0, 0), (0, 1), (1, 1), (1, 2)]
            require(
                [(w.old, w.new) for w in sample] == expected
                and all(
                    w.address == mirror and w.row == -1 and w.floor == w.new
                    for w in sample
                ),
                f"wrong write sequence for ${mirror:04X}",
            )
    print("Passed 8 one-picture controls at $005F, $085F, $105F and $185F.")


def inputs(pads):
    start = next((i for i, p in enumerate(pads) if p), None)
    require(start is not None and pads[start] == 8, "expected Start alone")
    for i, p in enumerate(pads[start + 1 :], start + 2):
        require(
            not (p & 12 or p & 48 == 48 or p & 192 == 192),
            f"row {i}: command or opposed directions",
        )
    return start + 1


def check_indices(indices):
    # The static scan restricts the index only where a store could alias
    # a floor byte. Compare those bounds with concrete writes, including
    # repeated writes. Unvisited instructions contribute no evidence.
    tested = 0
    writes = 0
    for pc, (op, low, high, n) in indices.items():
        if op in (0x96, 0x91):
            continue
        mode = "AbsY" if op == 0x99 else "ZpX"
        limits = check_floor.indices(pc, mode)
        if len(limits) < 256:
            require(
                low in limits and high in limits,
                f"${pc:04X} expected {mode} {limits.start}..{limits.stop - 1}, saw {low}..{high}",
            )
            tested += 1
            writes += n
    print(f"Compared register limits at {tested} sites covering {writes:,} writes.")


def report(events, start, expected):
    active = [e for e in events if e.row >= start]
    floors = changes(active, 0x5F)
    gates = [e for e in changes(active, 0x51) if e.new == 3]
    defeats = [e for e in active if e.boss_hit()]
    deaths = [e for e in changes(active, 0x5C) if e.new < e.old]
    print(
        f"{len(gates)} stair entries, {len(defeats)} boss underflows, {len(deaths)} life losses"
    )
    for cell in (0x55, 0x58, 0x59, 0x5F):
        sites = Counter(e.pc for e in events if e.cell == cell)
        summary = ", ".join(f"${pc:04X} x {n}" for pc, n in sorted(sites.items()))
        print(f"  ${cell:04X} all writes including boot: {summary}")
    for e in active:
        if e.old != e.new and e.cell in check_floor.WATCH | {0x5C}:
            print(" ", e.describe())
    # Associate hits only within the current play phase, even when the
    # player dies and the same floor starts again.
    prior = None
    for e in active:
        if e.cell == 0x51 and e.old != e.new and e.new == 2:
            prior = None
        if e.boss_hit():
            prior = e
        if not (e.cell == 0x51 and e.old != e.new and e.new == 3):
            continue
        before = (
            prior.describe()
            if prior and prior.floor == e.floor
            else "no prior boss underflow in this play phase"
        )
        print(
            f"  floor {e.floor + 1}: {before}\n"
            f"    {e.describe()} HP={e.boss} active={e.active} slot5={e.state}/{e.kind}"
            f" Thomas={e.health} X={e.x} probe={e.probe} direction={e.direction} knockout={e.down}"
        )
        for w in active:
            if w.row == e.row and w.cell in (0x4A6, 0x38D):
                print(
                    "    same row:",
                    w.describe(),
                    f"X={w.x} delta={w.cycle - e.cycle} cycles",
                )
    if expected:
        verify(active, gates, defeats, deaths, floors, expected)


def verify(active, gates, defeats, deaths, floors, expected):
    for name, group in [("stairs", gates), ("boss", defeats), ("loads", floors)]:
        rows = [w.row for w in group]
        require(
            rows == expected[name], f"{name}: expected {expected[name]}, saw {rows}"
        )
    require(not deaths, "lost a life on a pinned route")
    saved = changes(active, 0x58)
    require(
        [(e.pc, e.old, e.new) for e in saved]
        == [(0x8C44, i, i + 1) for i in range(5)] + [(0x8C4E, 5, 0)],
        "unexpected saved-floor sequence",
    )
    require(
        not changes(active, 0x55) and not changes(active, 0x59),
        "active player or player 2’s saved floor changed",
    )
    latest = {w.row: w for w in active}
    for i, e in enumerate(gates):
        require(
            e.pc == 0xA706 and e.old == 2 and e.floor == i,
            f"unexpected entry: {e.describe()}",
        )
        require(
            defeats[i].floor == i and defeats[i].cycle < e.cycle and e.boss >= 128,
            f"unexpected boss at {e.describe()}",
        )
        # The gate can fire before damage on this same row. Compare
        # the final value to the frame-level reference, never the
        # health at the gate to a post-damage observation.
        end = latest[e.row]
        require(
            end.health == expected["health"][i],
            f"row {e.row}: expected final health {expected['health'][i]}, saw {end.health}",
        )
    for i, e in enumerate(floors):
        require(
            e.pc == 0x8532
            and e.player == e.two == 0
            and e.one == e.new
            and e.old == i
            and e.new == i + 1,
            f"unexpected floor write: {e.describe()}",
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rom", type=Path, nargs="?")
    parser.add_argument("pads", type=Path, nargs="*")
    parser.add_argument("--writes", action="store_true", help="list each watched write")
    parser.add_argument(
        "--indices", action="store_true", help="show indexed write ranges"
    )
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "probe"
            build(target)
            controls(target)
            if args.rom is None:
                return
            require(args.pads, "supply one or more .pads files")
            rom = args.rom.read_bytes()
            cart = json.loads((GAME / "cartridge.json").read_bytes())
            require(
                sha256(rom).hexdigest() == cart["file_sha256"], "expected US cartridge"
            )
            pinned = {
                r["padsSha256"]: r
                for r in json.loads((GAME / "splits.json").read_bytes()).values()
                if "padsSha256" in r
            }
            for path in args.pads:
                pads = path.read_bytes()
                require(len(pads) <= 1_000_000, "too many rows")
                start = inputs(pads)
                key = sha256(pads).hexdigest()
                print(
                    f"{len(pads)} rows, SHA-256 {key}, {'pinned' if key in pinned else 'candidate'}",
                    flush=True,
                )
                events, indices = trace(target, rom, pads)
                if args.writes:
                    for w in events:
                        print(w.describe())
                if args.indices:
                    for pc, (op, low, high, n) in indices.items():
                        print(
                            f"${pc:04X} opcode ${op:02X} index {low}..{high}, {n} writes"
                        )
                report(events, start, pinned.get(key))
                check_indices(indices)
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
