"""Choose the PR checks and explain the decision. Run with python3 -m infra.ci_plan."""

import argparse
import json
import os
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path

from infra import game_checks

INDEX = Path("site/src/lib/lean-index.json")
MEDIA = {".svg", ".webp", ".png", ".flac", ".wav", ".woff2"}
WEB = {".astro", ".ts", ".css", ".md", ".mdx"}
DOCS = {Path("README.md"), Path("CONTRIBUTING.md"), Path("site/README.md")}


@dataclass(frozen=True)
class Plan:
    scope: str
    reason: str
    media: bool = True

    @property
    def core(self):
        return self.scope in {"full", "game"}


def area(path):
    if path in DOCS or (
        path.is_relative_to("docs")
        and (path.suffix in MEDIA | {".md"} or path.name == "media.toml")
    ):
        return "docs"
    if (
        path.parts[:2]
        in {("site", "src"), ("site", "tests"), ("site", "public"), ("site", "scripts")}
        and path.suffix in WEB | MEDIA
    ) or path == Path("site/media.toml"):
        return "site"
    if path == INDEX:
        return "index"
    if (
        len(path.parts) >= 5
        and path.parts[0] == "Lemurs"
        and path.parts[2] == "Games"
        and (
            path.suffix in WEB | MEDIA | {".lean", ".rs", ".csv", ".json"}
            or path.name == "media.toml"
        )
    ):
        return "game"
    return "shared"


def plan(root, event, base, *, website=False):
    """Only open and queued PRs with a complete, understood diff can shed work."""
    if event not in {"pull_request", "merge_group"} or not base:
        return Plan("full", "Main, manual run or missing PR base."), {}
    try:
        changed = game_checks.changes(root, base)
        areas = {area(path) for path in changed}
        media = any(p.suffix in MEDIA or p.name == "media.toml" for p in changed)
        if areas == {"docs"}:
            return Plan("docs", "Only documentation changed.", media), changed
        # Website jobs always run the whole site unless this was documentation only.
        if website or areas <= {"site", "docs"}:
            return Plan("site", "Website or documentation edits.", media), changed
        if "game" in areas and areas <= {"game", "index"}:
            # The stricter selector checks the whole Git diff, project ownership,
            # Lean imports and every Cargo workspace, including benchmark workers.
            owners = {
                p.parent: str(p.parent)
                for p in game_checks.tracked_manifests(root)
                if p.name == "game.toml"
            }
            selected, reason = game_checks.isolated_game(root, base, owners)
            if selected is not None:
                return Plan("game", "One isolated game.", media), changed
            return Plan("full", f"Game isolation unavailable ({reason})."), changed
        return Plan(
            "full", "Shared code, generated files, integration or mixed changes."
        ), changed
    except (OSError, ValueError, subprocess.CalledProcessError):
        return Plan("full", "The PR diff could not be verified."), {}


def feedback(changed, body):
    """Only report fixed messages. PR text and filenames are untrusted."""
    sections = re.findall(
        r"^## (Overview|Results|Approach|Details)\s*$", body, re.MULTILINE
    )
    if sections != ["Overview", "Results", "Approach", "Details"]:
        yield "Use Overview, Results, Approach and Details once each, in that order."
    elif not re.search(r"^## Overview\s+\*\*TL;DR\*\*\s+\S", body, re.MULTILINE):
        yield "Start Overview with a one-sentence TL;DR."
    names = {p.name for p in changed}
    if names & {"platforms.toml", "platform.toml", "CODEOWNERS"}:
        yield "Check who can approve the new paths and whether existing game URLs still resolve."
    if names & {"game.toml", "cartridge.json", "runs.json"}:
        yield "Compare the cartridge, clock, finish and rule version with the previous leader."
    if "runs.json" in names:
        yield "Review the fresh replay receipt and credit the input author. CI checks the ledger without a commercial ROM."
    if any(
        path.suffix == ".lean" and path.parts[0] in {"Lemurs", "benchmarks"}
        for path in changed
    ):
        yield "Check the theorem assumptions and the new Lean source links."
    if any(p.suffix in {".astro", ".css"} for p in changed) and not re.search(
        r"!\[|<img\s", body
    ):
        yield "For visible changes, show the desktop and phone result or link a reproducible example."


def summary(choice, changed, notes):
    def answer(enabled):
        return "Run" if enabled else "Skip"

    return "\n".join(
        [
            "## PR checks",
            "",
            f"{choice.reason} {len(changed)} changed paths."
            if changed
            else choice.reason,
            "",
            "| Check | Plan |",
            "| --- | --- |",
            "| Repository rules and game records | Run |",
            f"| Media credits and pixels | {answer(choice.media)} |",
            f"| Website build and browser tests | {answer(choice.scope != 'docs')} |",
            f"| Models, proofs and Rust tests | {answer(choice.core)} |",
            f"| Platform diagnostics and benchmarks | {answer(choice.scope == 'full')} |",
            "",
            *[f"- {note}" for note in notes],
            "",
        ]
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", help="commit to compare against HEAD")
    parser.add_argument(
        "--website",
        action="store_true",
        help="decide only whether the website build is needed",
    )
    args = parser.parse_args()
    event = os.getenv("GITHUB_EVENT_NAME")
    if not event and args.base:
        event = "pull_request"
    choice, changed = plan(game_checks.ROOT, event, args.base, website=args.website)
    if output := os.getenv("GITHUB_OUTPUT"):
        with open(output, "a", encoding="utf-8") as f:
            print(f"scope={choice.scope}", file=f)
            print(f"full={str(choice.scope == 'full').lower()}", file=f)
            print(f"core={str(choice.core).lower()}", file=f)
            print(f"media={str(choice.media).lower()}", file=f)
    if args.website:
        print(f"Website build: {'skip' if choice.scope == 'docs' else 'run'}")
        return
    notes = []
    if event == "pull_request" and (payload := os.getenv("GITHUB_EVENT_PATH")):
        body = json.loads(Path(payload).read_text())["pull_request"]["body"] or ""
        notes = list(feedback(changed, body))
        for note in notes:
            print(f"::notice title=Lemurs review::{note}")
    report = summary(choice, changed, notes)
    print(report)
    if step := os.getenv("GITHUB_STEP_SUMMARY"):
        with open(step, "a", encoding="utf-8") as f:
            print(report, file=f)


if __name__ == "__main__":
    main()
