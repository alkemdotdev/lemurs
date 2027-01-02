#!/usr/bin/env python3
"""Compare GitHub with the public policy. Only --apply writes to GitHub."""

import argparse
import json
import os
import subprocess

REPO = "alkemdotdev/lemurs"
REPO_ID = 1517537333
OWNER_ID = 10441207  # @cadebrown
ACTIONS_ID = 15368  # github-actions
SETTINGS = {
    "allow_squash_merge": True,
    "allow_merge_commit": False,
    "allow_rebase_merge": False,
    "squash_merge_commit_title": "PR_TITLE",
    "squash_merge_commit_message": "PR_BODY",
}
PERMISSIONS = {
    "default_workflow_permissions": "read",
    "can_approve_pull_request_reviews": False,
}


def policy(name, rules, bypass=None):
    return {
        "name": name,
        "target": "branch",
        "enforcement": "active",
        "conditions": {"ref_name": {"include": ["refs/heads/main"], "exclude": []}},
        "bypass_actors": bypass or [],
        "rules": rules,
    }


HISTORY = policy(
    "Main history",
    [
        {"type": "deletion"},
        {"type": "non_fast_forward"},
        {"type": "required_linear_history"},
    ],
)
REVIEW = policy(
    "Maintainer review",
    [
        {
            "type": "pull_request",
            "parameters": {
                "allowed_merge_methods": ["squash"],
                "required_approving_review_count": 1,
                "require_code_owner_review": True,
                "dismiss_stale_reviews_on_push": True,
                "require_last_push_approval": False,
                "required_review_thread_resolution": True,
            },
        },
    ],
    [{"actor_type": "User", "actor_id": OWNER_ID, "bypass_mode": "pull_request"}],
)
CI = policy(
    "Required checks",
    [
        {
            "type": "required_status_checks",
            "parameters": {
                # The queue tests every PR on the newest main, so nobody has to
                # update a branch by hand.
                "strict_required_status_checks_policy": False,
                "required_status_checks": [
                    {"context": "check", "integration_id": ACTIONS_ID},
                    {"context": "site", "integration_id": ACTIONS_ID},
                ],
            },
        },
    ],
)

QUEUE = policy(
    "Merge queue",
    [
        {
            "type": "merge_queue",
            "parameters": {
                "merge_method": "SQUASH",
                # Every PR in a group has to pass on top of those ahead of it.
                "grouping_strategy": "ALLGREEN",
                # GitHub gives us a limited number of jobs at once.
                "max_entries_to_build": 2,
                "min_entries_to_merge": 1,
                "max_entries_to_merge": 5,
                "min_entries_to_merge_wait_minutes": 0,
                "check_response_timeout_minutes": 60,
            },
        },
    ],
)


def api(path="", method="GET", data=None):
    command = ["gh", "api", "--method", method, f"repos/{REPO}{path}"]
    if data is not None:
        command.extend(["--input", "-"])
    env = os.environ.copy()
    env.pop("CLICOLOR_FORCE", None)
    response = subprocess.run(
        command,
        input=json.dumps(data) if data is not None else None,
        stdout=subprocess.PIPE,
        text=True,
        env=env,
        check=True,
    )
    return json.loads(response.stdout) if response.stdout else None


def matches(actual, expected):
    """Ignore server-generated object fields. Require exactly the listed rules and actors."""
    if isinstance(expected, dict):
        return isinstance(actual, dict) and all(
            matches(actual.get(key), value) for key, value in expected.items()
        )
    if isinstance(expected, list):
        if not isinstance(actual, list) or len(actual) != len(expected):
            return False
        remaining = actual.copy()
        for value in expected:
            for index, item in enumerate(remaining):
                if matches(item, value):
                    remaining.pop(index)
                    break
            else:
                return False
        return True
    return actual == expected


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="update managed settings")
    apply = parser.parse_args().apply
    repo = api()
    if (repo["id"], repo["visibility"], repo["default_branch"]) != (
        REPO_ID,
        "public",
        "main",
    ):
        raise SystemExit(
            "Check the repository identity, visibility and default branch."
        )
    if not repo["permissions"]["admin"]:
        raise SystemExit("Checking all bypass permissions requires a repository admin.")

    current = api("/rulesets?includes_parents=false&per_page=100")
    entries = [
        ("Merge options", "", SETTINGS, "PATCH"),
        ("Workflow permissions", "/actions/permissions/workflow", PERMISSIONS, "PUT"),
    ]
    for spec in (HISTORY, REVIEW, CI, QUEUE):
        ids = [row["id"] for row in current if row["name"] == spec["name"]]
        if len(ids) > 1:
            raise SystemExit(f"Ambiguous ruleset: {spec['name']}")
        path = f"/rulesets/{ids[0]}" if ids else "/rulesets"
        entries.append((spec["name"], path, spec, "PUT" if ids else "POST"))

    failed = False
    for name, path, expected, method in entries:
        actual = api(path) if method != "POST" else None
        if apply and not matches(actual, expected):
            result = api(path, method, expected)
            if method == "POST":
                path += f"/{result['id']}"
            actual = api(path)
        ok = matches(actual, expected)
        print(name, "OK" if ok else "differs")
        failed |= not ok
    raise SystemExit(int(failed))


if __name__ == "__main__":
    main()
