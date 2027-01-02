#!/usr/bin/env python3
"""Build one group of pinned NES diagnostics and run its cases in fresh processes."""

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from http.client import HTTPException
from itertools import chain, groupby
from pathlib import Path
from urllib.request import urlopen

if __package__:
    from . import nes_boards as boards
else:
    import nes_boards as boards

ROOT = Path(__file__).resolve().parents[1]
REVISION = "95d8f621ae55cee0d09b91519a8989ae0e64753b"
NATIVE = ("native", "event-driven")
BLOODNES = "BloodNES 1fb0938"
LIBRETRO = ("quicknes", "mesen", "nestopia", "fceumm")
WORKERS = {
    "nes-sim": "nes-sim 0.4.0",
    "x-nes": "x-nes 0.1.2",
    "monsoon": "Monsoon 0.2.5",
    "yane": "YANE 1.1.11",
}
PROFILES = {
    "native": "Lemurs native, NTSC, FCEUX boot, put-first DMA, neutral pads",
    "event-driven": "Lemurs event-driven, NTSC, FCEUX boot, put-first DMA, neutral pads",
    **{
        name: f"{name}, libretro v1, NTSC, cold start, neutral pads"
        for name in LIBRETRO
    },
    **{
        name: f"{identity}, NTSC, cold start, neutral pads"
        for name, identity in WORKERS.items()
    },
    "bloodnes": f"{BLOODNES}, NTSC, cold start, neutral pads, audio mixing off",
    "lean": "NTSC, LXA $FF, ANE $EE, iNES compatibility RAM, cold start, neutral pads",
    "tetanes": "TetaNES 1.0.0, NTSC, zero RAM, cartridge-specific WRAM, cold start, neutral pads",
}
GROUPS = {
    "suite": (
        "nes-test",
        "suites.sha256",
        "983583adb73b172292dd002541580e48868c5e5abfed81b6d0d4ff8bc5cd2b66",
    ),
    "sprites": (
        "nes-sprites",
        "sprites.sha256",
        "4ee1dc3b381d575068b8d58421c9e1895a91d41a8262e7624afaee7d0c6ce207",
    ),
}


def cases(group="suite"):
    _, manifest, pin = GROUPS[group]
    data = (ROOT / "Lemurs/NES/Tests" / manifest).read_bytes()
    if hashlib.sha256(data).hexdigest() != pin:
        raise ValueError("unexpected manifest")
    return [line.split("  ") for line in data.decode("ascii").splitlines()]


def download(root, entry):
    """Fetch a single, pinned public test into a new temporary tree."""
    sha, name = entry
    if not re.fullmatch(r"[a-zA-Z0-9_.-]+(/[a-zA-Z0-9_.-]+)*\.nes", name) or any(
        part in {".", ".."} for part in name.split("/")
    ):
        raise ValueError("invalid test path")
    url = f"https://raw.githubusercontent.com/christopherpow/nes-test-roms/{REVISION}/{name}"
    for attempt in range(3):
        try:
            with urlopen(url, timeout=30) as response:
                image = response.read(49169)
            break
        except (OSError, HTTPException):
            if attempt == 2:
                raise OSError(f"could not retrieve {name}") from None
            time.sleep(2**attempt)
    if len(image) > 49168 or hashlib.sha256(image).hexdigest() != sha:
        raise ValueError(f"invalid public test {name}")
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as file:
        file.write(image)


