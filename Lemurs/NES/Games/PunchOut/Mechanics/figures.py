"""Draw the figures of Mechanics.md from mechanics.json.

Run from the repository root:

    uv run --with "fonttools[woff]" --with pillow Lemurs/NES/Games/PunchOut/Mechanics/figures.py
"""

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[4] / "infra"))
import figures  # noqa: E402
from figures import GRID, INK, MUTED, RED, TEAL, WIDTH, Sheet  # noqa: E402

TYSON = json.loads((HERE / "mechanics.json").read_text())["tyson"]


def percent(odds):
    return f"{100 * odds[0] / odds[1]:.3g}%"


def head(sheet, x, y, dx, dy):
    """An arrowhead at (x, y) that points along (dx, dy)."""
    a, b = (x - 11 * dx + 6 * dy, y - 11 * dy - 6 * dx), (x - 11 * dx - 6 * dy, y - 11 * dy + 6 * dx)
    sheet.body.append(f'<path d="M{x} {y}L{a[0]} {a[1]}L{b[0]} {b[1]}z" fill="{INK}"/>')


def path(sheet, points):
    for (x1, y1), (x2, y2) in zip(points, points[1:]):
        sheet.line(x1, y1, x2, y2, INK, 2.5)
    (x1, y1), (x2, y2) = points[-2:]
    length = abs(x2 - x1) + abs(y2 - y1)
    head(sheet, x2, y2, (x2 - x1) / length, (y2 - y1) / length)


def pattern():
    """The chain before 1:30 as a loop of six uppercuts."""
    early = TYSON["early"]
    nodes = early["nodes"]
    name = {n["id"]: f"{i}. {'Left' if 'left' in n['punch'] else 'Right'} side" for i, n in enumerate(nodes, 1)}

    def labels(source, target):
        found = [e for e in early["edges"] if (e["from"], e["to"]) == (source, target)]
        return [
            f"{e['pictures']} pictures, {percent(e['odds'])}"
            for e in sorted(found, key=lambda e: e["pictures"])
        ]

    sheet = Sheet(
        "Mike Tyson’s uppercuts before 1:30",
        "Punch-Out!! NTSC · Waits while he stands ready · Chance of leaving each box that way",
        "Six uppercuts in a loop. After the second one he repeats the first with 5 in 16.",
    )
    wide, tall = 190.0, 76.0
    xs = [34.0, 465.0, 896.0]
    top, bottom = sheet.y + 74, sheet.y + 326
    ids = [n["id"] for n in nodes]
    places = dict(zip(ids, [(xs[0], top), (xs[1], top), (xs[2], top), (xs[2], bottom), (xs[1], bottom), (xs[0], bottom)]))
    for i, (x, y) in places.items():
        sheet.box(x, y, wide, tall, name[i])

    def caption(x, y, lines, anchor="middle"):
        for k, line in enumerate(lines):
            sheet.text(x, y + 23 * k, line, 18, INK, k == 0 and len(lines) > 1, anchor)

    middle = tall / 2
    for a, b, x in ((0, 1, xs[0]), (1, 2, xs[1])):
        path(sheet, [(x + wide + 4, top + middle), (x + 431 - 4, top + middle)])
        caption(x + wide + 120, top + middle + 27, labels(ids[a], ids[b]))
    for a, b, x in ((3, 4, xs[2]), (4, 5, xs[1])):
        path(sheet, [(x - 4, bottom + middle), (x - 431 + wide + 4, bottom + middle)])
        caption(x - 120, bottom + middle + 27, labels(ids[a], ids[b]))
    path(sheet, [(xs[2] + wide / 2, top + tall + 4), (xs[2] + wide / 2, bottom - 4)])
    caption(xs[2] + wide / 2 - 14, (top + tall + bottom) / 2 + 6, labels(ids[2], ids[3]), "end")
    path(sheet, [(xs[0] + wide / 2, bottom - 4), (xs[0] + wide / 2, top + tall + 4)])
    caption(xs[0] + wide / 2 + 16, top + tall + 62, labels(ids[5], ids[0]), "start")
    # Go back from the second uppercut to the first.
    path(sheet, [(xs[1] + wide / 2, top - 4), (xs[1] + wide / 2, top - 40), (xs[0] + wide / 2, top - 40), (xs[0] + wide / 2, top - 4)])
    sheet.text((xs[0] + xs[1] + wide) / 2, top - 50, " or ".join(labels(ids[1], ids[0])), 18, anchor="middle")
    sheet.y = bottom + tall + 40
    sheet.note(
        f"He starts at 1 after the bell and after each knockdown, and first waits {early['firstWait']} pictures.",
        "Left and right name the side of Little Mac that the punch comes at. Bold marks the shortest wait.",
    )
    sheet.save(HERE / "tyson-pattern.svg")


