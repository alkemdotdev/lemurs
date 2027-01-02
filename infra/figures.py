# /// script
# requires-python = ">=3.11"
# dependencies = ["fonttools[woff]", "pillow"]
# ///
"""Draw charts and diagrams in the Ember style of the Lemurs site.

This is the default for figures in pull requests, reports and articles. Import
it from a short script, pass measured data and open each file before sharing it.

    import sys; sys.path.insert(0, "infra")
    import figures
    figures.bars("speed.svg", "Super Mario Bros. replay speed",
                 "NTSC NES · RGB + 48kHz audio · 13 games",
                 [("Pac-Man", 1186, 1946)], unit=" frames/s",
                 setup="AMD Ryzen Threadripper · 3 trials")

Run that script with `uv run --with "fonttools[woff]" --with pillow FILE`.

    uv run infra/figures.py example DIR   draw one figure of each kind
    python3 infra/figures.py check FILE   list figures with a custom look

`check` takes SVG files or the Markdown of a pull request with local images.
"""

from __future__ import annotations

import base64
import html
import io
import re
import sys
from collections.abc import Callable, Sequence
from functools import cache
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FONTS = ROOT / "site/public/brand/fonts"
WIDTH = 1120

# The same values as site/src/styles/tokens.css and bench-nesemu's charts.
PAPER, INK, COVER, CREAM, FOOTER = "#d7bf9e", "#30221f", "#211b19", "#f0d6ad", "#322826"
MUTED, GRID, RULE, ROW = "#594135", "#b49a7b", "#785946", "#edd6b4"
TEAL, RED, OCHRE, ORANGE, FADED = "#34565b", "#8b3326", "#c18f45", "#b46233", "#a78d6f"
STRIPES = ("#c18f45", "#b46233", "#a54636", "#793f49", "#425f65")

# Ink is the state before a change, teal the state after it. Orange marks
# other programs and ochre a reference.
SERIES = {"before": INK, "after": TEAL, "other": ORANGE, "reference": OCHRE}
TONES = {
    "plain": (ROW, RULE),
    "before": ("#c9ab86", INK),
    "after": ("#b7c0b0", TEAL),
    "good": ("#b7c0b0", TEAL),
    "bad": ("#dfae91", RED),
    "reference": ("#e2c48d", "#8a6224"),
    "empty": (PAPER, GRID),
}

Value = float | None
Cell = str | tuple[str, str] | None


@cache
def _font_file(name: str) -> bytes:
    """Cut one static style from the site's variable fonts."""
    from fontTools.ttLib import TTFont
    from fontTools.varLib import instancer

    file, axes = {
        "display": (
            "fraunces-latin-full-normal.woff2",
            {"wght": 700, "SOFT": 90, "opsz": 80, "WONK": 1},
        ),
        "book": ("chivo-latin-wght-normal.woff2", {"wght": 410}),
        "bold": ("chivo-latin-wght-normal.woff2", {"wght": 700}),
    }[name]
    font = TTFont(FONTS / file, recalcTimestamp=False)
    known = {axis.axisTag for axis in font["fvar"].axes}
    font = instancer.instantiateVariableFont(font, {k: v for k, v in axes.items() if k in known})
    font.flavor = None
    out = io.BytesIO()
    font.save(out)
    return out.getvalue()


@cache
def _pillow_font(name: str, size: int):
    from PIL import ImageFont

    return ImageFont.truetype(io.BytesIO(_font_file(name)), size)


def text_width(text: str, size: float = 20, font: str = "book") -> float:
    return _pillow_font(font, 100).getlength(text) * size / 100 * 1.02


def wrap(text: str, room: float, size: float = 20, font: str = "book") -> list[str]:
    lines: list[str] = []
    line = ""
    for word in text.split(" "):
        longer = f"{line} {word}".strip()
        if line and text_width(longer, size, font) > room:
            lines.append(line)
            line = word
        else:
            line = longer
    return [*lines, line]


