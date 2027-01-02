"""Fetch the pinned board, region, sound and port tests and judge what they show.

Every engine only plays a cartridge and hands back its last picture, its RAM and
its sound. The rules in Lemurs/NES/Tests/programs.toml turn that into a verdict,
so one rule judges all engines. See Lemurs/NES/Boards/Tests.md.
"""

import fnmatch
import hashlib
import io
import json
import math
import re
import struct
import subprocess
import tempfile
import threading
import time
import tomllib
import zipfile
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from http.client import HTTPException
from pathlib import Path
from urllib.parse import quote, urlsplit
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "Lemurs/NES/Tests"
RULES = (
    "programs.toml",
    "5fc496ce54191ffb48e965af9406fb39f0acc7d9127e866ac1228122f58904dd",
)
GROUPS = {
    "boards": (
        "boards.sha256",
        "d97ce18c614e9885d8200fb814d07c2b913fc229031a4b27e3a608843b54fe3b",
    ),
    "mappers": (
        "mappers.sha256",
        "3f874d1ec18251296a3d3e50b982d67b68ab83955f1df75f0bfc06a433ff9861",
    ),
    "regions": (
        "regions.sha256",
        "48c73b0956fcebf4b413c0b64d13a9417ec32403b549035c8ae271c60337952d",
    ),
    "audio": (
        "audio.sha256",
        "aa248f8dd572ea5b4154d5d8aa78e98d6834302dd1e2eb64acd9d574e8bd6176",
    ),
    "ports": (
        "ports.sha256",
        "45650d69bd3adb7be086945f4e2f5cacbbcdce674d44af40166325354459e8c1",
    ),
    "disks": (
        "disks.sha256",
        "c237d89848e10b9c924c71fd09fb177ac033371d115f8eee795dc73155532cb4",
    ),
}
ENGINES = ("lean", "native", "event-driven", "mesen", "fceumm", "nestopia")
# The option that selects a 50 Hz console in each libretro core.
REGIONS = {
    "mesen": lambda region: {"mesen_region": {"pal": "PAL", "dendy": "Dendy"}[region]},
    "fceumm": lambda region: {
        "fceumm_region": {"pal": "PAL", "dendy": "Dendy"}[region]
    },
    "nestopia": lambda region: {
        "nestopia_favored_system": region,
        "nestopia_force_system": region,
    },
}
HOSTS = {"raw.githubusercontent.com", "github.com"}
IMAGE_LIMIT = 3 << 20
WIDTH, HEIGHT = 256, 240
# What a judge can say about an image that ran to its end without a pass.
NO_RESULT = {"diagnostic-failed", "picture-mismatch", "frame-timeout", "no-verdict"}
# A result must stay on screen this long before it counts.
STILL = 30
# These ten palette entries all show black.
BLACKS = bytes([0x0D, 0x0E, 0x0F, 0x1D, 0x1E, 0x1F, 0x2E, 0x2F, 0x3E, 0x3F])


def pinned(name, pin):
    data = (TESTS / name).read_bytes()
    found = hashlib.sha256(data).hexdigest()
    if found != pin:
        raise ValueError(f"{name}: expected SHA-256 {pin}, got {found}")
    return data.decode("utf-8")


def parse_manifest(text):
    """Return (sha, program, file) rows. Comments and blank lines separate programs."""
    rows = []
    for number, line in enumerate(text.splitlines(), 1):
        if not line or line.startswith("#"):
            continue
        match = re.fullmatch(
            r"([0-9a-f]{64})  (\w[\w.-]*)/(\w[\w.-]*\.(?:nes|fds))", line, re.ASCII
        )
        if not match:
            raise ValueError(f"line {number}: expected a digest and program/file")
        rows.append(match.groups())
    names = [row[1:] for row in rows]
    if len(set(names)) != len(names):
        raise ValueError("duplicate test path")
    return rows


def cases(group):
    """Join each pinned image to the rule that judges it."""
    rules = tomllib.loads(pinned(*RULES))
    found = []
    for sha, program, file in parse_manifest(pinned(*GROUPS[group])):
        rule = dict(rules["program"][program])
        rule.update(rule.pop("image", {}).get(file, {}))
        rule["glyphs"] = rules["font"].get(rule.get("font"))
        rule["source"] = rules["source"][rule["from"]]
        rule["doubt"] = rules["doubt"].get(program, {}).get(file)
        found.append({"rom": f"{program}/{file}", "sha": sha, "file": file, **rule})
    return found


