"""Check the five single-boss movement rules against pinned QuickNES RAM rows."""

import argparse
import json
from collections import Counter
from hashlib import sha256
from pathlib import Path

GAME = Path(__file__).resolve().parents[1]
LIMIT = {2: 8, 3: 8, 4: 8, 5: 10, 6: 13, 7: 18, 8: 13}
# One-based floor -> minimum normalized player X, boss X and gap in pixels.
BOUNDS = {
    1: (118, 111, 6),
    2: (119, 112, 7),
    3: (120, 111, 9),
    4: (124, 112, 12),
    5: (120, 103, 13),
}


def expect(key, actual, expected):
    if actual != expected:
        raise ValueError(f"{key} expected {expected}, saw {actual}")


def position(row, slot):
    return row[0xCE + slot] + 256 * row[0xDF + slot]


def attempt(row):
    """Read fixed world coordinates and verify all six cached measurements."""
    p, walk, fraction = position(row, 6), row[0x67], row[0x49E]
    if walk > 2:
        raise ValueError(f"expected walk code 0, 1 or 2, saw {walk}")
    blocked = False
    for slot in range(6):
        x = position(row, slot)
        if max(p, x) >= 32768:
            raise ValueError(f"slot {slot} outside geometry domain at {x}, player {p}")
        d = x - p
        cached = row[0x4DC + slot] + 256 * row[0x4E3 + slot]
        # $B9D8 complements a negative delta. Otherwise only the low byte decrements.
        stored = ~d if d < 0 else (d & 0xFF00) + ((d - 1) & 255)
        expect(f"slot {slot} distance", cached, stored)
        expect(f"slot {slot} side", row[0x4EA + slot], int(d <= 0))
        ahead = d < 0 if walk == 2 else d > 0
        if ahead and abs(d) <= LIMIT.get(row[0x87 + slot], 0):
            blocked = True
    if not walk or blocked:
        return p, fraction
    step = 1 + (fraction >= 224)
    return p + (step if walk == 1 else -step), (fraction + 32) % 256


def response(floor, boss, gap, player_after, end):
    """Check the final coordinate after Thomas and the boss both move.

    A shove can bring the staff fighter from 111 px to the 112 px clamp.
    >>> response(1, 111, 7, 118, 112)
    True

    The thrower can advance after the push only from an old gap above 80 px.
    >>> [response(2, 128, gap, 206, 113) for gap in (80, 81)]
    [False, True]

    The Wizard measures 28 px from the new position, with a clamp at 112 px.
    >>> [response(4, 165, 66, 230, end) for end in (201, 202)]
    [False, True]
    >>> response(4, 124, 12, 136, 112)
    True

    Mr. X needs at least 22 px to lunge. Check his retreat before subtraction.
    >>> [response(5, 120, gap, 141, 127) for gap in (21, 22)]
    [False, True]
    >>> [response(5, x, 24, x+24, x-9) for x in (111, 112)]
    [False, True]
    """

    def walk(start):
        advance = end == start + 1 and gap > {2: 80, 4: 64}.get(floor, 32)
        retreat = end == start - 1 and start >= (113 if floor in (2, 4) else 112)
        return start == end or advance or retreat

    if walk(boss):
        return True
    if floor == 1:
        return end == max(112, boss - 14)
    if floor == 2:
        return walk(max(112, boss - 16))
    if floor == 4:
        return end == max(112, player_after - 28)
    if floor == 5:
        return (end == boss + 7 and gap >= 22) or (end == boss - 9 and boss >= 112)
    return False


def check_floor(ram, floor, ready, knockout):
    right = floor in (2, 4)

    def normalize(x):
        return 1792 - x if right else x

    steps = Counter()
    for frame in range(ready, knockout + 1):
        start = (frame - 2) * 2048
        before = ram[start : start + 2048]
        after = ram[start + 2048 : start + 4096]
        p, boss = (normalize(position(before, s)) for s in (6, 5))
        gap = p - boss
        finish = normalize(position(after, 5))
        try:
            if frame == ready:
                expect("start", (p, boss), (1663, 224))
            expect(
                "phase, mode, floor index",
                (before[0x50], before[0x51], before[0x5F]),
                (1, 2, floor - 1),
            )
            expect("floor direction", before[0x372], int(right))
            scroll = max(64, min(1536, p - 128))
            offset = scroll + 128 - p
            if right:
                scroll, offset = 1536 - scroll, -offset
            expect("scroll", before[0x12] + 256 * before[0x65], scroll)
            expect("camera offset", before[0x64], offset & 255)
            if floor == 4 and (before[0x39B] or 8 in before[0x87:0x8D]):
                raise ValueError("Wizard double outside single-boss model")
            expect("boss type", before[0x8C], floor + 2)
            expect("boss facing", before[0xC5], int(not right))
            if not before[0x85] or max(before[0x4A5], before[0x4A6]) > 48:
                raise ValueError("expected two live fighters")
            if any(v < lo for v, lo in zip((p, boss, gap), BOUNDS[floor])) or p > 1776:
                raise ValueError(
                    f"outside live bounds {BOUNDS[floor]} at {(p, boss, gap)}"
                )
            expect("boss KO", after[0x4A5] >= 240, frame == knockout)
            requested, fraction = attempt(before)
            predicted = max(80, min(1776, normalize(requested)))
            expect("Thomas X", normalize(position(after, 6)), predicted)
            expect("walking fraction", after[0x49E], fraction)
            if not response(floor, boss, gap, predicted, finish):
                raise ValueError(
                    f"unexpected boss move {boss} to {finish} from gap {gap}"
                )
        except ValueError as e:
            raise ValueError(f"floor {floor}, frame {frame}: {e}") from e
        steps[finish - boss] += 1
    return steps


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "ram", type=Path, nargs="+", help="one 2,048-byte row per movie frame"
    )
    args = parser.parse_args()
    cases = {
        case["ramSha256"]: (key, case)
        for key, case in json.loads((GAME / "splits.json").read_text()).items()
        if "ramSha256" in case
    }
    counts = {floor: Counter() for floor in BOUNDS}
    for i, path in enumerate(args.ram, 1):
        name = f"trace {i}"
        try:
            ram = memoryview(path.read_bytes())
            digest = sha256(ram).hexdigest()
            if digest not in cases:
                parser.error(f"trace {i}: unknown or repeated RAM digest {digest}")
            name, case = cases.pop(digest)
            expect("RAM row size remainder", len(ram) % 2048, 0)
            for floor, steps in counts.items():
                steps.update(
                    check_floor(
                        ram, floor, case["ready"][floor - 1], case["boss"][floor - 1]
                    )
                )
        except OSError as e:
            parser.error(f"trace {i}: {e.strerror}")
        except ValueError as e:
            parser.error(f"{name}: {e}")
    for floor, steps in counts.items():
        print(
            f"Floor {floor}: {steps.total():,} updates, boss steps "
            + ", ".join(f"{d:+} px × {steps[d]:,}" for d in sorted(steps))
        )
    print(
        f"{len(args.ram)} traces, {sum(c.total() for c in counts.values()):,} updates checked."
    )


if __name__ == "__main__":
    main()
