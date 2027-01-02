#!/usr/bin/env python3
"""Project the already-validated CI format into portable, anonymous trial data."""

import argparse
import gzip
import hashlib
import json
import re
import subprocess
import sys
import time
import zlib
from datetime import datetime
from io import BytesIO
from pathlib import Path
from urllib.request import Request, urlopen

# Keep the full correctness checks (including missing trials and audio) in one place.
if __package__:
    from . import benchmarks
else:
    import benchmarks


REPO = "alkemdotdev/lemurs"
ROOT = Path(__file__).resolve().parents[1]
SNAPSHOT = ROOT / "site/src/lib/benchmark-history.json"
LIMIT = benchmarks.MAX_HISTORY_BYTES
MAX_RUNS = 128
LABELS = {
    "scroll": "Scrolling with 64 sprites",
    "background": "Scrolling background",
    "sprites": "64 moving sprites",
    "cpu": "CPU memory loop",
    "dma": "Four sprite transfers",
    "palette": "Changing the color palette",
    "audio": "Four active sound channels",
    "headless": "Scrolling without a picture",
}
ASSET = re.compile(r"([0-9a-f]{40})(?:-\d+-\d+)?\.json\.gz")


def public_text(value):
    """Do not emit local paths, control characters, arbitrary commands or URLs."""
    if (
        not isinstance(value, str)
        or value.strip() != value
        or not 0 < len(value) <= 256
        or not value.isprintable()
        or any(c in value for c in "/\\")
    ):
        raise ValueError("invalid public metadata")
    return value


def project(data, *, asset=None, title=None):
    revision = data["runs"][0]["revision"]
    name = asset.split("/")[-1] if asset else f"{revision}.json.gz"
    # The common validator resolves old engine names. Export the original
    # names from data so a renamed engine stays in its measured series.
    checked = benchmarks.history_record(data, name)
    if data["clock"] != {"lean": "IO.monoNanosNow", "rust": "Instant"} or data[
        "build"
    ] != {"lean": "lake build", "rust": "cargo build --release --locked"}:
        raise ValueError("unsupported clock or compilation settings")
    env = checked["environment"]
    if env.get("cpu_count") is not None and (
        type(env["cpu_count"]) is not int or not 0 < env["cpu_count"] < 2**32
    ):
        raise ValueError("invalid logical CPU count")
    samples = data["runs"]
    rows = []
    for key, label in benchmarks.CASES.items():
        trials = [[s[key] for s in run["samples"]] for run in samples]
        rows.append(
            {
                "workload": key,
                "label": label,
                "engine": "Rust" if key in benchmarks.RUST else "Lean",
                "mode": "micro",
                "frames": None,
                "rom_sha256": None,
                "video_format": None,
                "warmup": None,
                "values": trials[0],
                "baseline": trials[1] if len(trials) == 2 else None,
            }
        )
    reports = data.get("nesemu_cases", {})
    if "nesemu" in data:
        report = data["nesemu"]
        reports = {report["workload"][5:-3]: report}
    cpu = None
    for key, report in sorted(reports.items()):
        cpu = public_text(report["cpu"])
        for entry in report["engines"]:
            if entry.get("status", "measured") != "measured":
                continue
            trials = entry["samples"]
            # Legacy reports describe one mode per engine; the validator
            # already verified its output. Never infer speed for a missing cell.
            mode = entry.get("mode")
            if report["schema"] == 1:
                mode = "av" if entry["kind"] == "libretro" else "raw"
                if key == "headless":
                    mode = "state"
            rows.append(
                {
                    "workload": report["workload"],
                    "label": LABELS[key],
                    "engine": public_text(entry["name"]),
                    "mode": mode,
                    "frames": report["frames"],
                    "rom_sha256": report["rom_sha256"],
                    "video_format": trials[0]["video_format"],
                    "warmup": trials[0]["warmup"],
                    "values": [s["elapsed_ns"] for s in trials],
                    "baseline": None,
                }
            )
    if any(n >= 2**53 for row in rows for n in row["values"] + (row["baseline"] or [])):
        raise ValueError("trial exceeds exact browser integer range")
    if len(samples) == 2 and samples[1]["revision"] == revision:
        raise ValueError("baseline must identify another commit")
    run_id = env.get("run_id") if asset else None
    if run_id is not None and not re.fullmatch("[0-9]{1,20}", run_id):
        raise ValueError("invalid workflow run ID")
    return {
        "revision": revision,
        "title": title,
        "measured_at": checked["measured_at"],
        "run_id": run_id,
        "asset": asset,
        "cpu": cpu,
        "cpu_count": env.get("cpu_count"),
        "runner": public_text(env["runner"]) if asset else "local",
        "machine": public_text(env["machine"]),
        "system": public_text(env["system"]),
        "image_version": public_text(env["image_version"])
        if asset and env.get("image_version")
        else None,
        "toolchains": {
            k: public_text(checked["toolchains"][k]) for k in ("lean", "rust", "cargo")
        },
        "fingerprint": checked["fingerprint"],
        "base": samples[1]["revision"] if len(samples) == 2 else None,
        "measurements": rows,
    }


def decode(content, compressed=False):
    if compressed:
        with gzip.GzipFile(fileobj=BytesIO(content)) as zipped:
            content = zipped.read(LIMIT + 1)
    if len(content) > LIMIT:
        raise ValueError("record exceeds 8MB")
    return json.loads(content)