# Fetch


def retrieve(url, limit):
    parts = urlsplit(url)
    if parts.scheme != "https" or parts.hostname not in HOSTS:
        raise ValueError(f"unexpected download host in {url}")
    for attempt in range(3):
        try:
            with urlopen(url, timeout=60) as response:
                data = response.read(limit + 1)
            break
        except (OSError, HTTPException):
            if attempt == 2:
                raise OSError(f"could not retrieve {url}") from None
            time.sleep(2**attempt)
    if len(data) > limit:
        raise ValueError(f"{url} exceeds {limit} bytes")
    return data


def address(case):
    """Return the image's URL, or its archive's URL with the member path."""
    source = case["source"]
    name = case.get("names", {}).get(case["file"], case["file"])
    member = f"{case['path']}/{name}" if case.get("path") else name
    if "archive" in source:
        return source["archive"], member
    if "release" in source:
        return f"{source['release']}/{quote(name)}", None
    base = f"https://raw.githubusercontent.com/{source['github']}/{source['commit']}"
    return f"{base}/{quote(member)}", None


def check(case, image):
    found = hashlib.sha256(image).hexdigest()
    if found != case["sha"]:
        raise ValueError(f"{case['rom']}: expected SHA-256 {case['sha']}, got {found}")
    return image


def fetch(root, entries, jobs=4):
    """Save every missing image under root. Accept only the pinned bytes."""

    def save(case, image):
        path = root / case["rom"]
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(check(case, image))

    wanted = [case for case in entries if not (root / case["rom"]).is_file()]
    archives = {}
    for case in wanted:
        url, member = address(case)
        if member is None:
            continue
        if url not in archives:
            data = retrieve(url, IMAGE_LIMIT)
            if hashlib.sha256(data).hexdigest() != case["source"]["sha256"]:
                raise ValueError(f"unexpected archive {url}")
            archives[url] = zipfile.ZipFile(io.BytesIO(data))
        # Read one named member. Never extract paths an archive chooses.
        try:
            info = archives[url].getinfo(member)
        except KeyError:
            raise ValueError(f"{url} has no {member}") from None
        if info.file_size > IMAGE_LIMIT:
            raise ValueError(f"{case['rom']} exceeds {IMAGE_LIMIT} bytes")
        save(case, archives[url].read(info))
    single = [case for case in wanted if address(case)[1] is None]
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        list(pool.map(lambda c: save(c, retrieve(address(c)[0], IMAGE_LIMIT)), single))


# Read the screen


def font(glyphs, image):
    """Find the test's own font in its image. Map each character to 8 rows of ink."""
    start = image.find(bytes.fromhex(glyphs["find"]))
    if start < 0:
        raise ValueError("the image does not contain the named font")
    base = start - glyphs["at"]
    if base < 0:
        raise ValueError("the font starts before the image")
    table = {}
    for index, char in enumerate(glyphs["chars"]):
        match glyphs["layout"]:
            case "tile":  # 16-byte pattern table entries, ink in either plane
                tile = image[base + 16 * index :][:16].ljust(16, b"\0")
                rows = bytes(a | b for a, b in zip(tile[:8], tile[8:]))
            case "packed":  # 8 bytes each
                rows = image[base + 8 * index :][:8]
            case "striped":  # Holy Mapperel keeps 5 rows, even tiles then odd
                column = 32 * (index & 1) + (index >> 1)
                places = [base + 64 * y + column for y in range(5)]
                rows = b"".join(image[i : i + 1] for i in places)
        table.setdefault(char, rows.ljust(8, b"\0"))
    table[" "] = bytes(8)
    return table