def classify(name, limit, result, group="suite"):
    """Accept only an exact, complete verdict for this invocation."""
    if result.returncode not in (0, 1):
        return {"status": "command-failed"}
    label = "FAIL" if result.returncode else "PASS"
    prefix = f"{label} {name} ".encode()
    line = result.stdout
    if (
        result.stderr
        or not line.startswith(prefix)
        or not line.endswith(b"\n")
        or line.count(b"\n") != 1
        or b"\r" in line
    ):
        return {"status": "invalid-result"}
    text = line[len(prefix) : -1]
    if result.returncode:
        if text == f"timeout {limit}f".encode() or text.startswith(
            f"timeout {limit}f ".encode()
        ):
            return {"status": "frame-timeout", "frames": limit}
        if text.startswith(b"diagnostic SHA-256 mismatch"):
            return {"status": "hash-mismatch"}
        if text.startswith(b"failed to read or hash"):
            return {"status": "input-error"}
    if group == "sprites":
        sprite = re.fullmatch(
            rb"([1-9][0-9]{0,9})f code=\$01 PASSED 384 pixels checked", text
        )
        if result.returncode:
            failure = re.fullmatch(rb"([1-9][0-9]{0,9})f code=([0-9]{1,3}) .+", text)
            if failure:
                return {
                    "status": "diagnostic-failed",
                    "frames": int(failure[1]),
                    "code": int(failure[2]),
                }
            return {"status": "run-error"}
        if not sprite or not 2 <= int(sprite[1]) <= limit:
            return {"status": "invalid-result"}
        return {"status": "pass", "frames": int(sprite[1]), "code": 1, "pixels": 384}
    terminal = re.fullmatch(
        rb"([1-9][0-9]{0,9})f resets=([0-9]) code=\$([0-7][0-9A-F])( .+)?", text
    )
    if not terminal:
        return {"status": "run-error" if result.returncode else "invalid-result"}
    frames, resets, code, note = terminal.groups()
    counts = {"frames": int(frames), "resets": int(resets), "code": int(code, 16)}
    if result.returncode:
        return {"status": "diagnostic-failed", **counts}
    if note:
        return {"status": "invalid-result"}
    return validate_pass(name, limit, **counts)


def validate_pass(name, limit, frames, resets, code):
    expected = 1 if name.startswith(("cpu_reset/", "apu_reset/")) else 0
    if name == "apu_reset/4017_written.nes":
        expected = 2
    # Start and finish need distinct samples. A reset adds a request, 7 frames and a restart.
    if not 2 + 9 * expected <= frames <= limit or resets != expected or code != 0:
        return {"status": "invalid-result"}
    return {"status": "pass", "frames": frames, "resets": resets, "code": code}


def worker_result(name, limit, result):
    if result.returncode != 0:
        return {"status": "run-error"}
    if result.stderr:
        return {"status": "invalid-result"}
    for marker in ("no-ram", "no-reset", "unsupported-mapper"):
        if result.stdout == f"{marker}\n".encode():
            return {"status": marker}
    if result.stdout == b"timeout\n":
        return {"status": "frame-timeout", "frames": limit}
    line, sep, message = result.stdout.partition(b"\n")
    match = re.fullmatch(rb"([1-9][0-9]{0,9}) ([0-9]) ([0-9]{1,3})", line)
    if not sep or not match or len(message) > 8187 or b"\x00" in message:
        return {"status": "invalid-result"}
    frames, resets, code = map(int, match.groups())
    if not 2 <= frames <= limit or code > 127:
        return {"status": "invalid-result"}
    if code:
        return {
            "status": "diagnostic-failed",
            "frames": frames,
            "resets": resets,
            "code": code,
        }
    try:
        message.decode("utf-8")
    except UnicodeDecodeError:
        return {"status": "invalid-result"}
    if message.strip().rsplit(b"\n", 1)[-1] != b"Passed":
        return {"status": "invalid-result"}
    return validate_pass(name, limit, frames, resets, code)


def invoke(command, timeout, output=None):
    """Keep the verdict independent of any text a loaded core may print."""
    result = subprocess.run(command, check=False, capture_output=True, timeout=timeout)
    if output is not None:
        result.stdout = b""
        if output.is_file():
            with output.open("rb") as stream:
                data = stream.read(8192 + 64)
            if len(data) < 8192 + 64:
                result.stdout = data
        result.stderr = b""
    return result