def _embedded_fonts(used: dict[str, str]) -> str:
    """Embed the glyphs in use, because an <img> cannot load the site's fonts."""
    from fontTools import subset
    from fontTools.ttLib import TTFont

    rules = ""
    for name, family, weight in (
        ("display", "Fraunces", 700),
        ("book", "Chivo", 400),
        ("bold", "Chivo", 700),
    ):
        if not used[name]:
            continue
        options = subset.Options()
        options.layout_features = ["kern", "liga"]
        options.hinting = False
        font = TTFont(io.BytesIO(_font_file(name)), recalcTimestamp=False)
        subsetter = subset.Subsetter(options)
        subsetter.populate(text=used[name])
        subsetter.subset(font)
        font.flavor = "woff2"
        out = io.BytesIO()
        font.save(out)
        data = base64.b64encode(out.getvalue()).decode()
        rules += (
            f"@font-face{{font-family:{family};font-weight:{weight};"
            f"src:url(data:font/woff2;base64,{data}) format('woff2')}}"
        )
    return f"<style>{rules}</style>"


class Sheet:
    """A dark sleeve with the title, warm paper for the figure and a footer."""

    def __init__(self, title: str, subtitle: str, description: str = "") -> None:
        self.title, self.description = title, description or subtitle
        self.body: list[str] = []
        self.footer: list[tuple[str, str]] = []
        self.used = {"display": "", "book": "", "bold": ""}
        self.heading: list[tuple[float, str, int, str]] = []
        y = 49.0
        size = 34 if text_width(title, 34, "display") <= 950 else 30
        for line in wrap(title, 950, size, "display"):
            self.heading.append((y, line, size, "display"))
            y += size + 4
        y += 4
        size = 22 if text_width(subtitle, 22) <= 900 else 20
        for line in wrap(subtitle, 900, size):
            self.heading.append((y, line, size, "book"))
            y += size + 6
        self.sleeve = y - size + 16
        self.y = self.sleeve + 38

    def text(
        self,
        x: float,
        y: float,
        text: str,
        size: float = 20,
        fill: str = INK,
        bold: bool = False,
        anchor: str = "start",
    ) -> None:
        self.body.append(self._text(x, y, text, size, fill, "bold" if bold else "book", anchor))

    def _text(
        self,
        x: float,
        y: float,
        text: str,
        size: float,
        fill: str,
        font: str,
        anchor: str = "start",
    ) -> str:
        self.used[font] += text
        weight = "" if font == "book" else ' font-weight="700"'
        family = ' font-family="Fraunces,Georgia,serif"' if font == "display" else ""
        align = "" if anchor == "start" else f' text-anchor="{anchor}"'
        return (
            f'<text x="{x:.1f}" y="{y:.1f}" font-size="{size:g}" fill="{fill}"'
            f"{weight}{family}{align}>{html.escape(text)}</text>"
        )

    def rect(
        self, x: float, y: float, w: float, h: float, fill: str, stroke: str = "", radius: float = 0
    ) -> None:
        edge = f' stroke="{stroke}" stroke-width="2"' if stroke else ""
        corner = f' rx="{radius:g}"' if radius else ""
        self.body.append(
            f'<rect x="{x:.1f}" y="{y:.1f}" width="{max(w, 0):.1f}" height="{h:.1f}"'
            f' fill="{fill}"{corner}{edge}/>'
        )

    def line(
        self, x1: float, y1: float, x2: float, y2: float, color: str = GRID, width: float = 1
    ) -> None:
        self.body.append(
            f'<path d="M{x1:.1f} {y1:.1f}L{x2:.1f} {y2:.1f}" stroke="{color}"'
            f' stroke-width="{width:g}" fill="none"/>'
        )

    def arrow(self, x1: float, x2: float, y: float) -> None:
        self.line(x1, y, x2 - 11, y, INK, 2.5)
        self.body.append(f'<path d="M{x2:.1f} {y:.1f}l-11 -6v12z" fill="{INK}"/>')

    def box(self, x: float, y: float, w: float, h: float, label: str, tone: str = "plain") -> None:
        fill, edge = TONES[tone]
        self.rect(x, y, w, h, fill, edge, 3)
        size = next(
            (
                s
                for s in (20, 19, 18, 17, 16, 15)
                if all(text_width(word, s) <= w - 16 for word in label.split())
            ),
            14,
        )
        lines = wrap(label, w - 16, size)
        for i, line in enumerate(lines):
            self.text(
                x + w / 2,
                y + h / 2 + size * 0.35 + (i - (len(lines) - 1) / 2) * size * 1.25,
                line,
                size,
                anchor="middle",
            )

    def legend(self, names: Sequence[tuple[str, str]]) -> None:
        x = 34.0
        for series, label in names:
            self.rect(x, self.y - 1, 18, 18, SERIES[series])
            self.text(x + 27, self.y + 15, label, bold=True)
            x += 63 + text_width(label, 20, "bold")
        self.y += 37

    def note(self, setup: str = "", note: str = "") -> None:
        """The host and trials in bold, then what a reader has to know."""
        if setup:
            self.footer += [(line, "bold") for line in wrap(setup, WIDTH - 68, 19, "bold")]
        if note:
            self.footer += [(line, "book") for line in wrap(note, WIDTH - 68, 18)]

    def save(self, path: str | Path) -> Path:
        edge, height, parts = self.sleeve, self.y + 14, []
        if self.footer:
            depth = 30 + 27 * len(self.footer)
            parts.append(
                f'<rect y="{height:.0f}" width="{WIDTH}" height="{depth}" fill="{FOOTER}"/>'
            )
            for i, (line, font) in enumerate(self.footer):
                size = 19 if font == "bold" else 18
                parts.append(self._text(34, height + 34 + 27 * i, line, size, CREAM, font))
            height += depth
        stripes = "".join(
            f'<path d="M0 {edge + i}H949Q{1025 + i} {edge + i} {1025 + i} {edge - 76}V0" stroke="{color}"/>'
            for i, color in zip(range(0, 25, 5), STRIPES)
        )
        heading = "".join(
            self._text(34, y, line, size, CREAM, font) for y, line, size, font in self.heading
        )
        svg = (
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{height:.0f}"'
            f' viewBox="0 0 {WIDTH} {height:.0f}" role="img" aria-labelledby="title desc"'
            f' font-family="Chivo,Arial,sans-serif" font-size="20" fill="{INK}">'
            f'<title id="title">{html.escape(self.title)}</title>'
            f'<desc id="desc">{html.escape(self.description)}</desc>{_embedded_fonts(self.used)}'
            f'<rect width="{WIDTH}" height="{height:.0f}" fill="{PAPER}"/>'
            f'<path d="M0 0H1025V{edge - 76}Q1025 {edge} 949 {edge}H0Z" fill="{COVER}"/>'
            f'<g fill="none" stroke-width="5">{stripes}</g>{heading}'
            + "\n".join([*self.body, *parts])
            + "</svg>\n"
        )
        path = Path(path)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(svg, encoding="utf-8")
        return path


