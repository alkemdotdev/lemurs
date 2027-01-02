#!/usr/bin/env python3
"""Count the host instructions that Lemurs event-driven needs for one NES picture.

A time moves with the load of the machine. Callgrind counts the same instructions
on every run, so a single run shows even a small change.

  python3 infra/nes_work.py                   count HEAD
  python3 infra/nes_work.py origin/main HEAD  compare commits, oldest first
  python3 infra/nes_work.py --steps           bring steps.json up to date
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import tomllib
from collections.abc import Iterable, Sequence
from concurrent.futures import ThreadPoolExecutor
from functools import cached_property
from pathlib import Path

if __package__:
    from .benchmarks import NESEMU_CASES as SCENES
else:
    from benchmarks import NESEMU_CASES as SCENES

ROOT = Path(__file__).resolve().parents[1]
PUBLISHED = ROOT / "benchmarks/nesemu/example"
RECORD = ROOT / "benchmarks/nesemu/steps/steps.json"
MAIN = "origin/main"
MODES = {"av": "RGB + 48kHz audio", "state": "State only"}
# Both runs contain the startup and the first pictures, so their difference doesn't.
FRAMES = (60, 120)
# The same trials as in the published speed comparison.
TRIALS, TIMED_FRAMES = 10, 240

# The pull requests in steps.json, in the order of their merge. Once a speed
# change is on main, add it here and run the script with --steps.
STEPS = {
    73: "Before the speed work",
    75: "Colors two pixels at a time",
    79: "Sound in whole waits",
    80: "Lines eight pixels at a time",
    81: "The CPU runs ahead",
    82: "Lines cut by a register write",
    83: "Interrupts on the fast path",
    84: "Sprites in bands of eight lines",
    85: "Painted tiles kept",
    86: "Only changed rows in RGB",
    87: "Comparison and branch in one step",
}
BENCH = "Lemurs/NES/crates/bench-nesemu"

Counts = dict[str, list[int]]  # host instructions per picture: output, then scene


def run(*command: str | Path, cwd: Path | None = None) -> None:
    subprocess.run(command, cwd=cwd or ROOT, check=True)


def output(*command: str | Path, cwd: Path | None = None) -> str:
    return subprocess.check_output(command, cwd=cwd or ROOT, text=True).strip()


def play(
    program: str | Path, rom: str | Path, mode: str, frames: int, result: str | Path
) -> list[str | Path]:
    """The timed worker of bench-nesemu. Frame counts always take three digits."""
    options = ["--mode", mode, "--frames", f"{frames:03}"]
    return [program, *options, "sample", "event-driven", rom, result]


def instructions(
    valgrind: str | Path, program: Path, rom: Path, mode: str, frames: int
) -> int:
    """Play one scene under Callgrind and count what the whole process executes.

    The same program has to give the same count every time. Two things would move it:
    - Copying memory takes a few steps more at some addresses, and a longer
      environment or command line moves the stack. So both always stay the same.
    - The result holds a time of eight or nine digits. So writing it doesn't count.
    """
    with tempfile.TemporaryDirectory(dir=program.parent) as tmp:
        (Path(tmp) / "bench").symlink_to(program)
        (Path(tmp) / "scene").symlink_to(rom)
        worker = subprocess.run(
            [
                valgrind,
                "--tool=callgrind",
                "--callgrind-out-file=profile",
                # Count from the start, except inside the JSON writer. The first
                # option also turns off the start, so the order matters.
                "--toggle-collect=*serialize_entry*",
                "--collect-atstart=yes",
                *play("./bench", "scene", mode, frames, "result"),
            ],
            cwd=tmp,
            env={},
            capture_output=True,
            text=True,
            check=False,
        )
        if worker.returncode:
            raise ValueError(f"{rom.stem} ({mode}) failed\n{worker.stderr[-800:]}")
        profile = (Path(tmp) / "profile").read_text()
    [total] = re.findall(r"^totals: (\d+)$", profile, re.MULTILINE)
    return int(total)


def per_picture(
    valgrind: str | Path, program: Path, roms: Sequence[Path], jobs: int
) -> Counts:
    """Host instructions for one picture, for each output and scene."""
    runs = [(rom, mode, frames) for mode in MODES for rom in roms for frames in FRAMES]
    with ThreadPoolExecutor(jobs) as pool:
        counts = pool.map(lambda args: instructions(valgrind, program, *args), runs)
        totals = dict(zip(runs, counts))
    first, last = FRAMES
    return {
        mode: [
            round((totals[rom, mode, last] - totals[rom, mode, first]) / (last - first))
            for rom in roms
        ]
        for mode in MODES
    }


class Workshop:
    """Builds commits one after the other in a private clone and plays them.

    Nothing starts before someone asks for it, because a new commit ID alone
    needs no build.
    """

    def __init__(self, folder: Path, jobs: int) -> None:
        self.folder, self.jobs = folder, jobs

    @cached_property
    def valgrind(self) -> str:
        """The installed Valgrind, or the one in nixpkgs."""
        if installed := shutil.which("valgrind"):
            return installed
        if not shutil.which("nix"):
            raise ValueError("install Valgrind first, because Callgrind is part of it")
        find = ["sh", "-c", "command -v valgrind"]
        return output("nix", "shell", "nixpkgs#valgrind", "-c", *find)

    @cached_property
    def setup(self) -> dict[str, str]:
        """What all steps have to share."""
        model = re.search(r"model name\s*: (.+)", Path("/proc/cpuinfo").read_text())
        return {
            "cpu": model[1] if model else "unknown",
            "rustc": output("rustc", "--version"),
            "valgrind": output(self.valgrind, "--version"),
        }

    @cached_property
    def clone(self) -> Path:
        folder = self.folder / "clone"
        run("git", "clone", "--quiet", "--shared", "--no-checkout", ROOT, folder)
        return folder

    def build(self, commit: str) -> Path:
        """Return bench-nesemu as of this commit."""
        program = self.folder / commit
        if program.exists():
            return program
        title = output("git", "log", "-1", "--format=%h %s", commit)
        print(f"Building {title}", file=sys.stderr, flush=True)
        run("git", "checkout", "--quiet", "--detach", commit, cwd=self.clone)
        if output("rustc", "--version", cwd=self.clone) != self.setup["rustc"]:
            raise ValueError(f"{title} asks for another compiler")
        cargo = ["cargo", "build", "--quiet", "--release", "--locked"]
        run(*cargo, "--target-dir=target", "-p", "bench-nesemu", cwd=self.clone)
        shutil.copy2(self.clone / "target/release/bench-nesemu", program)
        return program

    @cached_property
    def roms(self) -> list[Path]:
        """The public scenes. Every commit plays the cartridges that we timed."""
        run("lake", "--quiet", "build", "bench-nesemu-lean", cwd=self.clone)
        roms = []
        for scene in SCENES:
            rom = self.folder / f"{scene}.nes"
            run(self.clone / ".lake/build/bin/bench-nesemu-lean", "image", scene, rom)
            timed = json.loads((PUBLISHED / scene / "raw.json").read_text())
            digest = hashlib.sha256(rom.read_bytes()).hexdigest()
            if digest != timed["rom_sha256"]:
                raise ValueError(f"{scene} is another cartridge than the one we timed")
            roms.append(rom)
        return roms

    def count(self, commit: str) -> Counts:
        program = self.build(commit)
        return per_picture(self.valgrind, program, self.roms, self.jobs)

    def time(self, commits: Sequence[str], core: int) -> list[list[list[float]]]:
        """Frames/s of several commits that take turns on one core."""
        programs = [self.build(commit) for commit in commits]
        trials: list[list[list[float]]] = [[[] for _ in SCENES] for _ in commits]
        result = self.folder / "result.json"
        for trial in range(TRIALS):
            for scene, rom in enumerate(self.roms):
                for turn in range(len(commits)):
                    who = (trial + turn) % len(commits)
                    worker = play(programs[who], rom, "av", TIMED_FRAMES, result)
                    run("taskset", "-c", str(core), *worker)
                    elapsed = json.loads(result.read_text())["elapsed_ns"]
                    result.unlink()
                    speed = TIMED_FRAMES * 1e9 / elapsed
                    trials[who][scene].append(round(speed, 1))
        return trials


def merged(branch: str) -> list[str]:
    """Find the squashed commit of each step by its pull request number."""
    found: dict[int, str] = {}
    log = output("git", "log", "--first-parent", "--format=%H %s", branch)
    for line in log.splitlines():
        commit, title = line.split(" ", 1)
        if pull := re.search(r"\(#(\d+)\)$", title):
            found[int(pull[1])] = commit
    if missing := [f"#{pull}" for pull in STEPS if pull not in found]:
        raise ValueError(f"{branch} doesn't have {', '.join(missing)}")
    return [found[pull] for pull in STEPS]


def sources() -> list[str]:
    """What bench-nesemu is built from. Its tests and examples don't move a count.

    The Lean sources have a stand-in. CI keeps the Rust files in wasm/ equal to the
    output of the Lean generator.
    """
    crates: list[Path] = []
    queue = [ROOT / BENCH]
    while queue:
        crate = queue.pop().resolve()
        if crate not in crates:
            crates.append(crate)
            manifest = tomllib.loads((crate / "Cargo.toml").read_text())
            needs = manifest.get("dependencies", {}).values()
            queue += [crate / need["path"] for need in needs if "path" in need]
    files = ("Cargo.toml", "build.rs", "src", "wasm")
    inside = [str(crate.relative_to(ROOT) / file) for crate in crates for file in files]
    return [".cargo", "Cargo.lock", "Cargo.toml", *inside]


def same_program(old: str, new: str) -> bool:
    """Whether two trees build the same program. An unknown tree counts as different."""
    command = ["git", "diff", "--quiet", old, new, "--", *sources()]
    return not subprocess.run(
        command, cwd=ROOT, stderr=subprocess.DEVNULL, check=False
    ).returncode


def update(
    record: dict, commits: Sequence[str], shop: Workshop, core: int | None = None
) -> dict:
    """Bring the record up to date and count only what changed.

    A count belongs to the program, so it survives a new commit ID. The speeds of
    the first and the last step come from one session, so they stay or go together.
    """
    known = {step["pull"]: step for step in record.get("steps", [])}
    merges = dict(zip(STEPS, commits, strict=True))
    trees = {
        pull: output("git", "rev-parse", f"{commit}^{{tree}}")
        for pull, commit in merges.items()
    }
    stale = [
        pull
        for pull in STEPS
        if pull not in known or not same_program(known[pull]["tree"], trees[pull])
    ]
    setup = {key: record.get(key) for key in ("cpu", "rustc", "valgrind")}
    if (stale or core is not None) and shop.setup != setup:
        # One compiler for all steps, or the changes between them mean nothing.
        setup, known, stale = shop.setup, {}, list(STEPS)
    counts = {}
    for pull in STEPS:
        if pull in stale:
            counts[pull] = shop.count(merges[pull])
        else:
            counts[pull] = {mode: known[pull][mode] for mode in MODES}

    def still_timed(pull: int) -> bool:
        old = known.get(pull, {})
        return "fps" in old and all(old[m] == counts[pull][m] for m in MODES)

    first, *_, last = STEPS
    speeds = {}
    if core is not None:
        trials = shop.time([merges[first], merges[last]], core)
        speeds = dict(zip((first, last), trials))
    elif still_timed(first) and still_timed(last):
        speeds = {pull: known[pull]["fps"] for pull in (first, last)}
    return {
        "schema": 1,
        **setup,
        "frames": list(FRAMES),
        "scenes": list(SCENES),
        "steps": [
            {
                "pull": pull,
                "commit": merges[pull],
                "tree": trees[pull],
                "name": name,
                **counts[pull],
                **({"fps": speeds[pull]} if pull in speeds else {}),
            }
            for pull, name in STEPS.items()
        ],
    }


def dump(record: dict) -> str:
    """Keep each list of numbers on one line, so a diff stays readable."""
    text = json.dumps(record, indent=2)
    return re.sub(r"\[\s+([^][{}]+?)\s+\]", joined, text) + "\n"


def joined(numbers: re.Match[str]) -> str:
    return f"[{' '.join(numbers[1].split())}]"


def table(rows: Iterable[tuple[str, Counts]]) -> str:
    """Compare commits in Markdown, one table per output."""
    lines = ["Host instructions for one NES picture"]
    for mode, title in MODES.items():
        lines += [
            "",
            f"| {title} | {' | '.join(SCENES)} | Geometric mean | Change |",
            f"| --- |{' ---: |' * (len(SCENES) + 2)}",
        ]
        before = None
        for name, counts in rows:
            mean = statistics.geometric_mean(counts[mode])
            change = f"{100 * (mean / before - 1):+.1f}%" if before else ""
            numbers = " | ".join(f"{count:,.0f}" for count in [*counts[mode], mean])
            lines.append(f"| {name} | {numbers} | {change} |")
            before = mean
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "commits", nargs="*", metavar="COMMIT", help="what to count, HEAD by default"
    )
    parser.add_argument(
        "--steps",
        action="store_true",
        help=f"write {RECORD.relative_to(ROOT)}. Give one commit per step,"
        f" or none to take the merged pull requests from {MAIN}",
    )
    parser.add_argument(
        "--time",
        type=int,
        metavar="CORE",
        help="with --steps, also time the first and the last step on this idle core",
    )
    parser.add_argument(
        "--jobs",
        type=int,
        default=min(8, os.cpu_count() or 1),
        help="how many scenes play at once while counting, %(default)s by default",
    )
    args = parser.parse_args()
    if args.time is not None and not args.steps:
        parser.error("--time needs --steps")
    if args.steps and len(args.commits) not in (0, len(STEPS)):
        parser.error(f"give one commit for each of the {len(STEPS)} steps, or none")

    names = args.commits or (merged(MAIN) if args.steps else ["HEAD"])
    commits = [output("git", "rev-parse", f"{name}^{{commit}}") for name in names]
    if "HEAD" in names and output("git", "status", "--porcelain", "-uno"):
        print("Counting HEAD without your uncommitted changes", file=sys.stderr)
    (ROOT / ".local").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / ".local", prefix="nes-work-") as tmp:
        shop = Workshop(Path(tmp), args.jobs)
        if args.steps:
            old = json.loads(RECORD.read_text()) if RECORD.exists() else {}
            record = update(old, commits, shop, args.time)
            RECORD.parent.mkdir(exist_ok=True)
            RECORD.write_text(dump(record))
            steps = record["steps"]
            rows = [(f"#{step['pull']} {step['name']}", step) for step in steps]
        else:
            rows = [(commit[:7], shop.count(commit)) for commit in commits]
    print(table(rows))
    if args.steps and "fps" not in steps[-1]:
        print("The steps have no speeds yet. Add --time CORE.", file=sys.stderr)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"nes_work: {error}")
