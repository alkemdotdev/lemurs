"""Find an earlier run that passed on exactly these files. Run with python3 -m infra.ci_reuse.

A stacked PR that moves onto main and a PR that enters the merge queue often hold
the same files as a run that has just passed. A passing run leaves an empty artifact
named after the tree of its files and the tree of its base. Both have to match, since
some checks compare the two. Any doubt means a full run. Main never reuses a result.
"""

import argparse
import json
import os
import subprocess
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EVENTS = {"pull_request", "merge_group"}
API = "https://api.github.com"


def name(workflow, base, root=ROOT):
    """The artifact for the files in HEAD on top of a base commit."""
    trees = [
        subprocess.check_output(
            ["git", "rev-parse", "--verify", f"{commit}^{{tree}}"],
            cwd=root,
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        for commit in ("HEAD", base)
    ]
    return "-".join(["passed", workflow, *trees])


def get(path, token):
    request = urllib.request.Request(
        f"{API}{path}",
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {token}",
        },
    )
    with urllib.request.urlopen(request, timeout=20) as response:
        return json.load(response)


def proves(artifact, run, wanted, workflow):
    """Trust only a successful run of this workflow on a branch of this repository.

    A fork can upload any artifact, so its runs prove nothing here."""
    source = artifact.get("workflow_run") or {}
    own = source.get("repository_id")
    return (
        artifact.get("name") == wanted
        and artifact.get("expired") is False
        and own is not None
        and source.get("head_repository_id") == own
        and run.get("id") == source.get("id")
        and run.get("path") == f".github/workflows/{workflow}.yml"
        and run.get("event") in EVENTS
        and run.get("conclusion") == "success"
    )


def earlier(wanted, workflow, repository, token, fetch=get):
    """The address of a run that proves these files, or nothing."""
    query = urllib.parse.urlencode({"name": wanted, "per_page": 20})
    found = fetch(f"/repos/{repository}/actions/artifacts?{query}", token)
    for artifact in found["artifacts"]:
        number = (artifact.get("workflow_run") or {}).get("id")
        if number is None:
            continue
        run = fetch(f"/repos/{repository}/actions/runs/{int(number)}", token)
        if proves(artifact, run, wanted, workflow):
            return run["html_url"]
    return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workflow", choices=["check", "site"])
    parser.add_argument("--base", default="", help="commit that the change builds on")
    args = parser.parse_args()
    wanted = run = None
    if os.getenv("GITHUB_EVENT_NAME") in EVENTS:
        try:
            wanted = name(args.workflow, args.base)
            run = earlier(
                wanted,
                args.workflow,
                os.environ["GITHUB_REPOSITORY"],
                os.environ["GITHUB_TOKEN"],
            )
        except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
            print(f"No earlier result: {type(error).__name__}")
    message = f"These files passed in {run}." if run else "These files are new."
    print(message)
    if output := os.getenv("GITHUB_OUTPUT"):
        with open(output, "a", encoding="utf-8") as f:
            print(f"artifact={wanted or ''}", file=f)
            print(f"reused={str(run is not None).lower()}", file=f)
    if run and (step := os.getenv("GITHUB_STEP_SUMMARY")):
        with open(step, "a", encoding="utf-8") as f:
            print(f"## Same files, same result\n\n{message}", file=f)


if __name__ == "__main__":
    main()