def bars(
    path: str | Path,
    title: str,
    subtitle: str,
    rows: Sequence[tuple[str, Value, Value]],
    unit: str = "",
    form: Callable[[float], str] = "{:,.0f}".format,
    names: tuple[str, str] = ("Before", "This branch"),
    setup: str = "",
    note: str = "",
) -> Path:
    """Compare the same cases before and after a change. Rows: (case, before, after)."""
    sheet = Sheet(title, subtitle)
    sheet.legend([("before", names[0]), ("after", names[1])])
    label_room = min(340.0, max(text_width(row[0], 22, "bold") for row in rows))
    left = 58 + label_room
    values = [v for row in rows for v in row[1:] if v is not None]
    room = max(text_width(form(v) + unit, 22, "bold") for v in values) + 20
    scale = (WIDTH - 34 - room - left) / max(*values, 1e-9)
    for label, *pair in rows:
        sheet.line(18, sheet.y, WIDTH - 18, sheet.y)
        lines = wrap(label, 340, 22, "bold")
        for i, line in enumerate(lines):
            sheet.text(34, sheet.y + 45 + (i - (len(lines) - 1) / 2) * 26, line, 22, bold=True)
        for i, (series, value) in enumerate(zip(("before", "after"), pair)):
            y = sheet.y + 12 + 27 * i
            if value is None:
                sheet.text(left, y + 18, "not measured", 18, MUTED)
                continue
            sheet.rect(left, y, max(value * scale, 3), 23, SERIES[series])
            sheet.text(
                left + max(value * scale, 3) + 11,
                y + 19,
                form(value) + unit,
                22,
                SERIES[series],
                bold=True,
            )
        sheet.y += 76
    sheet.line(18, sheet.y, WIDTH - 18, sheet.y, RULE, 2)
    sheet.y += 4
    sheet.note(setup, note)
    return sheet.save(path)


