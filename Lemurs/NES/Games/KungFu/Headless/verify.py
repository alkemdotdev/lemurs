"""Compare a standalone Kung Fu run with a fresh NES reference after each input."""

import argparse
import io
import json
import mmap
import random
import subprocess
import sys
import tempfile
from contextlib import ExitStack
from hashlib import sha256
from pathlib import Path

GAME = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(GAME / "Decomp"))
import check_coverage as coverage

WIDTH = 2048
# Only this exact pair of hashes can differ on row 1 of a pinned QuickNES
# recording. The standalone game must still agree with the fresh NES run.
BOOT_PAIR = (
    "9230156049936eb09bc3bfde6c692ad0e16f0dac1c0d16435ff2a21d33687a39",
    "8d593545e2ec664c051170d60d6f8c5c34b4fe185b42b446136ef2be51312238",
)


def digest(data):
    return sha256(data).hexdigest()


def read_row(source, name, row):
    data = source.read(WIDTH)
    if len(data) != WIDTH:
        raise ValueError(f"{name} row {row}: expected {WIDTH} bytes, saw {len(data)}")
    return data


def require_equal(name, row, expected, actual):
    if expected != actual:
        i = next(i for i in range(WIDTH) if expected[i] != actual[i])
        raise ValueError(
            f"{name} row {row}, RAM ${i:04X}: expected ${expected[i]:02X}, saw ${actual[i]:02X}"
        )


def compare(rows, reference, candidate, quicknes=None):
    ref_hash, game_hash, quick_hash = sha256(), sha256(), sha256()
    boot_diff = False
    for row in range(1, rows + 1):
        expected = read_row(reference, "reference", row)
        actual = read_row(candidate, "headless", row)
        require_equal("headless", row, expected, actual)
        ref_hash.update(expected)
        game_hash.update(actual)
        if quicknes is not None:
            quick = read_row(quicknes, "QuickNES", row)
            quick_hash.update(quick)
            if row == 1 and (digest(expected), digest(quick)) == BOOT_PAIR:
                boot_diff = True
            else:
                require_equal("QuickNES", row, expected, quick)
    for name, source in (
        ("reference", reference),
        ("headless", candidate),
        ("QuickNES", quicknes),
    ):
        if source is not None and source.read(1):
            raise ValueError(f"{name}: extra output after row {rows}")
    report = {
        "rows": rows,
        "referenceSha256": ref_hash.hexdigest(),
        "headlessSha256": game_hash.hexdigest(),
    }
    if quicknes is not None:
        report["quicknesSha256"] = quick_hash.hexdigest()
        report["quicknesBootDifference"] = boot_diff
        report["quicknesEqualRows"] = rows - int(boot_diff)
    return report


def trace(command, name, output):
    result = subprocess.run(
        command,
        check=False,
        stdin=subprocess.DEVNULL,
        stdout=output,
        stderr=subprocess.DEVNULL,
        timeout=600,
    )
    if result.returncode:
        raise ValueError(f"{name}: exit status {result.returncode}")
    output.seek(0)


def check(args, pads, quick=None, control=None):
    data = pads.read_bytes()
    if not 1 <= len(data) <= 1_000_000:
        raise ValueError("expected 1 to 1,000,000 input rows")
    with ExitStack() as stack:
        # The game finishes before the reference process starts. Neither
        # receives the other one's output or a private comparison trace.
        candidate = stack.enter_context(tempfile.TemporaryFile())
        reference = stack.enter_context(tempfile.TemporaryFile())
        trace([args.program, args.image, pads, "--trace"], "headless", candidate)
        trace([args.reference, args.image, pads], "reference", reference)
        if pads.read_bytes() != data:
            raise ValueError("input changed while replaying")
        comparison = stack.enter_context(quick.open("rb")) if quick else None
        report = compare(len(data), reference, candidate, comparison)
        report["padsSha256"] = digest(data)
        if quick:
            splits = json.loads((GAME / "splits.json").read_bytes())
            if not any(
                s.get("padsSha256") == report["padsSha256"]
                and s.get("ramSha256") == report["quicknesSha256"]
                for s in splits.values()
            ):
                raise ValueError("unknown QuickNES input and RAM pair")
        if control:
            with mmap.mmap(candidate.fileno(), 0, access=mmap.ACCESS_READ) as ram:
                coverage.check_control(control, ram)
            report["control"] = control
        return report


def variants(source):
    """Exercise held buttons, a missed knockout and independent play inputs."""
    pinned = json.loads((GAME / "splits.json").read_bytes())["Skim"]
    data = source.read_bytes()
    if digest(data) != pinned["padsSha256"]:
        raise ValueError("expected the 3:30.287 two-frame turn as the stress seed")
    for frame in (12958, 12959):
        altered = bytearray(data)
        altered[frame - 1] &= ~2
        yield f"release-B-{frame}", altered
    for mask, label in ((1, "A"), (2, "B"), (3, "AB")):
        held = bytes([mask])
        yield f"ending-{label}", data[: pinned["finish"]] + held * 3000
        yield f"menu-{label}", held * 38 + bytes([mask | 8]) + held * 5961
    choices = [
        x | y | attack for x in (0, 64, 128) for y in (0, 16, 32) for attack in range(4)
    ]
    for seed in (23, 24):
        rng = random.Random(seed)
        draw = bytearray(seed)
        draw.append(8)
        while len(draw) < 12000:
            draw.extend(bytes([rng.choice(choices)]) * rng.randint(1, 16))
        yield f"random-{seed}", draw[:12000]


