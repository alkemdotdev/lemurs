"""Check the US map against cartridge control flow and an optional check_coverage.py graph."""

import argparse
import json
import re
from collections import Counter
from pathlib import Path

from check_coverage import BASE, GAME, HERE, digest, mapped, measure

# Each indirect JMP selects one of these tables. ModeScripts contains
# pointers to the four scripts, not additional handler addresses.
TABLES = {
    0x83D6: [("GameModeHandlers", 7), ("TitleScript", 29)],
    0x8AE5: [("FloorClearSteps", 10)],
    0xA844: [("PlayerActionHandlers", 5)],
    0xA93B: [("FloorEventHandlers", 5)],
    0xADE7: [("ObjectHandlers", 18)],
    0xAE9E: [("FlyerStateHandlers", 7)],
    0xD325: [("Boss5Phases", 8)],
}


def expect(subject, actual, expected):
    if actual != expected:
        if isinstance(actual, set) and isinstance(expected, set):
            first = min(actual ^ expected)
            state = "unexpected" if first in actual else "missing"
            raise ValueError(f"{subject}: {state} ${first:04X}")
        raise ValueError(f"{subject}: expected {expected}, saw {actual}")


def opcode_widths():
    # Reuse the disassembler's official encodings without a second opcode table.
    source = (GAME / "crates/search/src/bin/disassemble/opcode.rs").read_text()
    widths = {}
    for modes, size in re.findall(r"^ +([\w |]+) => ([123]),", source, re.MULTILINE):
        widths.update(dict.fromkeys(modes.split(" | "), int(size)))
    result = [0] * 256
    for code, mode in re.findall(r'0x(\w\w) => \("[A-Z]+", (\w+)\)', source):
        result[int(code, 16)] = widths[mode]
    expect("official opcode count", sum(bool(w) for w in result), 151)
    return result


def word(cpu, address):
    return int.from_bytes(cpu[address : address + 2], "little")


def dispatch(cpu, labels, kinds):
    def table(name, count):
        start = labels[name]
        for address in range(start, start + 2 * count, 2):
            if kinds[address : address + 2] != ["pointers", "pointers"]:
                raise ValueError(f"{name} word at ${address:04X} outside pointer map")
            yield word(cpu, address)

    scripts = {"TitleScript", "FloorStartScript", "SylviaScript", "EndingScript"}
    expect("script bases", set(table("ModeScripts", 7)), {labels[s] for s in scripts})
    return {
        pc: {target for block in blocks for target in table(*block)}
        for pc, blocks in TABLES.items()
    }


def successors(cpu, starts, widths, jumps):
    paths = {}
    direct = 0
    sites = {p for p in starts if cpu[p] == 0x6C}
    expect("indirect jump sites", sites, set(jumps))
    for pc in sorted(starts):
        op = cpu[pc]
        end = pc + widths[op]
        targets = paths[pc] = set()
        if op in (0x20, 0x4C):  # JSR or absolute JMP
            targets.add(word(cpu, pc + 1))
            direct += 1
        elif op & 0x1F == 0x10:  # Relative branch
            targets.add(end + int.from_bytes(cpu[pc + 1 : end], "little", signed=True))
            direct += 1
        elif pc in jumps:
            targets.update(jumps[pc])
        if op not in (0x40, 0x60, 0x4C, 0x6C) and pc != 0xF87F:
            targets.add(end)  # Include the return site of each JSR.
        if bad := targets - starts:
            raise ValueError(f"${pc:04X} targets non-instruction ${min(bad):04X}")

    # Only LDX #8 enters this BNE. The zero flag is clear, so the
    # apparent fallthrough into a data table is excluded on this path.
    expect("LDX before branch", cpu[0xF87D], 0xA2)
    expect("nonzero load", cpu[0xF87E], 8)
    expect("branch at $F87F", cpu[0xF87F], 0xD0)
    expect("entries to $F87F", {p for p in paths if 0xF87F in paths[p]}, {0xF87D})
    expect("direct transfers", direct, 1752)
    return paths, direct


def traverse(paths, roots):
    pending = list(roots)
    visited = set()
    while pending:
        pc = pending.pop()
        if pc not in visited:
            visited.add(pc)
            pending.extend(paths[pc] - visited)
    return visited


def ppu_jobs(cpu, labels, kinds):
    # WritePpuRecord consumes an address, control byte, then one repeated
    # byte or a literal sequence. Several jobs share a suffix.
    lo, hi = labels["PpuJobLo"], labels["PpuJobHi"]
    expect("PPU job slots", hi - lo, 79)
    if set(kinds[lo : hi + 79]) != {"split"}:
        raise ValueError("expected split PPU job pointers")
    jobs = {cpu[lo + i] + 256 * cpu[hi + i] for i in range(79)}
    expect("RAM job", {p for p in jobs if p < BASE}, {labels["ppuBuffer"]})
    jobs.discard(labels["ppuBuffer"])
    expect("ROM jobs", len(jobs), 70)
    covered = set()
    for start in sorted(jobs):
        p = start
        while p < len(cpu) and cpu[p]:
            if p + 2 >= len(cpu) or not 0x20 <= cpu[p] < 0x40:
                raise ValueError(f"PPU job ${start:04X} has invalid record at ${p:04X}")
            control = cpu[p + 2]
            p += 3 + (1 if control & 0x40 else (control & 63) or 256)
        if p >= len(cpu) or set(kinds[start : p + 1]) != {"data"}:
            raise ValueError(f"PPU job ${start:04X} leaves data before its terminator")
        covered.update(range(start, p + 1))
    text = set(range(labels["PpuStrings"], labels["PlayerFrameSets"]))
    # Four probable fill bytes stay classified as data.
    fill = text - covered
    expect("bytes outside PPU jobs", fill, set(range(0x9B05, 0x9B09)))
    for p in fill:
        expect(f"probable fill at ${p:04X}", cpu[p], 255)
        expect(f"class at ${p:04X}", kinds[p], "data")
    return len(jobs)