def ranking(
    path: str | Path,
    title: str,
    subtitle: str,
    groups: Sequence[tuple[str, str, Sequence[tuple[str, float]]]],
    baseline: float,
    unit: str,
    versus: str,
    highlight: str = "",
    setup: str = "",
    note: str = "",
) -> Path:
    """One bar per row with its value and its ratio to a baseline.

    Groups: (heading, series, [(label, value), ...]). Name the baseline in the subtitle."""
    sheet = Sheet(title, subtitle)
    rows = [row for group in groups for row in group[2]]
    left = 56 + max(text_width(label, 21, "bold") for label, _ in rows)
    right = WIDTH - 34.0
    scale = (right - 245 - left) / max(value for _, value in rows)
    for i, (heading, series, members) in enumerate(groups):
        if i:
            sheet.line(18, sheet.y, WIDTH - 18, sheet.y, RULE, 2)
            sheet.y += 21
        sheet.text(34, sheet.y + 8, heading, 19, bold=True)
        if not i:
            sheet.text(right - 112, sheet.y + 8, unit, 19, bold=True, anchor="end")
            sheet.text(right, sheet.y + 8, versus, 19, bold=True, anchor="end")
        sheet.y += 24
        for label, value in members:
            strong = label == highlight
            if strong:
                sheet.rect(18, sheet.y, WIDTH - 36, 42, ROW)
            color = TEAL if strong else SERIES[series]
            sheet.line(18, sheet.y, WIDTH - 18, sheet.y)
            sheet.text(34, sheet.y + 28, label, 21, bold=strong)
            sheet.rect(left, sheet.y + 11, max(value * scale, 3), 20, color)
            sheet.text(right - 112, sheet.y + 28, f"{value:,.0f}", 21, bold=strong, anchor="end")
            sheet.text(
                right, sheet.y + 28, f"{value / baseline:.2f}×", 21, color, bold=True, anchor="end"
            )
            sheet.y += 42
    sheet.line(18, sheet.y, WIDTH - 18, sheet.y, RULE, 2)
    sheet.y += 4
    sheet.note(setup, note)
    return sheet.save(path)