def run_worker(exe, args, name, sha):
    # Run only a private copy of the exact bytes just checked against the manifest.
    source = args.root / name
    if not source.is_file():
        return {"status": "input-error"}
    try:
        with source.open("rb") as stream:
            data = stream.read(49169)
    except OSError:
        return {"status": "input-error"}
    if len(data) > 49168 or hashlib.sha256(data).hexdigest() != sha:
        return {"status": "hash-mismatch"}
    with tempfile.TemporaryDirectory() as folder:
        image = Path(folder) / "diagnostic.nes"
        image.write_bytes(data)
        output = None
        command = [exe, image, str(args.max_frames)]
        if args.engine in WORKERS:
            command.append("--diagnostic")
        if args.engine in LIBRETRO + NATIVE:
            # Some libretro cores log to stdout. Use a private result file.
            output = Path(folder) / "result"
            command = [exe, "--engine", args.engine]
            if args.core:
                command.extend(["--core", args.core])
            command.extend([image, str(args.max_frames), output])
        result = invoke(command, args.timeout, output)
    return {
        "exit_code": result.returncode,
        "stdout_sha256": hashlib.sha256(result.stdout).hexdigest(),
        **worker_result(name, args.max_frames, result),
    }


def run_sprites(exe, args, name):
    with tempfile.TemporaryDirectory() as folder:
        output = Path(folder) / "result"
        cmd = [exe, "--engine", args.engine]
        if args.core:
            cmd.extend(["--core", args.core])
        if args.worker:
            cmd.extend(["--worker", args.worker])
        cmd.extend(["--out", output, args.root, name, str(args.max_frames)])
        return invoke(cmd, args.timeout, output)


def run_one(exe, args, case):
    sha, name = case
    row = {"rom": name, "rom_sha256": sha}
    try:
        engine = getattr(args, "engine", "lean")
        if engine != "lean" and args.group == "sprites":
            result = run_sprites(exe, args, name)
        elif engine not in ("lean", "tetanes"):
            return {**row, **run_worker(exe, args, name, sha)}
        else:
            result = subprocess.run(
                [exe, args.root, name, str(args.max_frames)],
                check=False,
                capture_output=True,
                timeout=args.timeout,
            )
        row.update(
            exit_code=result.returncode,
            **classify(name, args.max_frames, result, args.group),
        )
        # Only exact pass lines contain exclusively validated fields. Omit free-form errors.
        if row["status"] == "pass":
            row["stdout"] = result.stdout.decode("ascii")
        else:
            row["stdout_sha256"] = hashlib.sha256(result.stdout).hexdigest()
    except subprocess.TimeoutExpired:
        row["status"] = "process-timeout"
    except OSError:
        row["status"] = "command-failed"
    return row


def series(entries, group):
    # The pinned sprite manifests list prerequisites in numeric order within each directory.
    if group == "sprites":
        return [
            list(items)
            for _, items in groupby(entries, lambda item: item[1].split("/")[0])
        ]
    return [[entry] for entry in entries]


def run_series(exe, args, entries):
    rows = []
    for sha, name in entries:
        if rows and rows[-1]["status"] != "pass":
            rows.append({"rom": name, "rom_sha256": sha, "status": "blocked"})
        else:
            rows.append(run_one(exe, args, (sha, name)))
    return rows


def build(group, engine):
    if engine == "lean":
        target = "nes-playback" if group in boards.GROUPS else GROUPS[group][0]
        subprocess.run(["lake", "build", target], cwd=ROOT, check=True)
        return ROOT / ".lake/build/bin" / target

    if group in boards.GROUPS:
        package, kind, target = "bench-nesemu", "bin", "nes-observe"
    elif group == "sprites":
        package, kind, target = "bench-nesemu", "bin", "nes-sprites"
    elif engine in LIBRETRO + NATIVE:
        package, kind, target = "bench-nesemu", "bin", "nes-ram"
    else:
        package, kind, target = "lemurs-nes-tetanes", "example", "nes-suites"
    # Use the selected executable, including when Cargo has a custom target directory.
    artifacts = subprocess.check_output(
        [
            "cargo",
            "build",
            "--locked",
            "--release",
            "-p",
            package,
            f"--{kind}",
            target,
            "--message-format=json-render-diagnostics",
        ],
        cwd=ROOT,
    )
    (binary,) = (
        Path(record["executable"])
        for record in map(json.loads, artifacts.splitlines())
        if record.get("reason") == "compiler-artifact"
        and record["target"]["name"] == target
        and kind in record["target"]["kind"]
        and record.get("executable")
    )
    return binary


