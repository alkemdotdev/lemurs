"""Verify or update the annotated US source. Run with Python 3.10 or later."""

import argparse
import hashlib
import html
import json
import re
import subprocess
import tempfile
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
SOURCE = HERE / "Source"
IMAGE = "ba57badd19db565481c5d9d7f86bfa0a919725a9661144d69925f501c9a0f4a1"
ZERO_ASSETS = "b410dfad72b062e7f8fac0db39494fc30234c6b4f1ffdae5130b1531493bdb7e"
# Hash the generators' text after whitespace and header normalization, before annotation.
LOCK = {
    "kungfu.s": "674a70bdd91d8966988751729a102a4f5efcd33ed2a370cb067c46ce3f97911c",
    "kungfu.c": "d10d803353850732196508723bd334068f6152670ea34e01f828ba75c8c609ec",
    "layout.cfg": "d14bae6b7a32ad07fd2bfcf34909ad89e77415e77045b973ec1e0c03b0f89eb4",
}
FORMATS = {
    "kungfu.s": ("    ; ", re.compile(r"^    [A-Z]{3} .*; \$([0-9A-F]{4})$")),
    "kungfu.c": ("        // ", re.compile(r"^        fetch\(m, 0x([0-9A-F]{4}),")),
}
SECTIONS = {
    0x8258: "Start the machine and prepare the first floor",
    0x8723: "Run a floor, pause, lose a life or rescue Sylvia",
    0x8A03: "Climb the stairs and update the display",
    0xA482: "Read movement, jumps and attacks",
    0xA93E: "Schedule arrivals and update objects",
    0xB204: "Move and draw the fighters",
    0xBDC4: "Throw knives and check contact",
    0xC208: "Resolve hits and damage",
    0xCBA4: "Count points, lives and bonuses",
    0xCFA0: "Choose boss actions",
    0xD328: "Move Mr. X and the other bosses",
    0xD5A9: "Move projectiles and the Wizard’s double",
    0xDAEA: "Write screen updates",
    0xF831: "Update the sound hardware",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read_notes():
    result = {}
    for i, row in enumerate((SOURCE / "Notes.tsv").read_text().splitlines(), 1):
        key, sep, note = row.partition("\t")
        require(
            re.fullmatch("[0-9A-F]{4}", key) and sep,
            f"Notes.tsv:{i}: expected HEX, tab, note",
        )
        pc = int(key, 16)
        require(
            not result or pc > next(reversed(result)),
            f"Notes.tsv:{i}: duplicate or unordered ${key}",
        )
        require(
            note and note.isprintable() and note == note.strip() and note.endswith("."),
            f"Notes.tsv:{i}: expected a sentence on one line",
        )
        result[pc] = note
    return result


def canonical(name, raw):
    lines = [line.rstrip() for line in raw.splitlines()]
    if (
        name == "kungfu.s"
        and lines
        and lines[0] == "; Private US cartridge disassembly. Keep local."
    ):
        lines[0] = (
            "; Kung Fu (USA). Rebuild with the original cartridge data. See ../README.md."
        )
    if name in FORMATS:
        marker, _ = FORMATS[name]
        lines = [line for line in lines if not line.startswith(marker + "@")]
    base = "\n".join(lines) + "\n"
    require(
        digest(base.encode()) == LOCK[name],
        f"{name}: differs from the locked generator output",
    )
    return base


def annotate(name, text, notes):
    marker, address = FORMATS[name]
    output, starts = [], {}
    for line in text.splitlines():
        match = address.match(line)
        if match:
            pc = int(match[1], 16)
            require(pc not in starts, f"{name}: duplicate PC ${pc:04X}")
            starts[pc] = len(output) + 1
            if pc in notes:
                output.append(f"{marker}@{pc:04X} {notes[pc]}")
        output.append(line)
    require(
        len(starts) == 8355, f"{name}: expected 8355 instructions, got {len(starts)}"
    )
    missing = notes.keys() - starts.keys()
    if missing:
        raise ValueError(f"{name}: no instruction for note at ${min(missing):04X}")
    return "\n".join(output) + "\n", starts


def index(layout, visits, location, notes):
    asm, c = location["kungfu.s"], location["kungfu.c"]
    require(list(asm) == list(c), "C and assembly instruction addresses differ")
    labels = {r["address"]: r["name"] for r in layout["labels"] if r["address"] in asm}
    missing = labels.keys() - notes.keys()
    if missing:
        raise ValueError(f"no note for {labels[min(missing)]} at ${min(missing):04X}")
    require(
        set(labels) == set(map(int, visits)), "visit labels disagree with the code map"
    )
    lines = [
        "# Kung Fu · Find a routine in assembly and C",
        "",
        f"**TL;DR** Both source files carry the same {len(notes)} notes covering all {len(labels)} named instruction starts.",
        "",
        "Links open at the comment above the instruction. Visits count executions at that",
        "address in the [original ten cases](../Coverage.md). Zero means unobserved in those cases.",
        "A dash means the address has no separate count. An entry can be an internal branch target.",
        "The names are interpretations. See [working memory](Memory.md) for references by field.",
        "",
        "Edit [Notes.tsv](Notes.tsv) and run [the checker](../check_source.py) with `--write`",
        "to refresh these links. See [the map](../Map.md) for credits and limits.",
    ]
    for pc, note in notes.items():
        if pc in SECTIONS:
            lines += [
                "",
                "## " + SECTIONS[pc],
                "",
                "| CPU | Label and behavior | Visits | Source |",
                "| --- | --- | ---: | --- |",
            ]
        label = f"`{labels[pc]}`<br>" if pc in labels else ""
        count = f"{visits[str(pc)]:,}" if pc in labels else "—"
        text = html.escape(note, quote=False).replace("|", "&#124;")
        text = re.sub(r"\$[0-9A-F]{2,4}\b", r"`\g<0>`", text)
        lines.append(
            f"| `${pc:04X}` | {label}{text} | {count} | "
            f"[Assembly](kungfu.s#L{asm[pc]}) · [C](kungfu.c#L{c[pc]}) |"
        )
    require(set(SECTIONS) <= labels.keys(), "section must start on a named instruction")
    return "\n".join(lines) + "\n"


def memory(layout, locations, source):
    names = {r["address"]: r["name"] for r in layout["labels"] if r["address"] < 0x800}
    uses = defaultdict(lambda: defaultdict(list))
    count = 0
    for line in source.splitlines():
        ins = FORMATS["kungfu.s"][1].match(line)
        if not ins:
            continue
        op, *args = line.split(";", 1)[0].split()
        operand = "".join(args)
        ref = re.search(r"L([0-9A-F]{4})_", operand)
        if not ref or (addr := int(ref[1], 16)) not in names:
            continue
        pc = int(ins[1], 16)
        kind = "Read"
        if "(" in operand:
            kind = "Pointer"
        elif op in {"STA", "STX", "STY"}:
            kind = "Write"
        elif op in {"INC", "DEC", "ASL", "LSR", "ROL", "ROR"}:
            kind = "Read, modify and write"
        a = locations["kungfu.s"][pc]
        c = locations["kungfu.c"][pc]
        uses[addr][kind].append(f"[`${pc:04X}`](kungfu.s#L{a}) [C](kungfu.c#L{c})")
        count += 1
    require(set(uses) == names.keys(), "a named RAM field has no references")
    lines = [
        "# Kung Fu · Look up which instructions use each RAM field",
        "",
        f"**TL;DR** The US program names {len(names)} working-memory fields in {count:,} instruction operands.",
        "",
        "Each address links to assembly. The adjacent C link opens the same instruction.",
        "These are static references. Indexed operands name the base of an array, and",
        "a pointer can select another address. A reference does not establish execution.",
        "Return to the [routine index](Index.md) or [address map](../Map.md).",
    ]
    for addr, name in sorted(names.items()):
        lines += ["", f"## `${addr:04X}` · `{name}`", ""]
        for kind, pairs in sorted(uses[addr].items()):
            lines.append(f"- **{kind}** " + " · ".join(pairs))
    return "\n".join(lines) + "\n"


def render(build):
    raw = (HERE / "Map.json").read_bytes()
    layout = json.loads(raw)
    counts = json.loads((HERE / "Visits.json").read_bytes())
    require(counts["mapSha256"] == digest(raw), "refresh Visits.json for this map")
    notes = read_notes()
    output, locations = {}, {}
    for name in LOCK:
        folder = (
            SOURCE
            if build is None
            else build / ("lift" if name.endswith(".c") else "asm")
        )
        text = canonical(name, (folder / name).read_text())
        if name in FORMATS:
            text, locations[name] = annotate(name, text, notes)
        output[name] = text
    output["Index.md"] = index(layout, counts["visits"], locations, notes)
    output["Memory.md"] = memory(layout, locations, output["kungfu.s"])
    return output, len(notes)


def compile_sources(files, rom):
    image = rom.read_bytes() if rom else bytes(40976)
    require(not rom or digest(image) == IMAGE, "expected the pinned US cartridge")
    assets = bytearray(image[:16])
    for span in json.loads((HERE / "Map.json").read_bytes())["ranges"]:
        if span["kind"] in {"audio", "data"}:
            assets.extend(
                image[16 + span["start"] - 0x8000 : 16 + span["end"] - 0x8000]
            )
    assets.extend(image[-8192:])
    require(len(assets) == 22793, "wrong number of external bytes")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for name in LOCK:
            (root / name).write_text(files[name])
        (root / "assets.bin").write_bytes(assets)
        for cmd in (
            ["cc", "-std=c11", "-c", "kungfu.c", "-o", "translation.o"],
            ["ca65", "kungfu.s", "-o", "kungfu.o"],
            ["ld65", "-C", "layout.cfg", "kungfu.o", "-o", "rebuilt.bin"],
        ):
            subprocess.run(cmd, cwd=root, check=True)
        rebuilt = (root / "rebuilt.bin").read_bytes()
        require(len(rebuilt) == 40976, f"expected 40976 bytes, got {len(rebuilt)}")
        if rom and image != rebuilt:
            pos = next(i for i in range(len(image)) if image[i] != rebuilt[i])
            raise ValueError(f"first difference at file offset ${pos:04X}")
        require(
            rom or digest(rebuilt) == ZERO_ASSETS,
            "code or pointer mismatch with blank assets",
        )
        print(
            "C compiled. "
            + (
                "All 40,976 US image bytes matched."
                if rom
                else "Assembly matched the build with 22,793 blank bytes."
            )
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--from-build", type=Path, help="read freshly generated asm/ and lift/ output"
    )
    parser.add_argument(
        "--write", action="store_true", help="refresh the annotated files and index"
    )
    parser.add_argument(
        "--compile",
        action="store_true",
        help="compile C and assemble with blank assets",
    )
    parser.add_argument(
        "--rom", type=Path, help="compile and compare against the original US file"
    )
    args = parser.parse_args()
    try:
        files, count = render(args.from_build)
        if args.compile or args.rom:
            compile_sources(files, args.rom)
        for name, text in files.items():
            path = SOURCE / name
            require(not path.is_symlink(), f"unexpected symbolic link at {name}")
            if args.write:
                path.write_text(text)
            elif path.read_text() != text:
                raise ValueError(f"stale {name}, review Notes.tsv and run with --write")
        print(
            f"Checked 8,355 instructions and {count} annotations in both source files."
        )
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
