"""Check the project skill index and generate Claude's short entry points."""

import argparse
import posixpath
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SHARED = Path(".agents/skills")
CLAUDE = Path(".claude/skills")
IMPORTS = {Path("CLAUDE.md"): "@AGENTS.md", Path("GEMINI.md"): "@./AGENTS.md"}
LINK = re.compile(r"\]\(([^()\s]+)\)")


def entry(path, directory):
    return (
        path.parent.parent == directory
        and path.parent.name.startswith("lemurs-")
        and path.name == "SKILL.md"
    )


def render(source, text, tracked, errors):
    """Rebase ordinary inline links. All procedures stay in the shared tree."""
    destination = CLAUDE / source.parent.name

    def rebase(match):
        url = match[1]
        if url.startswith(("#", "https://", "http://", "mailto:")):
            return match[0]
        path, sep, fragment = url.partition("#")
        target = posixpath.normpath(posixpath.join(source.parent.as_posix(), path))
        if Path(target) not in tracked:
            errors.append(f"{source}: missing tracked link target {target}")
            return match[0]
        relative = posixpath.relpath(target, destination.as_posix())
        return f"]({relative}{sep}{fragment})"

    return LINK.sub(rebase, text)


def sync(root, tracked, *, write=False):
    errors = []
    outputs = {}
    if Path("AGENTS.md") not in tracked:
        return ["Missing AGENTS.md"]
    for path, directive in IMPORTS.items():
        if (
            path not in tracked
            or (root / path).read_text(encoding="utf-8").strip() != directive
        ):
            errors.append(f"{path}: expected {directive}")

    index = (root / "AGENTS.md").read_text(encoding="utf-8")
    sources = {p for p in tracked if entry(p, SHARED)}
    if not sources:
        errors.append("No Lemurs skills found")
    indexed = {Path(m[1]) for m in LINK.finditer(index)}
    for source in sorted(sources):
        name = source.parent.name
        text = (root / source).read_text(encoding="utf-8")
        header, separator, body = text.partition("\n---\n")
        if (
            len(name) > 64
            or not re.fullmatch(r"lemurs-[a-z0-9]+(?:-[a-z0-9]+)*", name)
            or not separator
            or not body.strip()
            or not header.startswith("---\n")
            or f"name: {name}" not in header.splitlines()
            or not re.search(r"(?m)^description: .*\w", header)
        ):
            errors.append(f"{source}: check the name, description and Markdown body")
        if source not in indexed:
            errors.append(f"AGENTS.md: missing skill {name}")
        outputs[CLAUDE / name / "SKILL.md"] = render(source, text, tracked, errors)

    for path in sorted(tracked):
        if entry(path, CLAUDE) and path not in outputs:
            errors.append(f"{path}: remove the obsolete copy or restore its source")
        if (
            path.is_relative_to(SHARED)
            and "references" in path.parts
            and path.suffix == ".md"
        ):
            render(path, (root / path).read_text(encoding="utf-8"), tracked, errors)
    for path in sorted(indexed):
        if path.is_relative_to(SHARED) and path not in tracked:
            errors.append(f"AGENTS.md: missing {path}")

    for path in outputs:
        if any((root / p).is_symlink() for p in [path, *path.parents]):
            errors.append(f"{path}: expected a regular file and directories")
    if errors:
        return errors

    for path, expected in outputs.items():
        dest = root / path
        if write:
            if (
                dest.exists()
                and path not in tracked
                and dest.read_text(encoding="utf-8") != expected
            ):
                errors.append(f"{path}: refusing to overwrite an untracked file")
                continue
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_text(expected, encoding="utf-8")
        elif path not in tracked or dest.read_text(encoding="utf-8") != expected:
            errors.append(
                f"{path}: run python3 infra/skills.py --write and stage the result"
            )
    return errors


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--write", action="store_true", help="refresh the Claude entry points"
    )
    args = parser.parse_args()
    paths = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT, text=True)
    tracked_files = {Path(p) for p in paths.split("\0") if p}
    errors = sync(ROOT, tracked_files, write=args.write)
    if errors:
        raise SystemExit("\n".join(errors))