def identify(report):
    report["revision"] = (
        subprocess.check_output(["git", "rev-parse", "--verify", "HEAD"], cwd=ROOT)
        .decode("ascii")
        .strip()
    )
    report["dirty"] = bool(
        subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT)
    )


def run_boards(args, report):
    """Play one of the groups in nes_boards.py. Its rules give every verdict."""
    entries = boards.select(boards.cases(args.group), args.only)
    identify(report)
    binary = build(args.group, args.engine)
    with tempfile.TemporaryDirectory(dir=binary.parent) as folder:
        exe = Path(folder) / binary.name
        shutil.copyfile(binary, exe)
        exe.chmod(0o700)
        report["executable_sha256"] = hashlib.sha256(exe.read_bytes()).hexdigest()
        if args.core:
            core = Path(folder) / args.core.name
            shutil.copyfile(args.core, core)
            args.core = core
            report["core_sha256"] = hashlib.sha256(core.read_bytes()).hexdigest()
        if args.fetch:
            args.root = args.cache or Path(folder) / "inputs"
            boards.fetch(args.root, entries, args.jobs)
        report["cases"] = boards.run(exe, args, entries)
    if args.portable:
        # An engine's own error text can name a local path.
        for row in report["cases"]:
            if row["status"] == "run-error":
                row.pop("reason", None)
    report.update(boards.summarize(report["cases"]))
    counts = ", ".join(f"{n} {name}" for name, n in report["status_counts"].items())
    print(f"{report['status']}: {counts}, {report['total']} total")


