import gzip
import hashlib
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from infra import benchmark_history as archive
from infra import benchmarks


def record():
    def run(label, number):
        return {
            "label": label,
            "revision": str(number) * 40,
            "dirty": False,
            "samples": [dict.fromkeys(benchmarks.CASES, n + number) for n in range(33)],
        }

    return {
        "schema": 2,
        "workload": benchmarks.SUITE,
        "unit": "ns",
        "cases": benchmarks.CASES,
        "samples_per_invocation": 11,
        "rounds": 3,
        "warmups_per_invocation": 2,
        "fingerprint": "a" * 64,
        "measured_at": "2027-01-01T12:00:00+00:00",
        "environment": {
            "system": "Linux",
            "machine": "x86_64",
            "python": "3.12",
            "runner": "ubuntu24",
            "run_id": "123",
            "private_notes": "discard this",
        },
        "toolchains": dict.fromkeys(("lean", "rust", "cargo"), "test"),
        "clock": {"lean": "IO.monoNanosNow", "rust": "Instant"},
        "build": {"lean": "lake build", "rust": "cargo build --release --locked"},
        "runs": [run("Head", 2), run("Baseline", 1)],
    }


class HistoryExportTests(unittest.TestCase):
    def test_raw_and_compressed_input_preserve_trial_order_and_strip_unknown_metadata(
        self,
    ):
        data = record()
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "raw.json"
            source.write_text(json.dumps(data))
            zipped = source.with_name("2" * 40 + ".json.gz")
            zipped.write_bytes(gzip.compress(source.read_bytes()))
            row = archive.local(source)
            self.assertEqual(row, archive.local(zipped))
        self.assertIsNone(row["run_id"])
        self.assertIsNone(row["asset"])
        self.assertEqual(row["runner"], "local")
        self.assertNotIn("discard this", archive.encode([row]))
        self.assertEqual(len(row["measurements"]), 7)
        self.assertEqual(row["measurements"][0]["values"], list(range(2, 35)))
        self.assertEqual(row["measurements"][0]["baseline"], list(range(1, 34)))
        with self.assertRaisesRegex(ValueError, "distinct"):
            archive.encode([row, row])

    def test_a_renamed_engine_keeps_one_series(self):
        def engine(name, digest):
            trial = {
                "name": name,
                "elapsed_ns": 7,
                "video_format": "RGBA8888",
                "warmup": 24,
            }
            return {
                "name": name,
                "sha256": digest * 64,
                "mode": "rgb",
                "status": "measured",
                "samples": [trial] * 3,
            }

        # Both Rust engines and TetaNES share one executable. One of them had
        # another name when the archive recorded it.
        shared = [benchmarks.NESEMU_BASELINE, "Lemurs native", "An earlier name"]
        report = {
            "schema": 2,
            "workload": "ntsc-audio-v1",
            "cpu": "test",
            "frames": 60,
            "rom_sha256": "c" * 64,
            "engines": [engine(name, "a") for name in shared] + [engine("Other", "b")],
        }
        data = {**record(), "nesemu": report}
        checked = {
            k: data[k]
            for k in ("environment", "measured_at", "toolchains", "fingerprint")
        }
        with patch.object(benchmarks, "history_record", return_value=checked):
            row = archive.project(data)
        names = {m["engine"] for m in row["measurements"] if m["mode"] == "rgb"}
        today = benchmarks.NESEMU_ACCELERATORS | {benchmarks.NESEMU_BASELINE, "Other"}
        self.assertEqual(names, today)
        # The record itself stays as it was measured.
        self.assertEqual(report["engines"][2]["name"], "An earlier name")

    def test_unsupported_and_incomplete_records_are_rejected(self):
        for bad in [
            {"samples_per_invocation": 8},
            {"clock": {"lean": "x", "rust": "y"}},
        ]:
            with self.assertRaises(ValueError):
                archive.project({**record(), **bad})
        data = record()
        data["runs"][0]["dirty"] = True
        with self.assertRaisesRegex(ValueError, "dirty"):
            archive.project(data)
        data = record()
        data["toolchains"]["lean"] = "/private/somewhere"
        with self.assertRaisesRegex(ValueError, "public metadata"):
            archive.project(data)
        data = record()
        data["runs"][0]["samples"][0]["frame_ns"] = 2**53
        with self.assertRaisesRegex(ValueError, "exact browser"):
            archive.project(data)
        with (
            patch.object(archive, "LIMIT", 8),
            self.assertRaisesRegex(ValueError, "exceeds"),
        ):
            archive.decode(gzip.compress(b"a" * 9), True)

    def test_refresh_chooses_the_first_nonempty_verified_asset(self):
        content = gzip.compress(json.dumps(record()).encode())
        sha = "2" * 40
        name = sha + ".json.gz"
        good = {
            "name": name,
            "id": 1,
            "size": len(content),
            "state": "uploaded",
            "digest": "sha256:" + hashlib.sha256(content).hexdigest(),
        }
        recovery = {**good, "id": 2, "name": sha + "-33-1.json.gz"}
        assets = [recovery, {**good, "size": 0, "id": 0}, good]
        api = json.dumps(
            [{"tag_name": "benchmark-history-1", "assets": assets}]
        ).encode()
        with (
            patch.object(archive, "github", side_effect=[api, content]) as request,
            patch.object(
                archive.subprocess,
                "run",
                return_value=subprocess.CompletedProcess(
                    [], 0, stdout=sha + " Example (#10)\n"
                ),
            ),
        ):
            rows = archive.refresh({"runs": []})
            self.assertEqual(rows[0]["run_id"], "123")
            self.assertEqual(rows[0]["asset"], "benchmark-history-1/" + name)
            self.assertEqual(rows[0]["title"], "Example (#10)")
            self.assertTrue(request.call_args.args[0].endswith(name))
        with (
            patch.object(archive, "github", side_effect=[api, content[::-1]]),
            self.assertRaisesRegex(ValueError, "digest"),
        ):
            archive.refresh({"runs": []})
        with patch.object(archive, "github", side_effect=[api]) as request:
            self.assertEqual(archive.refresh({"runs": rows}), rows)
            self.assertEqual(request.call_count, 1)

    def test_refresh_in_a_shallow_clone_takes_commit_titles_from_github(self):
        content = gzip.compress(json.dumps(record()).encode())
        sha = "2" * 40
        asset = {
            "name": sha + ".json.gz",
            "id": 1,
            "size": len(content),
            "state": "uploaded",
            "digest": "sha256:" + hashlib.sha256(content).hexdigest(),
        }
        api = json.dumps(
            [{"tag_name": "benchmark-history-1", "assets": [asset]}]
        ).encode()

        def commits(message):
            return json.dumps([{"sha": sha, "commit": {"message": message}}]).encode()

        # Cloudflare clones only the commit it builds.
        shallow = subprocess.CompletedProcess([], 0, stdout="3" * 40 + " Newest\n")
        for answer, title in (
            (commits("Example (#10)\n\nMore text"), "Example (#10)"),
            (commits("See .local/notes"), None),
            (b"[]", None),
            (b"<html>", None),
            (b'{"message": "rate limit"}', None),
            (OSError("offline"), None),
        ):
            with (
                self.subTest(answer=answer),
                patch.object(
                    archive, "github", side_effect=[api, content, answer]
                ) as request,
                patch.object(archive.subprocess, "run", return_value=shallow),
            ):
                rows = archive.refresh({"runs": []})
                self.assertEqual([row["title"] for row in rows], [title])
                self.assertEqual(rows[0]["revision"], sha)
                self.assertEqual(request.call_count, 3)