def cells(picture):
    """Split the picture into 30 rows of 32 tiles. Any color but the backdrop is ink."""
    backdrop = Counter(picture).most_common(1)[0][0]
    grid = []
    for top in range(0, HEIGHT, 8):
        lines = [picture[y * WIDTH :][:WIDTH] for y in range(top, top + 8)]
        grid.append(
            [
                bytes(
                    sum((line[x + i] != backdrop) << (7 - i) for i in range(8))
                    for line in lines
                )
                for x in range(0, WIDTH, 8)
            ]
        )
    return grid


def shows(grid, table, phrase):
    """Compare shapes, so a font that draws O and 0 alike still matches."""
    wanted = [table[char] for char in phrase]
    return any(
        row[x : x + len(wanted)] == wanted
        for row in grid
        for x in range(len(row) - len(wanted) + 1)
    )


def transcript(grid, table):
    """Read the screen back for a person. Mark unknown tiles."""
    chars = {}
    for char, rows in table.items():
        chars.setdefault(rows, char)
    chars[bytes(8)] = " "
    lines = ("".join(chars.get(tile, "·") for tile in row).rstrip() for row in grid)
    return [line for line in lines if line.strip()]


# Judge


def status_byte(seen):
    """Return the final code at $6000, if the test first announced $80 there."""
    codes = [code for _, code in seen.get("status", [])]
    return codes[-1] if 0x80 in codes and codes[-1] < 0x80 else None


def judge_status(_case, _image, seen):
    code = status_byte(seen)
    if code is None:
        reason = "no result at $6000" if seen.get("status") else "$6000 is hidden"
        return {"status": "no-verdict", "reason": reason}
    return {"status": "diagnostic-failed" if code else "pass", "read": "$6000"}


def judge_text(case, image, seen):
    code = status_byte(seen) if case.get("status") else None
    table = font(case["glyphs"], image)
    grid = cells(seen["picture"])
    found = {"text": transcript(grid, table)}
    if code or any(shows(grid, table, phrase) for phrase in case.get("fail", [])):
        return {"status": "diagnostic-failed", **found}
    missing = [p for p in case["pass"] if not shows(grid, table, p)]
    wrong = [
        f"${a}: expected {want}, got {seen['ram'][int(a, 16)]:02x}"
        for a, want in case.get("ram", {}).items()
        if seen["ram"][int(a, 16)] != int(want, 16)
    ]
    if not missing and not wrong:
        if seen["still_since"] > seen["frames"] - STILL:
            return {"status": "frame-timeout", "reason": "still changing", **found}
        return {"status": "pass"}
    if missing and code == 0:
        # The test passed but left its font switched out.
        return {"status": "pass", "read": "$6000"}
    if missing and not any(shows(grid, table, p) for p in case["done"]):
        return {"status": "frame-timeout", "reason": "no result on screen", **found}
    return {"status": "diagnostic-failed", "missing": missing + wrong, **found}


def crop(case, picture):
    """Digest the whole picture, or the scanlines that hold the result."""
    first, end = case.get("rows", [0, HEIGHT])
    return hashlib.sha256(picture[first * WIDTH : end * WIDTH]).hexdigest()


def judge_picture(case, _image, seen):
    digest = crop(case, seen["picture"])
    if digest == case["picture"]:
        return {"status": "pass"}
    if len(set(seen["picture"])) == 1:
        return {"status": "frame-timeout", "reason": "blank screen"}
    return {"status": "picture-mismatch", "picture": digest}


def judge_words(case, image, seen):
    """Compare 16-bit results in RAM, then require the same values on screen."""
    found, wrong = {}, []
    for name, (place, low, high) in case["words"].items():
        found[name] = int.from_bytes(seen["ram"][place : place + 2], "little")
        if not low <= found[name] <= high:
            wrong.append(f"{name}: expected {low} to {high}, got {found[name]}")
    if not any(found.values()):
        return {"status": "frame-timeout", "reason": "no measurement in RAM"}
    if wrong:
        return {"status": "diagnostic-failed", "missing": wrong}
    return judge_picture(case, image, seen)


