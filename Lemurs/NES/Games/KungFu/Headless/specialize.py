"""Optimize the pinned US translation for game state, without device callbacks."""

import hashlib
import re
import sys
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / "Decomp/Source/kungfu.c"
SHA256 = "3d9f938434f38b0b90a4617239fd7ea56e230f0867aca4100699bd6c741864e7"
# Always return to game.c for high-level replacements and startup boundaries.
OUTSIDE = {0x830D, 0x8EBD, 0x8F7F, 0x8F99, 0x8DB1, 0x8FAA, 0xDB16, 0x82D3}
TARGET = r"(?:0x[0-9A-F]{4}|kf_\w+_[0-9A-F]{4})"


def pc(name):
    return int(name[-4:], 16)


def translate(raw):
    if hashlib.sha256(raw).hexdigest() != SHA256:
        raise ValueError("unexpected US translation, review the specializations")
    source = raw.decode()
    pre, body = source.split("enum Exit kungfu_block(Cpu *m) {")
    # The compiler reads only checked-in C. The game uses the original
    # cartridge for data reads. A fetch or dummy cycle has no game effect.
    pre = (
        pre[: pre.index("static inline Byte read8")]
        + """
static Byte read_data(void *, Word);
static void write_data(void *, Word, Byte);
static inline Byte read8(Cpu *m, Word address) {
    return read_data(m->bus, address);
}
static inline void write8(Cpu *m, Word address, Byte value) {
    write_data(m->bus, address, value);
}
"""
        + pre[pre.index("static inline Word same_page") :]
    )
    pre = (
        pre[: pre.index("static inline enum Exit branch")]
        + pre[pre.index("enum { kf_") :]
    )
    pre = re.sub(
        r"    Word tentative = .*?\n    if .*?dummy_read.*?;\n",
        "    (void)m; (void)writes;\n",
        pre,
    )
    pre = pre.replace("    read8(m, base);", "    (void)m;")
    pre = pre.replace("    write8(m, address, old);", "")
    blocks = re.findall(
        r"^    case (" + TARGET + r"): \{\n(.*?)^    \}", body, re.MULTILINE | re.DOTALL
    )
    if len(blocks) != 2544 or body.count("fetch(m, ") != 8355:
        raise ValueError("unexpected source layout")
    # Group adjacent blocks to bound compiler memory. Local edges become
    # branches. Dynamic calls, redirected stack returns and cross-page
    # transfers retain the audited dispatcher's target check.
    pages = {}
    for label, text in blocks:
        addr = pc(label)
        if addr not in OUTSIDE:
            pages.setdefault(addr >> 8, []).append((label, text))
    output = [pre]
    for page, group in pages.items():
        local = {label for label, _ in group}
        used = set()

        def edge(match, local=local, used=used):
            target = match[1]
            if target in local:
                used.add(target)
                return f"goto L{pc(target):04X};"
            return match[0]

        lines = []
        for label, text in group:
            text = re.sub(r"fetch\(m, 0x[0-9A-F]{4}, [23]\);  ?", "", text)
            text = re.sub(r"fetch\(m, 0x[0-9A-F]{4}, [23]\);\n", "\n", text)
            text = text.replace("read8(m, m->pc++);", "++m->pc;")
            text = re.sub(r"read8\(m, 0x100 \+ m->sp\); ", "", text)
            text = re.sub(
                r"(push_pc\(m, 0x[0-9A-F]{4}\);) read8\(m, 0x[0-9A-F]{4}\);$",
                r"\1",
                text,
                flags=re.MULTILINE,
            )
            text = re.sub(
                r"return branch\(m, " + TARGET + r", (" + TARGET + r")\);",
                r"return leave(m, \1, Taken);",
                text,
            )
            text = re.sub(r"return leave\(m, (" + TARGET + r"), \w+\);", edge, text)
            # Status is consumed only in the two reset waits, the game-over
            # sprite clear, and two waits for the scanline split.
            status = {0x8262: 128, 0x8268: 128, 0x8988: 64, 0x8E22: 64}.get(
                pc(label), 0
            )
            text = text.replace("read8(m, 0x2002)", str(status))
            if "fetch(m," in text or "branch(m," in text:
                raise ValueError(f"unhandled control flow at {label}")
            lines.append((label, text))
        output.append(
            f"static enum Exit page_{page:02X}(Cpu *m) {{\n    unsigned fuel = 30000;\n    switch (m->pc) {{"
        )
        for label, text in lines:
            # Retain a finite bound even if a caller supplies a malformed fork.
            jump = f"L{pc(label):04X}: " if label in used else ""
            output.append(
                f"    case {label}: {jump}{{\n        if (!--fuel) return Unmapped;\n{text}    }}"
            )
        output.append("    default: return Unmapped;\n    }\n}")
    output.append("static enum Exit kungfu_block(Cpu *m) {\n    switch (m->pc >> 8) {")
    output.extend(
        f"    case 0x{page:02X}: return page_{page:02X}(m);" for page in pages
    )
    output.append("    default: return Unmapped;\n    }\n}\n")
    return "\n".join(output)


if __name__ == "__main__":
    sys.stdout.write(translate(SOURCE.read_bytes()))