def local(path):
    with path.open("rb") as stream:
        content = stream.read(LIMIT + 1)
    if len(content) > LIMIT:
        raise ValueError("record exceeds 8MB")
    raw = decode(content, path.suffix == ".gz")
    if (match := ASSET.fullmatch(path.name)) and match[1] != raw["runs"][0]["revision"]:
        raise ValueError("filename does not match measured revision")
    return project(raw)


def github(url, deadline):
    # Only fixed public repository URLs are requested. No GitHub token is needed.
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        raise TimeoutError("refresh budget elapsed")
    request = Request(url, headers={"User-Agent": "Lemurs-benchmark-history"})
    with urlopen(request, timeout=min(remaining, 5)) as response:
        body = response.read(LIMIT + 1)
    if len(body) > LIMIT:
        raise ValueError("oversized release response")
    return body


def public_title(subject):
    """Leave out a commit subject that could not appear on the public page."""
    if (
        not subject
        or not subject.isprintable()
        or len(subject) > 256
        or re.search(r"(/Users/|/home/|\\|[.]local/)", subject)
    ):
        return None
    return subject


def add_titles(runs, deadline):
    """Ask GitHub for the subjects that a shallow clone does not know."""
    missing = [run for run in runs if not run["title"]]
    if not missing:
        return
    url = f"https://api.github.com/repos/{REPO}/commits?sha=main&per_page=100"
    try:
        subjects = {
            commit["sha"]: commit["commit"]["message"].partition("\n")[0]
            for commit in json.loads(github(url, deadline))
        }
    except (OSError, ValueError, KeyError, TypeError):
        print("Commit titles unavailable. Showing revisions.", file=sys.stderr)
        return
    for run in missing:
        run["title"] = public_title(subjects.get(run["revision"]))


def refresh(snapshot, seconds=15):
    """Add recent main results without re-downloading already verified assets."""
    deadline = time.monotonic() + seconds
    index = {run["revision"]: run for run in snapshot["runs"]}
    releases = json.loads(
        github(f"https://api.github.com/repos/{REPO}/releases?per_page=100", deadline)
    )
    titles = subprocess.run(
        ["git", "log", "--first-parent", "-n", str(MAX_RUNS), "--format=%H %s"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    subjects = dict(line.split(" ", 1) for line in titles.splitlines() if " " in line)
    candidates = {}
    for release in releases:
        tag = release["tag_name"]
        if not re.fullmatch("benchmark-history-[1-9][0-9]*", tag):
            continue
        for asset in release["assets"]:
            match = ASSET.fullmatch(asset["name"])
            if (
                not match
                or asset["state"] != "uploaded"
                or not 0 < asset["size"] <= LIMIT
            ):
                continue
            sha = match[1]
            # Use the first nonempty asset. Reruns can leave a recovery file.
            if sha not in candidates or asset["id"] < candidates[sha][1]["id"]:
                candidates[sha] = tag, asset
    if not candidates:
        raise ValueError("no published benchmark archives")
    changed = False
    for sha in sorted(
        candidates, key=lambda sha: candidates[sha][1]["id"], reverse=True
    )[:MAX_RUNS]:
        if sha in index:
            continue
        if changed and time.monotonic() + 1 >= deadline:
            print(
                "Showing the latest verified additions. Some older captures may be missing.",
                file=sys.stderr,
            )
            break
        tag, item = candidates[sha]
        asset = f"{tag}/{item['name']}"
        content = github(
            f"https://github.com/{REPO}/releases/download/{asset}", deadline
        )
        if (
            len(content) != item["size"]
            or item["digest"] != "sha256:" + hashlib.sha256(content).hexdigest()
        ):
            raise ValueError("release digest mismatch")
        title = public_title(subjects.get(sha))
        index[sha] = project(decode(content, True), asset=asset, title=title)
        changed = True
    add_titles(index.values(), deadline)
    return sorted(
        index.values(), key=lambda r: datetime.fromisoformat(r["measured_at"])
    )[-MAX_RUNS:]


def encode(rows):
    if not 0 < len(rows) <= MAX_RUNS or len({r["revision"] for r in rows}) != len(rows):
        raise ValueError("expected 1–128 distinct revisions")
    rows = sorted(rows, key=lambda r: datetime.fromisoformat(r["measured_at"]))
    body = (
        '{"schema":1,"runs":[\n'
        + ",\n".join(
            json.dumps(row, ensure_ascii=False, separators=(",", ":")) for row in rows
        )
        + "\n]}\n"
    )
    if len(body.encode()) > LIMIT:
        raise ValueError("export exceeds 8MB; choose fewer runs")
    return body


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--refresh",
        action="store_true",
        help="update bundled measurements with public release assets",
    )
    parser.add_argument(
        "--seconds", type=int, default=15, help="network refresh budget"
    )
    parser.add_argument(
        "paths", type=Path, nargs="*", help="clean raw.json or archived *.json.gz files"
    )
    options = parser.parse_args()
    if bool(options.paths) == options.refresh:
        parser.error("choose --refresh or input files")
    try:
        if options.refresh:
            rows = refresh(json.loads(SNAPSHOT.read_bytes()), options.seconds)
        else:
            if len(options.paths) > MAX_RUNS:
                parser.error("import at most 128 runs at once")
            rows = [local(path) for path in options.paths]
        sys.stdout.write(encode(rows))
    except (
        KeyError,
        TypeError,
        AttributeError,
        ValueError,
        IndexError,
        OSError,
        subprocess.SubprocessError,
        EOFError,
        zlib.error,
    ) as error:
        parser.error(f"could not validate benchmark history ({type(error).__name__})")


if __name__ == "__main__":
    main()
