"""Find stores that could change a Kung Fu floor. Test the US routines in isolation."""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

GAME = Path(__file__).resolve().parent
sys.path.insert(0, str(GAME / "Decomp"))
from check_coverage import BASE, ENGINE, digest, mapped
from check_map import expect, opcode_widths

WATCH = {0x55, 0x58, 0x59, 0x5F}
PLAYERS = {0x8882, 0x8C44, 0x8C4E, 0x8C52, 0xCCFF}
ABS_Y = {0x84F4, 0xC12C, 0xC132, 0xC160, 0xC165, 0xC171, 0xC17A, 0xC1B0, 0xC1B5}
INDIRECT = {0x8277, 0x8287, 0x82AA, 0x8500}


def indices(pc, mode):
    # Sufficient bounds at a write, not conclusions about reachability.
    if mode == "ZpX":
        if pc in PLAYERS:
            return range(2)
        if pc == 0x8367:
            return range(0xF0, 256)
        return range(40 if pc == 0x8331 else 22)
    if mode == "AbsY" and pc in ABS_Y:
        return range(0x60, 256) if pc == 0x84F4 else range(82)
    return range(256)


def targets(mode, base, values):
    if mode in ("Zp", "Abs"):
        values = [0]
    elif mode in ("IndX", "IndY"):
        # An unchecked pointer can reach all four bytes. Test the page
        # clearing loops directly in FloorWrites.rs.
        return WATCH
    elif mode not in ("ZpX", "ZpY", "AbsX", "AbsY"):
        raise ValueError(f"unhandled store mode {mode}")
    mask = 0xFF if mode.startswith("Zp") else 0xFFFF
    addresses = ((base + i) & mask for i in values)
    return {a & 0x7FF for a in addresses if a < 0x2000} & WATCH


def controls():
    for alias in range(0x5F, 0x2000, 0x800):
        expect("RAM mirror", targets("Abs", alias, []), {0x5F})
    expect("PPU register", targets("Abs", 0x205F, []), set())
    expect("page wrap", targets("ZpX", 0xFF, [0x60]), {0x5F})
    expect("address wrap", targets("AbsX", 0xFFFF, [0x60]), {0x5F})
    expect("safe timer offset", targets("ZpX", 0x3F, range(22)), set())
    expect("first unsafe offset", targets("ZpX", 0x3F, [22]), {0x55})


def audit(prg, verbose):
    widths = opcode_widths()
    table = (GAME / "crates/search/src/bin/disassemble/opcode.rs").read_text()
    decode = {
        int(code, 16): (op, mode)
        for code, op, mode in re.findall(r'0x(\w\w) => \("([A-Z]+)", (\w+)\)', table)
    }
    expect("official opcodes", len(decode), 151)
    starts = mapped(prg, widths)
    expect("instruction starts", len(starts), 8355)
    stores = 0
    groups = Counter()
    retained = {}
    absolute_y = set()
    for pc in sorted(starts):
        i = pc - BASE
        op, mode = decode[prg[i]]
        if mode == "Acc" or op not in {
            "STA",
            "STX",
            "STY",
            "INC",
            "DEC",
            "ASL",
            "LSR",
            "ROL",
            "ROR",
        }:
            continue
        stores += 1
        operand = int.from_bytes(prg[i + 1 : i + widths[prg[i]]], "little")
        maybe = targets(mode, operand, range(256))
        if not maybe:
            continue
        groups[mode] += 1
        if mode == "AbsY":
            absolute_y.add(pc)
        allowed = indices(pc, mode)
        restricted = targets(mode, operand, allowed)
        if restricted:
            retained[pc] = restricted
        if verbose:
            print(f"${pc:04X} {op} {mode} ${operand:04X}", end=" ")
            if mode in ("AbsY", "ZpX"):
                print(f"{mode[-1]}={allowed[0]}..{allowed[-1]}", end=" ")
            print("=>", " ".join(f"${a:02X}" for a in sorted(restricted)) or "none")
    expect("absolute Y candidates", absolute_y, ABS_Y)
    expect("store and modify sites", stores, 1877)
    expect("candidate sites", dict(groups), {"Zp": 6, "ZpX": 217, "AbsY": 9, "IndY": 4})
    expected = {
        0x8436: {0x58},
        0x8438: {0x59},
        0x8440: {0x55},
        0x8532: {0x5F},
        0x88B5: {0x55},
        0x8949: {0x55},
        0x8C44: {0x58, 0x59},
        0x8C4E: {0x58, 0x59},
        **dict.fromkeys(INDIRECT, WATCH),
    }
    expect("retained PCs", set(retained), set(expected))
    for pc, addresses in expected.items():
        expect(f"targets at ${pc:04X}", retained[pc], addresses)
    print(
        f"{stores} store or modify sites, {sum(groups.values())} candidates, "
        f"{len(retained)} under index limits (including {len(INDIRECT)} pointers).",
        flush=True,
    )


def check(path, verbose):
    rom = path.read_bytes()
    expect(
        "US image",
        digest(rom),
        json.loads((GAME / "cartridge.json").read_text())["file_sha256"],
    )
    prg = rom[16 : 16 + BASE]
    controls()
    audit(prg, verbose)
    with tempfile.TemporaryDirectory() as tmp:
        probe = Path(tmp) / "floor"
        subprocess.run(
            ["rustc", "--edition=2024", "-O", "-o", probe, GAME / "FloorWrites.rs"],
            check=True,
            env=dict(os.environ, OUT_DIR=str(ENGINE / "wasm")),
        )
        subprocess.run([probe], input=prg, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rom", type=Path)
    parser.add_argument("--list", action="store_true", help="list every candidate PC")
    try:
        args = parser.parse_args()
        check(args.rom, args.list)
    except (OSError, ValueError, subprocess.CalledProcessError) as err:
        parser.error(str(err))