def waits():
    """The spread of the total wait before the first knockdown."""
    data, plan = TYSON["firstKnockdownWaits"], TYSON["plans"][0]
    values, start, step = data["perMillion"], data["from"], data["step"]
    sheet = Sheet(
        "Mike Tyson’s waits before his first knockdown",
        "Punch-Out!! NTSC · 10 uppercuts, 9 waits between them · Independent random bytes",
        f"The shortest total is {plan['shortest']} pictures and the median is {plan['median']} pictures.",
    )
    left, base, high = 96.0, sheet.y + 318, 270.0
    width = (WIDTH - 34 - left) / len(values)
    for part in range(0, 9, 2):
        y = base - high * part / 9
        sheet.line(left, y, WIDTH - 34, y, GRID)
        sheet.text(left - 12, y + 6, f"{part}%", 18, MUTED, anchor="end")
    for i, value in enumerate(values):
        tall = high * value / 90000
        first, median = i == 0, start + step * i <= plan["median"] < start + step * (i + 1)
        sheet.rect(left + width * i + 2, base - tall, width - 4, tall, TEAL if first else RED if median else INK)
        if i % 4 == 0:
            sheet.text(left + width * i, base + 25, str(start + step * i), 18, MUTED, anchor="middle")
    sheet.line(left, base, WIDTH - 34, base, INK, 2)
    sheet.line(left + width / 2, base - 20, left + width / 2, base - 178, TEAL, 2)
    sheet.text(left + 4, base - 212, f"{plan['shortest']} pictures", 20, TEAL, True)
    sheet.text(left + 4, base - 188, percent(plan["odds"]), 20, TEAL, True)
    spot = left + width * ((plan["median"] - start) // step + 0.5)
    sheet.text(spot, base - high + 4, f"Median {plan['median']} pictures", 20, RED, True, "middle")
    sheet.text((left + WIDTH - 34) / 2, base + 54, "Total wait in pictures, in steps of 10 pictures", 18, MUTED, anchor="middle")
    sheet.y = base + 66
    sheet.note(
        "Computed from the script model. Little Mac takes 10 points after every uppercut.",
        "Share of plays in each step. Counts only the pictures that Tyson stands ready between uppercuts.",
    )
    sheet.save(HERE / "tyson-waits.svg")


def stun():
    """The second punch of a stun, pressed on ten consecutive pictures."""
    one, five = ("1", "plain"), ("5", "good")
    figures.lanes(
        HERE / "stun-window.svg",
        "Mike Tyson’s stun leaves one 5-point press",
        "Punch-Out!! NTSC · First uppercut ducked · First punch pressed on picture 130",
        [str(p) for p in range(156, 167)],
        [
            ("Stun pictures left before the hit", [str(n) if n else ("0", "empty") for n in [9, 8, 7, 6, 5, 4, 3, 2, 1, 0, 0]]),
            ("Points Tyson loses", [one] * 8 + [five] + [("miss", "bad")] * 2),
        ],
        mark=8,
        head="Press picture",
        setup="Lean 6502 running the cartridge from one RAM dump at the bell. Pictures count from the bell.",
        note="The punch lands 11 pictures after the press. The stun timer drops to 0 earlier in the picture of the hit.",
    )


if __name__ == "__main__":
    pattern()
    waits()
    stun()
