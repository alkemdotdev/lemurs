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


def tracked_manifests(root):
    files = git(
        root,
        "ls-files",
        "-z",
        "--",
        ":(glob)Lemurs/*/platform.toml",
        ":(glob)Lemurs/*/Games/*/game.toml",
    )
    return {Path(path.decode()) for path in files.split(b"\0") if path}


def game_registry(catalog, tracked):
    """Keep all owners for dependency checks, even games without a model."""
    owners = {}
    models = []
    admitted = set()
    for platform, entry in catalog["platforms"].items():
        area = Path(entry["directory"])
        admitted.add(area / "platform.toml")
        for slug, game in entry["games"].items():
            name = f"{platform}/{slug}"
            folder = Path(game["directory"])
            if (
                folder.parent != area / "Games"
                or folder.name == ".."
                or folder in owners
            ):
                raise RuntimeError(f"{name}: invalid or duplicate game folder {folder}")
            admitted.add(folder / "game.toml")
            owners[folder] = name
            if game["commands"].get("check"):
                models.append(name)
    # Widening to every registered game cannot recover an omitted check.
    if missing := tracked - admitted:
        raise RuntimeError(
            "unregistered manifests: " + ", ".join(map(str, sorted(missing)))
        )
    if not models:
        raise RuntimeError("expected at least one registered game with a check")
    return owners, sorted(models)


def cargo_graph(root):
    output = subprocess.check_output(
        ["cargo", "metadata", "--locked", "--all-features", "--format-version", "1"],
        cwd=root,
    )
    return json.loads(output)


def changes(root, base):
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
        raise ValueError("empty or incomplete diff")
    paths = {}
    for status, raw in zip(records[::2], records[1::2], strict=True):
        path = Path(raw.decode("utf-8"))
        if status not in {b"M", b"A", b"D"} or not str(path).isprintable():
            raise ValueError("unrecognized change")
        if status != b"D" and (
            (root / path).is_symlink() or not (root / path).is_file()
        ):
            raise ValueError("expected a regular file")
        paths[path] = status
    return paths


def changed_game(root, base, owners):
    selected = set()
    for path, status in changes(root, base).items():
        if status != b"M" or path.name in {"game.toml", "Cargo.toml"}:
            return None
        # CI has already checked the compiler export byte for byte. This file
        # follows its Lean sources. By itself it selects no single game.
        if path == Path("site/src/lib/lean-index.json"):
            continue
        game = owners.get(Path(*path.parts[:4]))
        if game is None:
            return None
        selected.add(game)
    return selected.pop() if len(selected) == 1 else None


def graph_isolated(root, owners, graph):
    # Cargo's resolved edges include indirect and renamed dependencies. Any
    # path into a game from another owner must cross a direct edge somewhere.
    packages = {}
    for package in graph["packages"]:
        manifest = Path(package["manifest_path"]).resolve()
        folder = manifest.relative_to(root) if manifest.is_relative_to(root) else None
        packages[package["id"]] = (
            owners.get(Path(*folder.parts[:4])) if folder else None
        )
    nodes = graph["resolve"]["nodes"]
    if len(nodes) != len(packages) or {node["id"] for node in nodes} != set(packages):
        return False
    for node in nodes:
        for dependency in node["dependencies"]:
            destination = packages[dependency]
            if destination is not None and packages[node["id"]] != destination:
                return False
    return True


def rust_isolated(root, owners, tracked):
    # A separate workspace, such as the benchmark workers, has a separate
    # lockfile. Its dependency edges can still point into a game.
    workspaces = {root}
    packages = set()
    for path in tracked:
        if path.name != "Cargo.toml":
            continue
        manifest = root / path
        if manifest.is_symlink():
            return False
        with manifest.open("rb") as stream:
            data = tomllib.load(stream)
        if "workspace" in data:
            workspaces.add(manifest.parent)
        if "package" in data or "workspace" not in data:
            packages.add(manifest)
    for workspace in sorted(workspaces):
        graph = cargo_graph(workspace)
        if not graph_isolated(root, owners, graph):
            return False
        packages.difference_update(
            Path(p["manifest_path"]).resolve() for p in graph["packages"]
        )
    return not packages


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


def isolated_game(root, base, owners):
    """Return the sole game ID, or a reason to check the whole project."""
    if not base:
        return None, "no event base"
    root = root.resolve()
    try:
        tracked = {
            Path(path.decode("utf-8"))
            for path in git(
                root, "ls-files", "-z", "--", "*.lean", "*Cargo.toml", "*game.toml"
            ).split(b"\0")
            if path
        }
        markers = {path for path in tracked if path.match("Lemurs/*/Games/*/game.toml")}
        if markers != {folder / "game.toml" for folder in owners}:
            return None, "game discovery differs from tracked manifests"
        if any((root / path).is_symlink() for path in markers):
            return None, "linked manifest"
        selected = changed_game(root, base, owners)
        if selected is None:
            return None, "diff is not limited to edits within one registered game"
        if not lean_isolated(root, owners, tracked):
            return None, "shared or uncertain Lean imports"
        if not rust_isolated(root, owners, tracked):
            return None, "shared or uncertain Cargo dependencies"
        return selected, "isolated game"
    except (
        OSError,
        subprocess.CalledProcessError,
        ValueError,
        KeyError,
        TypeError,
    ) as error:
        return (
            None,
            f"cannot verify base or dependencies ({type(error).__name__})",
        )


def select(root, base, owners, registered):
    selected, reason = isolated_game(root, base, owners)
    if selected is None:
        return registered, reason
    if selected not in registered:
        return [], f"{selected} has no model check"
    return [selected], reason


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", help="ancestor commit; omit to check all games")
    args = parser.parse_args()
    result = subprocess.run(
        ["cargo", "lemurs", "list", "--json"],
        cwd=ROOT,
        check=True,
        stdout=subprocess.PIPE,
        text=True,
    )
    owners, games = game_registry(json.loads(result.stdout), tracked_manifests(ROOT))
    checks, reason = select(ROOT, args.base, owners, games)
    print(
        f"Checking {len(checks)} of {len(games)} models ({reason})",
        ", ".join(checks),
        flush=True,
    )
    for game in checks:
        subprocess.run(["cargo", "lemurs", "check", game], cwd=ROOT, check=True)


if __name__ == "__main__":
    try:
        main()
    except (subprocess.CalledProcessError, OSError, RuntimeError, ValueError) as error:
        sys.exit(f"game checks: {error}")