def self_test():
    records = bytes(3 * WIDTH)
    probes = []
    for address, msg in (
        (0, "headless row 1, RAM $0000"),
        (WIDTH + 0x51, "headless row 2, RAM $0051"),
        (2 * WIDTH + 0x4A6, "headless row 3, RAM $04A6"),
        (3 * WIDTH - 1, "headless row 3, RAM $07FF"),
    ):
        change = bytearray(records)
        change[address] = 1
        probes.append((records, change, records, msg))
    probes.extend(
        [
            (
                records,
                records[:-1],
                records,
                "headless row 3: expected 2048 bytes, saw 2047",
            ),
            (records, records + b"x", records, "headless: extra output after row 3"),
            (
                records[1:],
                records,
                records,
                "reference row 3: expected 2048 bytes, saw 2047",
            ),
            (records, records, b"x" + records[1:], "QuickNES row 1, RAM $0000"),
        ]
    )
    good = compare(3, io.BytesIO(records), io.BytesIO(records), io.BytesIO(records))
    if good["quicknesEqualRows"] != 3 or good["headlessSha256"] != digest(records):
        raise ValueError("unchanged trace failed")
    for a, b, c, error in probes:
        try:
            compare(3, io.BytesIO(a), io.BytesIO(b), io.BytesIO(c))
        except ValueError as e:
            if str(e).startswith(error):
                continue
            raise
        raise ValueError(f"expected rejection: {error}")
    print(f"Unchanged trace passed. Rejected {len(probes)} altered traces.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("program", type=Path, nargs="?")
    parser.add_argument("image", type=Path, nargs="?")
    parser.add_argument("pads", type=Path, nargs="*")
    parser.add_argument(
        "--reference", type=Path, help="independent NES reference binary"
    )
    parser.add_argument(
        "--quicknes", nargs="+", type=Path, help="one pinned RAM file per input"
    )
    parser.add_argument(
        "--stress", type=Path, help="add ten variants using the pinned two-frame turn"
    )
    parser.add_argument(
        "--controls", action="store_true", help="add demo, pause and loss cases"
    )
    parser.add_argument(
        "--self-test", action="store_true", help="run synthetic mutations alone"
    )
    args = parser.parse_args()
    if args.self_test:
        if any(
            (
                args.program,
                args.image,
                args.pads,
                args.reference,
                args.controls,
                args.stress,
                args.quicknes,
            )
        ):
            parser.error("--self-test takes no other arguments")
        return self_test()
    if not (
        args.program
        and args.image
        and args.reference
        and (args.pads or args.controls or args.stress)
    ):
        parser.error(
            "provide PROGRAM IMAGE PADS... --reference REF, or use --controls instead of PADS"
        )
    if args.quicknes and len(args.quicknes) != len(args.pads):
        parser.error("expected one QuickNES RAM file per input")
    args.program, args.reference = args.program.resolve(), args.reference.resolve()
    if args.program.samefile(args.reference):
        parser.error("the game and emulator must be separate binaries")
    cart = json.loads((GAME / "cartridge.json").read_bytes())
    if digest(args.image.read_bytes()) != cart["file_sha256"]:
        parser.error("expected the pinned US cartridge")
    print(
        json.dumps(
            {
                "imageSha256": cart["file_sha256"],
                "referenceBinarySha256": digest(args.reference.read_bytes()),
                "headlessBinarySha256": digest(args.program.read_bytes()),
                "startupPictures": 2,
            }
        ),
        flush=True,
    )
    for i, pads in enumerate(args.pads):
        quick = args.quicknes[i] if args.quicknes else None
        try:
            result = check(args, pads, quick)
        except ValueError as e:
            raise ValueError(f"input {i + 1}: {e}") from e
        print(json.dumps(result), flush=True)
    if args.controls or args.stress:
        checks = list(coverage.controls()) if args.controls else []
        if args.stress:
            checks.extend(variants(args.stress))
        with tempfile.TemporaryDirectory() as folder:
            pads = Path(folder) / "control.pads"
            for name, data in checks:
                pads.write_bytes(data)
                try:
                    result = check(args, pads, control=name)
                except ValueError as e:
                    raise ValueError(f"{name}: {e}") from e
                print(json.dumps(result), flush=True)


if __name__ == "__main__":
    try:
        main()
    except OSError as e:
        sys.exit(e.strerror)
    except subprocess.TimeoutExpired:
        sys.exit("replay exceeded 600 seconds")
    except ValueError as e:
        sys.exit(str(e))