def flow(
    path: str | Path,
    title: str,
    subtitle: str,
    tracks: Sequence[tuple[str, str, Sequence[str | tuple[str, str]]]],
    setup: str = "",
    note: str = "",
) -> Path:
    """Steps from left to right, one track before and one after the change.

    Tracks: (series, label, steps). A step is a text or (text, tone)."""
    sheet = Sheet(title, subtitle)
    count = max(len(steps) for _, _, steps in tracks)
    gap = 34.0
    width = (WIDTH - 68 - gap * (count - 1)) / count
    for series, label, steps in tracks:
        sheet.rect(34, sheet.y, 18, 18, SERIES[series])
        sheet.text(61, sheet.y + 16, label, 21, bold=True)
        sheet.y += 34
        pairs = [step if isinstance(step, tuple) else (step, "plain") for step in steps]
        height = 26 + 25 * max(len(wrap(text, width - 16)) for text, _ in pairs)
        for i, (text, tone) in enumerate(pairs):
            x = 34 + i * (width + gap)
            sheet.box(x, sheet.y, width, height, text, tone)
            if i:
                sheet.arrow(x - gap + 4, x - 4, sheet.y + height / 2)
        sheet.y += height + 26
    sheet.y -= 10
    sheet.note(setup, note)
    return sheet.save(path)


def lanes(
    path: str | Path,
    title: str,
    subtitle: str,
    columns: Sequence[str],
    rows: Sequence[tuple[str, Sequence[Cell]]],
    mark: int | None = None,
    head: str = "",
    setup: str = "",
    note: str = "",
) -> Path:
    """A timing diagram. Each row has one cell per column, and equal neighbors join.

    A cell is a text, (text, tone) or None. `mark` highlights the decisive column."""
    sheet = Sheet(title, subtitle)
    left = 54 + min(286.0, max(text_width(row[0], 20, "bold") for row in rows))
    width = (WIDTH - 34 - left) / len(columns)
    if head or any(columns):
        sheet.text(34, sheet.y + 18, head, 18, MUTED)
        for i, column in enumerate(columns):
            sheet.text(left + width * (i + 0.5), sheet.y + 18, column, 18, MUTED, anchor="middle")
        sheet.y += 32
    heights = [max(50, 25 * len(wrap(label, 286, 20, "bold")) + 8) + 4 for label, _ in rows]
    if mark is not None:
        sheet.rect(left + width * mark, sheet.y - 4, width, sum(heights) + 4, ROW)
    for (label, cells), height in zip(rows, heights):
        lines = wrap(label, 286, 20, "bold")
        for i, line in enumerate(lines):
            sheet.text(
                34, sheet.y + height / 2 + 5 + (i - (len(lines) - 1) / 2) * 25, line, bold=True
            )
        start = 0
        while start < len(cells):
            end = start
            while end + 1 < len(cells) and cells[end + 1] == cells[start]:
                end += 1
            cell = cells[start]
            if cell is not None:
                text, tone = cell if isinstance(cell, tuple) else (cell, "plain")
                sheet.box(
                    left + width * start + 2,
                    sheet.y + 5,
                    width * (end - start + 1) - 4,
                    height - 14,
                    text,
                    tone,
                )
            start = end + 1
        sheet.y += height
    sheet.y += 4
    sheet.note(setup, note)
    return sheet.save(path)


def parts(
    path: str | Path,
    title: str,
    subtitle: str,
    tracks: Sequence[tuple[str, Sequence[tuple[str, float, str]]]],
    setup: str = "",
    note: str = "",
) -> Path:
    """A whole divided to scale: a memory range, a file or a share of time.

    Tracks: (label, [(text, weight, tone), ...])."""
    sheet = Sheet(title, subtitle)
    for label, pieces in tracks:
        sheet.text(34, sheet.y + 18, label, 21, bold=True)
        sheet.y += 31
        total = sum(weight for _, weight, _ in pieces)
        room = WIDTH - 68
        height = 24 + 25 * max(
            len(wrap(text, room * weight / total - 16)) for text, weight, _ in pieces
        )
        x = 34.0
        for text, weight, tone in pieces:
            width = room * weight / total
            sheet.box(x + 1, sheet.y, width - 3, height, text, tone)
            x += width
        sheet.y += height + 20
    sheet.y -= 6
    sheet.note(setup, note)
    return sheet.save(path)