def check_edge(pc, target, allowed):
    if target not in allowed:
        raise ValueError(f"unexpected edge ${pc:04X} -> ${target:04X}")


def wrong_targets(paths):
    # Each target starts real code, but belongs to a different dispatch site.
    for pc, other in [(0xADE7, 0xA844), (0xD325, 0x8AE5)]:
        target = min(paths[other])
        try:
            check_edge(pc, target, paths[pc])
        except ValueError:
            continue
        raise ValueError(f"accepted wrong table target ${pc:04X} -> ${target:04X}")


def check_graph(graph, cpu, widths, paths, reached, pairs):
    report = graph["report"]
    reads = set(graph["reads"])
    code = {i for p in paths for i in range(p, p + widths[cpu[p]])}
    if overlap := code & reads:
        raise ValueError(f"read mapped instruction byte ${min(overlap):04X} as data")
    edges, entries = Counter(), Counter()
    for source, target, count in graph["interrupts"]:
        if source not in reached or count <= 0:
            raise ValueError(f"invalid interrupt at ${source:04X}")
        check_edge(source, target, {word(cpu, 0xFFFA)})
        entries[source, target] += count
    returns = {p + 3 for p in reached if cpu[p] == 0x20}
    resumes = {p for p, _ in entries}
    for pc, target, count in graph["edges"]:
        if pc not in reached or target not in reached or count <= 0:
            raise ValueError(f"invalid observed edge ${pc:04X} -> ${target:04X}")
        # Check possible continuations, without claiming a matched stack.
        allowed = {0x60: returns, 0x40: resumes}.get(cpu[pc], paths[pc])
        if cpu[pc] == 0x20:
            allowed = {word(cpu, pc + 1)}  # JSR enters the callee first.
        check_edge(pc, target, allowed)
        edges[pc, target] += count
    expect("graph PCs", {p for p, _ in edges}, set(graph["pcs"]))
    total = measure(cpu[BASE:], set(paths), widths, edges, entries, reads)
    expect("graph totals", total, report["total"])
    missing = pairs - edges.keys()
    return {
        "observedEdges": len(edges),
        "observedPairs": len(pairs) - len(missing),
        "unobservedPairs": [f"${p:04X} -> ${t:04X}" for p, t in sorted(missing)],
    }


def audit(args):
    rom = args.rom.read_bytes()
    image = digest(rom)
    expect(
        "US image",
        image,
        json.loads((GAME / "cartridge.json").read_text())["file_sha256"],
    )
    cpu = bytes(BASE) + rom[16 : 16 + BASE]
    layout = json.loads((HERE / "Map.json").read_text())
    labels = {row["name"]: row["address"] for row in layout["labels"]}
    kinds = [None] * BASE
    for row in layout["ranges"]:
        expect("range start", row["start"], len(kinds))
        kinds.extend([row["kind"]] * (row["end"] - row["start"]))
    expect("map end", len(kinds), len(cpu))
    widths = opcode_widths()
    starts = mapped(cpu[BASE:], widths)
    for name, address in labels.items():
        if kinds[address] == "code" and address not in starts:
            raise ValueError(f"{name} labels an operand at ${address:04X}")
    jumps = dispatch(cpu, labels, kinds)
    paths, direct = successors(cpu, starts, widths, jumps)
    wrong_targets(paths)
    pairs = {(p, t) for p in jumps for t in jumps[p]}
    roots = {word(cpu, 0xFFFA), word(cpu, 0xFFFC)} | {t for _, t in pairs}
    expect("site and target pairs", len(pairs), 66)
    expect("NMI, RESET and dispatch roots", len(roots), 68)
    reached = traverse(paths, roots)
    expect("static starts", len(reached), 8348)
    outside = starts - reached
    expect(
        "outside traversal",
        outside,
        {0xBA34, 0xBA35, 0xD59F, 0xD5A1, 0xD5A3, 0xD5A4, 0xD5A7},
    )
    result = {
        "roots": len(roots),
        "staticStarts": len(reached),
        "outsideTraversal": [f"${p:04X}" for p in sorted(outside)],
        "directTransfers": direct,
        "indirectSites": len(jumps),
        "dispatchPairs": len(pairs),
        "romPpuJobs": ppu_jobs(cpu, labels, kinds),
    }
    if args.graph:
        graph = json.loads(args.graph.read_text())
        expect("graph cartridge", graph["report"]["romSha256"], image)
        result.update(check_graph(graph, cpu, widths, paths, reached, pairs))
        if args.index:
            # A public summary may count visits to named code locations. Do
            # not include the trace, instruction bytes, or any movie inputs.
            visits = Counter()
            for pc, _, count in graph["edges"]:
                visits[pc] += count
            return {
                "mapSha256": digest((HERE / "Map.json").read_bytes()),
                "cases": len(graph["report"]["cases"]),
                "totals": graph["report"]["total"],
                "visits": {p: visits[p] for p in sorted(set(labels.values()) & starts)},
            }
    elif args.index:
        raise ValueError("--index requires --graph")
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rom", type=Path)
    parser.add_argument(
        "--graph", type=Path, help="private graph saved by check_coverage.py"
    )
    parser.add_argument(
        "--index", action="store_true", help="report aggregate counts for the symbol index"
    )
    try:
        print(json.dumps(audit(parser.parse_args()), indent=2))
    except (OSError, KeyError, ValueError) as exc:
        parser.error(str(exc))
