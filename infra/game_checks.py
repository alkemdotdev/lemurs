#!/usr/bin/env python3
"""Run registered game checks. Narrow the list only for an isolated game."""

import argparse
import json
import re
import subprocess
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IMPORT = re.compile(r"\s*import\s+([A-Za-z0-9_'.]+(?:\s+[A-Za-z0-9_'.]+)*)\s*")
GAME_IMPORT = re.compile(r"^Lemurs\.([^.]+)\.Games\.([^.]+)(?:\.|$)")


def git(root, *args):
    return subprocess.check_output(["git", *args], cwd=root, stderr=subprocess.DEVNULL)


def cargo_graph(root):
    output = subprocess.check_output(
        ["cargo", "metadata", "--locked", "--all-features", "--format-version", "1"],
        cwd=root,
    )
    return json.loads(output)


def changed_game(root, base, owners):
    # Resolve the event base, not just HEAD's previous commit. A PR or push
    # can include a shared change followed by a game-only change.
    commit = (
        git(root, "rev-parse", "--verify", "--end-of-options", f"{base}^{{commit}}")
        .strip()
        .decode("ascii")
    )
    git(root, "merge-base", "--is-ancestor", commit, "HEAD")
    # Dependency analysis reads the checkout. Uncommitted tracked edits can
    # make its graph differ from the committed change under consideration.
    git(root, "diff", "--quiet", "HEAD", "--")
    changed = git(
        root, "diff", "--name-status", "-z", "--no-renames", commit, "HEAD", "--"
    )
    records = changed.removesuffix(b"\0").split(b"\0")
    if not changed.endswith(b"\0") or len(records) % 2:
        return None
    selected = set()
    for status, raw in zip(records[::2], records[1::2], strict=True):
        path = Path(raw.decode("utf-8"))
        if status != b"M" or path.name in {"game.toml", "Cargo.toml"}:
            return None
        if (root / path).is_symlink() or not (root / path).is_file():
            return None
        game = owners.get(Path(*path.parts[:4]))
        if game is None:
            return None
        selected.add(game)
    return selected.pop() if len(selected) == 1 else None


def rust_isolated(root, owners, tracked):
    # Cargo's resolved edges include indirect and renamed dependencies. Any
    # path into a game from another owner must cross a direct edge somewhere.
    graph = cargo_graph(root)
    packages = {}
    manifests = set()
    for package in graph["packages"]:
        manifest = Path(package["manifest_path"]).resolve()
        manifests.add(manifest)
        folder = manifest.relative_to(root) if manifest.is_relative_to(root) else None
        packages[package["id"]] = (
            owners.get(Path(*folder.parts[:4])) if folder else None
        )
    for path in tracked:
        if path.name != "Cargo.toml" or path == Path("Cargo.toml"):
            continue
        if (root / path).is_symlink() or (root / path).resolve() not in manifests:
            return False
    nodes = graph["resolve"]["nodes"]
    if len(nodes) != len(packages) or {node["id"] for node in nodes} != set(packages):
        return False
    for node in nodes:
        for dependency in node["dependencies"]:
            destination = packages[dependency]
            if destination is not None and packages[node["id"]] != destination:
                return False
    return True


def lean_isolated(root, owners, tracked):
    # The import-only umbrella and the always-run Dash benchmark can observe
    # a game. Neither may feed another module that could depend on that game.
    umbrella = Path("Lemurs.lean")
    if umbrella not in tracked:
        return False
    for path in tracked:
        if path.suffix != ".lean":
            continue
        source = root / path
        if source.is_symlink() or not source.is_file():
            return False
        for line in source.read_text(encoding="utf-8").splitlines():
            if not line.strip():
                continue
            if path != umbrella and not re.search(r"\bimport\b", line):
                continue
            match = IMPORT.fullmatch(line)
            if not match:
                return False
            for module in match.group(1).split():
                if module in {"Lemurs", "benchmarks.Dash"} or module.startswith(
                    "benchmarks.Dash."
                ):
                    return False
                edge = GAME_IMPORT.match(module)
                if edge:
                    target = Path("Lemurs", edge[1], "Games", edge[2])
                    if target not in owners:
                        return False
                    if path == umbrella or path.is_relative_to(target):
                        continue
                    if path == Path("benchmarks/Dash.lean") and target == Path(
                        "Lemurs/Toy/Games/Dash"
                    ):
                        continue
                    return False
    return True


def select(root, base, registered):
    """Return the selected IDs and enough context to explain a wider run."""
    if not base:
        return registered, "no event base"
    root = root.resolve()
    try:
        tracked = {
            Path(path.decode("utf-8"))
            for path in git(
                root, "ls-files", "-z", "--", "*.lean", "*Cargo.toml", "*game.toml"
            ).split(b"\0")
            if path
        }
        owners = {}
        for path in tracked:
            if len(path.parts) != 5 or not path.match("Lemurs/*/Games/*/game.toml"):
                continue
            if (root / path).is_symlink():
                return registered, "linked manifest"
            with (root / path).open("rb") as stream:
                owners[path.parent] = tomllib.load(stream)["id"]
        if sorted(owners.values()) != sorted(registered):
            return registered, "game discovery differs from tracked manifests"
        selected = changed_game(root, base, owners)
        if selected is None:
            return registered, "diff is not limited to edits within one registered game"
        if not lean_isolated(root, owners, tracked):
            return registered, "shared or uncertain Lean imports"
        if not rust_isolated(root, owners, tracked):
            return registered, "shared or uncertain Cargo dependencies"
        return [selected], "isolated game"
    except (
        OSError,
        subprocess.CalledProcessError,
        ValueError,
        KeyError,
        TypeError,
    ) as error:
        return (
            registered,
            f"cannot verify base or dependencies ({type(error).__name__})",
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", help="ancestor commit; omit to check all games")
    args = parser.parse_args()
    result = subprocess.run(
        ["cargo", "lemurs", "list"],
        cwd=ROOT,
        check=True,
        stdout=subprocess.PIPE,
        text=True,
    )
    games = result.stdout.splitlines()
    if not games or not all(games) or len(games) != len(set(games)):
        raise RuntimeError("expected at least one registered game and unique game IDs")
    checks, reason = select(ROOT, args.base, games)
    print(
        f"Checking {len(checks)} of {len(games)} games ({reason}): {', '.join(checks)}",
        flush=True,
    )
    for game in checks:
        subprocess.run(["cargo", "lemurs", "check", game], cwd=ROOT, check=True)


if __name__ == "__main__":
    try:
        main()
    except (subprocess.CalledProcessError, OSError, RuntimeError) as error:
        sys.exit(f"game checks: {error}")