def pictures(
    path: str | Path,
    title: str,
    subtitle: str,
    panels: Sequence[tuple[str, str, str | Path, Sequence[tuple[int, int, int, int]]]],
    scale: int | None = None,
    setup: str = "",
    note: str = "",
) -> Path:
    """Captures side by side, enlarged by a whole number without smoothing.

    Panels: (series, label, image file, boxes). Boxes are in source pixels.
    Writes a lossless WebP, so name the output accordingly."""
    from PIL import Image, ImageDraw

    images = [Image.open(panel[2]).convert("RGB") for panel in panels]
    w, h = images[0].size
    if any(image.size != (w, h) for image in images):
        raise ValueError("all pictures need the same size")
    gap, count, k = 28, len(panels), 2
    zoom = scale or max(1, (WIDTH - 68 - gap * (count - 1)) // count // w)
    total = count * w * zoom + gap * (count - 1)
    wide = max(WIDTH, total + 68)
    sheet = Sheet(title, subtitle)
    sheet.note(setup, note)
    depth = 30 + 27 * len(sheet.footer) if sheet.footer else 0
    top = int(sheet.sleeve + 72)
    height = top + h * zoom + 30 + depth
    out = Image.new("RGB", (wide * k, height * k), PAPER)

    # Draw the sleeve at four times its size and shrink it for smooth curves.
    edge, shift, fine = sheet.sleeve, wide - WIDTH, 2 * k
    cover = Image.new("RGB", (wide * fine, int(edge + 30) * fine), PAPER)
    pen = ImageDraw.Draw(cover)
    for grow, color in [*((5 * i + 2.5, STRIPES[i]) for i in (4, 3, 2, 1, 0)), (-2.5, COVER)]:
        pen.rectangle((0, 0, (949 + shift) * fine, (edge + grow) * fine), fill=color)
        pen.rectangle((0, 0, (1025 + shift + grow) * fine, (edge - 76) * fine), fill=color)
        pen.ellipse(
            (
                (873 + shift - grow) * fine,
                (edge - 152 - grow) * fine,
                (1025 + shift + grow) * fine,
                (edge + grow) * fine,
            ),
            fill=color,
        )
    out.paste(cover.resize((wide * k, int(edge + 30) * k), Image.Resampling.LANCZOS), (0, 0))

    pen = ImageDraw.Draw(out)
    for y, line, size, font in sheet.heading:
        pen.text((34 * k, y * k), line, CREAM, _pillow_font(font, size * k), anchor="ls")
    x = (wide - total) // 2
    for (series, label, _, boxes), image in zip(panels, images):
        pen.rectangle((x * k, (top - 35) * k, (x + 17) * k, (top - 18) * k), fill=SERIES[series])
        pen.text(
            ((x + 27) * k, (top - 20) * k), label, INK, _pillow_font("bold", 21 * k), anchor="ls"
        )
        out.paste(
            image.resize((w * zoom * k, h * zoom * k), Image.Resampling.NEAREST), (x * k, top * k)
        )
        pen.rectangle(
            ((x - 2) * k, (top - 2) * k, (x + w * zoom + 1) * k, (top + h * zoom + 1) * k),
            outline=INK,
            width=2 * k,
        )
        for bx, by, bw, bh in boxes:
            for inset, color in ((0, CREAM), (2, RED)):
                pen.rectangle(
                    (
                        (x + bx * zoom - 4 + inset) * k,
                        (top + by * zoom - 4 + inset) * k,
                        (x + (bx + bw) * zoom + 3 - inset) * k,
                        (top + (by + bh) * zoom + 3 - inset) * k,
                    ),
                    outline=color,
                    width=2 * k,
                )
        x += w * zoom + gap
    if depth:
        pen.rectangle((0, (height - depth) * k, wide * k, height * k), fill=FOOTER)
        for i, (line, font) in enumerate(sheet.footer):
            size = 19 if font == "bold" else 18
            pen.text(
                (34 * k, (height - depth + 34 + 27 * i) * k),
                line,
                CREAM,
                _pillow_font(font, size * k),
                anchor="ls",
            )
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    out.save(path, lossless=True, quality=100, method=6)
    return path


def differences(svg: str) -> list[str]:
    """What separates a figure from the Ember style. An empty list means none."""
    found = []
    colors = {color.lower() for color in re.findall(r"#[0-9a-fA-F]{6}\b", svg)}
    if PAPER not in colors:
        found.append(f"no warm paper {PAPER}")
    if COVER not in colors:
        found.append(f"no dark sleeve {COVER} behind the title")
    if missing := [stripe for stripe in STRIPES if stripe not in colors]:
        found.append(f"missing stripes {', '.join(missing)}")
    if "Fraunces" not in svg or "Chivo" not in svg:
        found.append("titles need Fraunces and text needs Chivo")
    if not re.search(r"<title\b[^>]*>[^<]+</title>", svg):
        found.append("no <title>")
    if re.search(r'fill="(?:#fff(?:fff)?|white)"', svg, re.IGNORECASE):
        found.append("white fill")
    return found


def check(paths: Sequence[str]) -> int:
    """Report each figure and return how many have a custom look."""
    figures: list[Path] = []
    for path in map(Path, paths):
        if path.suffix == ".md":
            links = re.findall(r"!\[[^\]]*\]\(([^)\s]+)\)", path.read_text(encoding="utf-8"))
            figures += [path.parent / link for link in links if "://" not in link]
        else:
            figures.append(path)
    custom = 0
    for figure in figures:
        if figure.suffix != ".svg":
            print(f"look    {figure}: open this picture and compare it with the style")
            continue
        if found := differences(figure.read_text(encoding="utf-8")):
            custom += 1
            print(f"custom  {figure}: {'; '.join(found)}")
        else:
            print(f"ember   {figure}")
    if custom:
        print(
            "Keep a custom look if someone asked for it or the figure has a reason. Say why.\n"
            "Otherwise redraw it with infra/figures.py. See .agents/skills/lemurs-pr/SKILL.md."
        )
    return custom


def example(folder: str) -> None:
    """Draw the figures in the pull request guide from data in this repository."""
    import json
    from statistics import median

    rows = []
    for scene, label in (("scroll", "Scrolling"), ("sprites", "64 sprites"), ("audio", "Sound")):
        report = json.loads((ROOT / f"benchmarks/nesemu/example/{scene}/raw.json").read_text())
        speed = {
            engine["name"]: report["frames"]
            * 1e9
            / median(t["elapsed_ns"] for t in engine["samples"])
            for engine in report["engines"]
            if engine["mode"] == "av" and engine["status"] == "measured"
        }
        rows.append((label, speed["Lemurs native"], speed["Lemurs event-driven"]))
    bars(
        f"{folder}/ember-bars.svg",
        "NES replay speed on three scenes",
        "NTSC · RGB + 48kHz audio",
        rows,
        unit=" frames/s",
        names=("Lemurs native", "Lemurs event-driven"),
        setup=f"{report['cpu']} · {report['rounds']} trials · {report['frames']} frames per trial",
    )
    flow(
        f"{folder}/ember-flow.svg",
        "Switchback, the first hazard at 160 progress units",
        "The game checks only where the glider lands",
        [
            ("before", "Boost immediately", ["Boost", ("Land on 160", "bad"), "Stop"]),
            ("after", "Wait 1 racing tick", ["Reach 159", "Boost", ("Land on 161", "good")]),
        ],
    )


if __name__ == "__main__":
    match sys.argv[1:]:
        case ["check", *paths] if paths:
            check(paths)
        case ["example", folder]:
            example(folder)
        case _:
            sys.exit(__doc__)