def tones(samples, rate):
    """Return the RMS level of every steady sound at least 1.5s long."""
    step = max(1, round(rate / 50))
    levels = []
    for start in range(0, len(samples) - step + 1, step):
        block = samples[start : start + step]
        mean = sum(block) / step
        levels.append(math.sqrt(sum((x - mean) ** 2 for x in block) / step))
    if not levels or max(levels) == 0:
        return []
    found, run = [], []
    for level in [*levels, -1.0]:
        center = sorted(run)[len(run) // 2] if run else level
        if run and not 0.8 * center <= level <= 1.25 * center:
            if len(run) >= 75 and center > 0.005 * max(levels):
                body = run[5:-5]  # Leave out the attack and the release.
                found.append(math.sqrt(sum(v * v for v in body) / len(body)))
            run = []
        run.append(level)
    return found


def judge_level(case, _image, seen):
    """Compare the cartridge's tone with the console's own square wave."""
    found = tones(seen["samples"], seen["audio_rate"])
    if len(found) < 2:
        return {"status": "no-verdict", "reason": f"heard {len(found)} of 2 tones"}
    console, cartridge = found[:2]
    level = round(20 * math.log10(cartridge / console), 2)
    low, high = case["decibels"]
    status = "pass" if low <= level <= high else "diagnostic-failed"
    return {"status": status, "decibels": level, "expected": [low, high]}


JUDGES = {
    "text": judge_text,
    "status": judge_status,
    "picture": judge_picture,
    "words": judge_words,
    "level": judge_level,
}


# Play


class Unsupported(Exception):
    """The engine refused this board, region or port before playing it."""


def presses(script):
    """Expand FRAME:BUTTONS:HOLD presses into one pad byte per frame."""
    pads = {}
    for press in filter(None, script.split(",")):
        first, buttons, hold = press.split(":")
        for frame in range(int(first), int(first) + int(hold)):
            pads[frame] = pads.get(frame, 0) | int(buttons, 16)
    return pads


def play_lean(exe, case, image, timeout):
    """Drive the playback pipe and keep the last picture and RAM."""
    frames, pads = case["frames"], presses(case.get("pads", ""))
    rows = bytearray()
    for frame in range(1, frames + 1):
        rows += bytes([frame in case.get("reset", []), pads.get(frame, 0), 0])
    area = WIDTH * HEIGHT
    size = 2048 + 2 * area
    with tempfile.TemporaryFile() as request, tempfile.TemporaryFile() as errors:
        request.write(image + rows)
        request.seek(0)
        process = subprocess.Popen(
            [exe, "--pipe-v1", str(len(image)), str(frames), case["region"]],
            stdin=request,
            stdout=subprocess.PIPE,
            stderr=errors,
        )
        late = threading.Event()
        timer = threading.Timer(timeout, lambda: (late.set(), process.kill()))
        timer.start()
        last, still, count = None, 1, 0
        try:
            while header := process.stdout.readline():
                body = process.stdout.read(size)
                count += 1
                if len(body) != size or int(header.split()[0]) != count:
                    raise OSError("truncated Lean frame")
                if last is None or last[2048:] != body[2048:]:
                    still = count
                last = body
            code = process.wait()
        finally:
            timer.cancel()
            process.kill()
            process.stdout.close()
            process.wait()
            if late.is_set():
                raise subprocess.TimeoutExpired(exe, timeout)
        errors.seek(0)
        reason = errors.read(4096).decode("utf-8", "replace").strip()
    if code:
        # Lean parses the board before it plays frame 1.
        if count == 0 and not reason.startswith("frame "):
            raise Unsupported(reason)
        raise OSError(reason)
    colors = last[2048 : 2048 + area].translate(
        bytes(0x0F if c in BLACKS else c for c in range(256))
    )
    order = {}
    picture = bytes(
        order.setdefault((c, e if c != 0x0F else 0), len(order))
        for c, e in zip(colors, last[2048 + area :])
    )
    return {
        "frames": count,
        "ram": last[:2048],
        "picture": picture,
        "still_since": still,
    }


def play_host(exe, args, case, image, timeout):
    """Run the Rust observer, which hosts both native engines and libretro cores."""
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        rom, out, sound = folder / "test.nes", folder / "seen", folder / "pcm"
        rom.write_bytes(image)
        command = [exe, "--engine", args.engine, "--sha256", case["sha"]]
        if args.core:
            command += ["--core", args.core, "--any-region"]
            if case["region"] != "ntsc":
                for key, value in REGIONS[args.engine](case["region"]).items():
                    command += ["--option", f"{key}={value}"]
        else:
            command += ["--region", case["region"]]
        if case.get("pads"):
            command += ["--pads", case["pads"]]
        if case.get("reset"):
            command += ["--reset", ",".join(map(str, case["reset"]))]
        if case["verdict"] == "level":
            command += ["--audio", sound]
        command += [rom, str(case["frames"]), out]
        result = subprocess.run(
            command, check=False, capture_output=True, timeout=timeout
        )
        if result.returncode or not out.is_file():
            lines = result.stderr.decode("utf-8", "replace").strip().splitlines()
            raise OSError(lines[-1].strip() if lines else f"exit {result.returncode}")
        seen = json.loads(out.read_text())
        if seen["outcome"] == "unsupported":
            raise Unsupported(seen["reason"])
        seen["ram"] = bytes.fromhex(seen["ram"])
        seen["picture"] = bytes.fromhex(seen["picture"])
        if case["verdict"] == "level":
            data = sound.read_bytes()
            seen["samples"] = struct.unpack(f"<{len(data) // 2}h", data)
    return seen


def run_case(exe, args, case):
    """Judge one image. Keep an image that contradicts its documentation apart."""
    row = judge_case(exe, args, case)
    if case.get("doubt") and row["status"] in NO_RESULT | {"unsupported"}:
        return {
            **row,
            "status": "doubted",
            "found": row["status"],
            "reason": case["doubt"],
        }
    return row


def judge_case(exe, args, case):
    """Play one image in a fresh process. Only a judge can return a pass."""
    row = {"rom": case["rom"], "rom_sha256": case["sha"], "region": case["region"]}
    verdict = case["verdict"]
    if verdict == "person":
        return {**row, "status": "not-run", "reason": case["why"]}
    if verdict == "blocked":
        return {**row, "status": "blocked", "reason": case["why"]}
    try:
        image = (args.root / case["rom"]).read_bytes()
    except OSError:
        return {**row, "status": "input-error"}
    if hashlib.sha256(image).hexdigest() != case["sha"]:
        return {**row, "status": "hash-mismatch"}
    try:
        if args.engine == "lean":
            if verdict == "level":
                raise Unsupported("the playback pipe carries no sound")
            seen = play_lean(exe, case, image, args.timeout)
        else:
            seen = play_host(exe, args, case, image, args.timeout)
        row |= {"frames": seen["frames"], "evidence": case["evidence"]}
        return {**row, **JUDGES[verdict](case, image, seen)}
    except Unsupported as reason:
        return {**row, "status": "unsupported", "reason": str(reason)}
    except subprocess.TimeoutExpired:
        return {**row, "status": "process-timeout"}
    except (OSError, ValueError) as reason:
        return {**row, "status": "run-error", "reason": str(reason)}


def summarize(rows):
    """A group passes only when every case passes. Name every other outcome."""
    counts = dict(sorted(Counter(row["status"] for row in rows).items()))
    missing = {"unsupported", "blocked", "not-run", "doubted"}
    if set(counts) == {"pass"}:
        status = "pass"
    else:
        status = "incomplete" if set(counts) <= missing | {"pass"} else "failed"
    return {"status": status, "total": len(rows), "status_counts": counts}


def line(row):
    note = row.get("reason") or "; ".join(row.get("missing", []))
    if "decibels" in row:
        note = f"{row['decibels']:+.2f} dB, expected {row['expected']}"
    return f"{row['status']} {row['rom']}" + (f" — {note}" if note else "")


def run(exe, args, entries):
    """Play every case and print it as it finishes, in manifest order."""
    rows = []
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for row in pool.map(lambda case: run_case(exe, args, case), entries):
            rows.append(row)
            print(line(row), flush=True)
            if args.show and row["status"] != "pass":
                print("\n".join(f"    {text}" for text in row.get("text", [])))
    return rows


def select(entries, pattern):
    """Keep the cases whose program/file matches. No pattern keeps them all."""
    if not pattern:
        return entries
    found = [case for case in entries if fnmatch.fnmatch(case["rom"], pattern)]
    if not found:
        raise ValueError(f"no test matches {pattern}")
    return found