def run(args, report):
    entries = cases(args.group)
    identify(report)
    external = bool(args.worker) and args.group == "suite"
    binary = args.worker if external else build(args.group, args.engine)
    # Keep a private stable copy of every binary across separate boots.
    with tempfile.TemporaryDirectory(dir=None if external else binary.parent) as folder:

        def snapshot(source, key):
            path = Path(folder) / key / source.name
            path.parent.mkdir()
            shutil.copyfile(source, path)
            path.chmod(0o700)
            report[key + "_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
            return path

        exe = snapshot(binary, "executable")
        if args.core:
            args.core = snapshot(args.core, "core")
        if args.worker:
            args.worker = exe if external else snapshot(args.worker, "worker")
            info = json.loads(
                subprocess.check_output(
                    [args.worker, "--describe"], timeout=args.timeout
                )
            )
            expected = WORKERS.get(args.engine, BLOODNES)
            if not isinstance(info, dict) or info.get("name") != expected:
                raise ValueError("incorrect worker identity")
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            if args.fetch:
                args.root = Path(folder) / "inputs"
                list(pool.map(lambda item: download(args.root, item), entries))
            batches = pool.map(
                lambda items: run_series(exe, args, items), series(entries, args.group)
            )
            for row in chain.from_iterable(batches):
                if args.portable:
                    for field in ("stdout", "stdout_sha256", "exit_code"):
                        row.pop(field, None)
                report["cases"].append(row)
                counts = " ".join(
                    f"{k}={row[k]}"
                    for k in ("frames", "resets", "code", "pixels")
                    if k in row
                )
                print(f"{row['status']} {row['rom']} {counts}".rstrip(), flush=True)
    passed = sum(row["status"] == "pass" for row in report["cases"])
    blocked = sum(row["status"] == "blocked" for row in report["cases"])
    failed = len(entries) - passed - blocked
    report.update(
        passed=passed,
        failed=failed,
        blocked=blocked,
        total=len(entries),
        status="failed" if failed or blocked else "pass",
    )
    note = f"{blocked} blocked, " if blocked else ""
    if args.engine != "lean":
        counts = Counter(row["status"] for row in report["cases"])
        report["status_counts"] = dict(sorted(counts.items()))
        note = "".join(
            f"{count} {status}, "
            for status, count in sorted(counts.items())
            if status != "pass"
        )
        print(f"{passed} passed, {note}{len(entries)} total")
    else:
        print(f"{passed} passed, {failed} failed, {note}{len(entries)} total")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("root", nargs="?", type=Path)
    source.add_argument(
        "--fetch", action="store_true", help="use temporary, hash-checked public tests"
    )
    parser.add_argument("--engine", choices=PROFILES, default="lean")
    parser.add_argument(
        "--bloodnes",
        type=Path,
        metavar="WORKER",
        help="Trusted test-bloodnes executable from build_bloodnes.py",
    )
    parser.add_argument(
        "--core",
        type=Path,
        metavar="LIBRARY",
        help="Trusted libretro NES dynamic library",
    )
    parser.add_argument(
        "--worker",
        type=Path,
        metavar="EXE",
        help="Trusted standalone Rust emulator worker",
    )
    parser.add_argument(
        "--portable",
        action="store_true",
        help="Omit process details from per-case results",
    )
    parser.add_argument("--group", choices=[*GROUPS, *boards.GROUPS], default="suite")
    parser.add_argument(
        "--only",
        metavar="PATTERN",
        help="Play matching program/file names, such as 'vrc24test/*'",
    )
    parser.add_argument(
        "--cache",
        type=Path,
        metavar="DIR",
        help="With --fetch, keep the checked downloads here and reuse them",
    )
    parser.add_argument(
        "--show", action="store_true", help="Print the screen of each failed text test"
    )
    parser.add_argument(
        "--allow-incomplete",
        action="store_true",
        help="Succeed if nothing failed, even if some images gave no verdict",
    )
    parser.add_argument("--report", type=Path)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--max-frames", type=int, default=3600)
    parser.add_argument("--timeout", type=int, default=300, help="seconds per process")
    args = parser.parse_args()
    if min(args.jobs, args.max_frames, args.timeout) < 1:
        parser.error("jobs, max-frames and timeout must be positive")
    if (args.engine in LIBRETRO) != bool(args.core):
        parser.error("use --core with a libretro engine only")
    if (args.engine in WORKERS) != bool(args.worker):
        parser.error("use --worker with a standalone Rust engine only")
    if (args.engine == "bloodnes") != bool(args.bloodnes):
        parser.error("use --engine bloodnes and --bloodnes PATH together")
    args.worker = args.worker or args.bloodnes
    board_group = args.group in boards.GROUPS
    if board_group and args.engine not in boards.ENGINES:
        parser.error(f"--group {args.group} runs on {', '.join(boards.ENGINES)}")
    extras = args.only or args.cache or args.show or args.allow_incomplete
    if not board_group and extras:
        parser.error(
            "--only, --cache, --show and --allow-incomplete need a board, region or port group"
        )
    if board_group and args.max_frames != parser.get_default("max_frames"):
        parser.error(f"each rule sets its own frames in --group {args.group}")
    if args.cache and not args.fetch:
        parser.error("use --cache with --fetch")
    stem = "nes" if args.engine == "lean" else f"nes-{args.engine}"
    args.report = args.report or Path(f".local/{stem}-{args.group}.json")
    report = {
        "group": args.group,
        "engine": args.engine,
        # The rules name the region, the frames and the presses of each case.
        "profile": PROFILES[args.engine]
        .replace("NTSC", "region per case")
        .replace("neutral pads", "inputs per case")
        if board_group
        else PROFILES[args.engine],
        **(
            {
                "manifest_sha256": boards.GROUPS[args.group][1],
                "rules_sha256": boards.RULES[1],
            }
            if board_group
            else {
                "rom_revision": REVISION,
                "manifest_sha256": GROUPS[args.group][2],
                "max_frames": args.max_frames,
            }
        ),
        "timeout_seconds": args.timeout,
        "cases": [],
    }
    try:
        (run_boards if board_group else run)(args, report)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        report["status"] = "setup-failed"
        if board_group:
            print(error, file=sys.stderr)
        print(
            "Failed to prepare the pinned diagnostics, revision or runner",
            file=sys.stderr,
        )
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    accepted = {"pass", "incomplete"} if args.allow_incomplete else {"pass"}
    return int(report["status"] not in accepted)


if __name__ == "__main__":
    sys.exit(main())
