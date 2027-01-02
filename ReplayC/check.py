"""Stream the local scalar NES bus to an unmodified, privately generated C lift."""

import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE.parent))
import check_coverage as coverage


def build(work, source):
    # Keep read_held_cycle private. Compile a probe inside the original bus
    # module, where it can observe the value of a stalled provisional read.
    src = coverage.ENGINE / "src"
    library = (src / "lib.rs").read_bytes()
    if library.count(b"mod bus;") != 1:
        raise ValueError("could not locate the scalar bus module")
    bus = b"mod bus {\n" + (src / "bus.rs").read_bytes()
    bus += b'\npub(crate) mod probe {include!(env!("TRACE"));}\n}\n'
    library = library.replace(b"mod bus;", bus)
    library += (
        b"fn main() -> Result<(),Box<dyn std::error::Error>> {bus::probe::run()}\n"
    )
    subprocess.run(
        ["rustc", "--edition=2024", "-O", "-o", work / "trace", "-"],
        cwd=src,
        input=library,
        check=True,
        env=dict(
            os.environ,
            OUT_DIR=str(coverage.ENGINE / "wasm"),
            TRACE=str(HERE / "Trace.rs"),
        ),
    )
    (work / "kungfu.c").write_bytes(source)
    subprocess.run(
        [
            "cc",
            "-std=c11",
            "-O1",
            "-Wall",
            "-Wextra",
            "-Werror",
            "-I",
            work,
            HERE / "replay.c",
            "-o",
            work / "replay",
        ],
        check=True,
    )


def replay(work, rom, pads):
    with (
        subprocess.Popen(
            [work / "trace"], stdin=subprocess.PIPE, stdout=subprocess.PIPE
        ) as tracer,
        subprocess.Popen(
            [work / "replay"], stdin=tracer.stdout, stdout=subprocess.PIPE
        ) as lifted,
    ):
        tracer.stdout.close()
        tracer.stdin.write(rom + pads)
        tracer.stdin.close()
        ram = lifted.communicate()[0]
    if lifted.returncode or tracer.returncode:
        raise ValueError(
            f"replay failed (C {lifted.returncode}, tracer {tracer.returncode})"
        )
    if len(ram) != len(pads) * 2048:
        raise ValueError(f"expected {len(pads)} RAM rows, got {len(ram)} bytes")
    return ram


def challenge(work, rom):
    # Ten neutral rows reach the first NMI. Keep this short trace in memory.
    trace = subprocess.run(
        [work / "trace"], input=rom + bytes(10), check=True, capture_output=True
    ).stdout
    subprocess.run(
        [work / "replay"],
        input=trace,
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
    )
    bad = bytearray(trace)

    def reject(at, expected):
        bad[at] ^= 1
        result = subprocess.run(
            [work / "replay"],
            input=bad,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            check=False,
        )
        bad[at] ^= 1
        if result.returncode != 1 or expected not in result.stderr:
            raise ValueError(f"missed deliberate {expected.decode()} at byte {at}")

    # Walk the exact record layout in Trace.rs. A write, provisional read
    # and interrupt are all required so this check cannot quietly skip one.
    at = 32768 + 2048
    reject(at + 9, b"bus mismatch")  # first fetch
    after = at + 9 + (trace[at] & 15) * 3
    reject(after + 8, b"CPU mismatch")  # status after one instruction
    write = held = nmi = False
    while trace[at]:
        tag, mask = trace[at : at + 2]
        end = at + 9 + (tag & 15) * 3
        if mask and not write:
            reject(at + 9 + 3 * (mask.bit_length() - 1) + 2, b"bus mismatch")
            write = True
        if tag & 16 and not held:
            reject(end + 2, b"resume address mismatch")
            held = True
        if tag & 128:
            reject(end - 3, b"bus mismatch")  # interrupt vector
            nmi = True
            break
        at = end + (3 if tag & 16 else 0) + (2048 if tag == 64 else 0)
    if not (write and held and nmi):
        raise ValueError("startup did not exercise all expected checks")
    print(
        "Rejected changed fetch, status, write, resume address and NMI vector",
        flush=True,
    )


def check(args, work):
    rom = args.rom.read_bytes()
    expected = json.loads((coverage.GAME / "cartridge.json").read_bytes())
    if coverage.digest(rom) != expected["file_sha256"]:
        raise ValueError("expected the pinned US image")
    if args.self_test and not (
        args.pads or args.controls or args.reference or args.variations
    ):
        cases, references = {}, {}
    else:
        cases, references = coverage.inputs(args)
    source = args.source.read_bytes()
    print(f"C SHA-256 {coverage.digest(source)}", flush=True)
    build(work, source)
    if args.self_test:
        challenge(work, rom)
    for name, pads in cases.items():
        print(f"{name} · {len(pads)} input rows · {coverage.digest(pads)}", flush=True)
        ram = replay(work, rom, pads)
        coverage.check_control(name, ram)
        print(f"RAM SHA-256 {coverage.digest(ram)}", flush=True)
        if name in references:
            ref = references[name]
            if ref[2048:] != ram[2048:]:
                i = next(i for i in range(2048, len(ram)) if ref[i] != ram[i])
                raise ValueError(
                    f"{name} row {i // 2048 + 1}, RAM ${i % 2048:04X}: expected {ref[i]}, saw {ram[i]}"
                )
            first = "matched" if ref[:2048] == ram[:2048] else "differed"
            print(
                f"QuickNES row 1 {first}, rows 2 through {len(pads)} matched",
                flush=True,
            )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rom", type=Path)
    parser.add_argument("source", type=Path, help="trusted kungfu.c produced by lift")
    parser.add_argument("pads", type=Path, nargs="*")
    parser.add_argument("--reference", action="append", type=Path, default=[])
    parser.add_argument("--controls", action="store_true")
    parser.add_argument("--variations", action="store_true")
    parser.add_argument(
        "--self-test", action="store_true", help="reject five changed startup records"
    )
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory() as work:
            check(args, Path(work))
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
