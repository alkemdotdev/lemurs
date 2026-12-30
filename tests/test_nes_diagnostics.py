import hashlib
import io
import json
import subprocess
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from infra import nes_diagnostics as suite

NAME = "apu_reset/4017_written.nes"
PASS = b"PASS apu_reset/4017_written.nes 63f resets=2 code=$00\n"


def verdict(output=PASS, returncode=0, stderr=b""):
    result = subprocess.CompletedProcess([], returncode, output, stderr)
    return suite.classify(NAME, 63, result)


class DiagnosticsTest(unittest.TestCase):
    def test_fetch_accepts_only_the_pinned_image_at_a_safe_path(self):
        image = b"synthetic"
        sha = hashlib.sha256(image).hexdigest()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with patch.object(suite, "urlopen", return_value=io.BytesIO(image)) as get:
                with self.assertRaises(ValueError):
                    suite.download(root, (sha, "../other.nes"))
                get.assert_not_called()
                suite.download(root, (sha, NAME))
                self.assertIn(suite.REVISION, get.call_args.args[0])
            self.assertEqual((root / NAME).read_bytes(), image)
            for data in [b"oops", bytes(49169)]:
                with (
                    patch.object(suite, "urlopen", return_value=io.BytesIO(data)),
                    self.assertRaises(ValueError),
                ):
                    suite.download(root, (sha, "other.nes"))
                self.assertFalse((root / "other.nes").exists())

    def test_pins_and_profile(self):
        entries = suite.cases()
        self.assertEqual(len(entries), 68)
        self.assertEqual(len({name for sha, name in entries}), 68)
        self.assertEqual(
            verdict(), {"status": "pass", "frames": 63, "resets": 2, "code": 0}
        )

    def test_rejects_spoofed_truncated_missing_or_impossible_results(self):
        for output in (
            b"",
            PASS[:-1],
            PASS[:-4],
            PASS + PASS,
            b"log\n" + PASS,
            PASS.replace(b"written", b"timing"),
            PASS.replace(b"$00", b"$02"),
            PASS.replace(b"$00", b"$00 extra"),
            PASS.replace(b"resets=2", b"resets=1"),
            PASS.replace(b"63f", b"1f"),
            PASS.replace(b"63f", b"64f"),
        ):
            with self.subTest(output=output):
                self.assertEqual(verdict(output)["status"], "invalid-result")
        self.assertEqual(verdict(stderr=b"warning")["status"], "invalid-result")
        self.assertEqual(verdict(returncode=1)["status"], "invalid-result")
        self.assertEqual(verdict(returncode=-9)["status"], "command-failed")

    def test_diagnostic_failure_and_frame_limit(self):
        failure = PASS.replace(b"PASS", b"FAIL").replace(b"$00", b'$04 "Failed"')
        self.assertEqual(
            verdict(failure, 1),
            {"status": "diagnostic-failed", "frames": 63, "resets": 2, "code": 4},
        )
        timeout = f'FAIL {NAME} timeout 63f resets=2 running status=$80 "Passed"\n'
        self.assertEqual(verdict(timeout.encode(), 1)["status"], "frame-timeout")

    def test_distinguish_process_timeout_and_command_failure(self):
        args = SimpleNamespace(root="private", timeout=10, max_frames=63, group="suite")
        for error, status in (
            (subprocess.TimeoutExpired("private", 10), "process-timeout"),
            (OSError("private"), "command-failed"),
        ):
            with patch.object(suite.subprocess, "run", side_effect=error):
                row = suite.run_one("unused", args, ("sha", NAME))
            self.assertEqual(row, {"rom": NAME, "rom_sha256": "sha", "status": status})

    def test_batch_keeps_missing_case_and_protects_paths(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            exe = root / ".lake/build/bin/nes-test"
            exe.parent.mkdir(parents=True)
            exe.write_text(
                '#!/bin/sh\nif [ "$2" = "ok.nes" ]; then echo "PASS $2 9f resets=0 code=\\$00"; fi\n'
            )
            report = root / "results.json"
            args = ["batch", str(root), "--report", str(report)]
            original = subprocess.run

            def skip_build(cmd, **kw):
                return None if cmd[0] == "lake" else original(cmd, **kw)

            with (
                patch.object(
                    suite, "cases", return_value=[("a", "missing.nes"), ("b", "ok.nes")]
                ),
                patch.object(suite, "ROOT", root),
                patch.object(
                    suite.subprocess, "check_output", side_effect=[b"a" * 40, b""]
                ),
                patch.object(suite.sys, "argv", args),
                patch.object(suite.subprocess, "run", side_effect=skip_build),
                redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(suite.main(), 1)
            self.assertNotIn(directory, report.read_text())
            data = json.loads(report.read_text())
            self.assertEqual((data["passed"], data["failed"]), (1, 1))
            self.assertEqual(
                data["cases"][1]["stdout"], "PASS ok.nes 9f resets=0 code=$00\n"
            )
            self.assertNotIn("stdout", data["cases"][0])
            self.assertEqual(
                [row["status"] for row in data["cases"]], ["invalid-result", "pass"]
            )

    def test_sprite_groups_order_and_blocking(self):
        groups = suite.series(suite.cases("sprites"), "sprites")
        self.assertEqual([len(group) for group in groups], [11, 5])
        for entries in groups:
            self.assertEqual(
                [int(name.split("/")[1].split(".")[0]) for _, name in entries],
                list(range(1, len(entries) + 1)),
            )
        with patch.object(
            suite, "run_one", side_effect=[{"status": "pass"}, {"status": "run-error"}]
        ) as run:
            results = suite.run_series(None, None, groups[1])
        self.assertEqual(run.call_count, 2)
        self.assertEqual(
            [row["status"] for row in results],
            ["pass", "run-error", "blocked", "blocked", "blocked"],
        )

    def test_sprite_verdict_requires_complete_pixel_count(self):
        name = "sprite_hit_tests_2005.10.05/01.basics.nes"
        line = f"PASS {name} 34f code=$01 PASSED 384 pixels checked\n".encode()
        success = subprocess.CompletedProcess([], 0, line, b"")
        self.assertEqual(suite.classify(name, 34, success, "sprites")["status"], "pass")
        self.assertEqual(suite.classify(name, 34, success)["status"], "invalid-result")
        bad = subprocess.CompletedProcess([], 0, line.replace(b"384", b"383"), b"")
        self.assertEqual(
            suite.classify(name, 34, bad, "sprites")["status"], "invalid-result"
        )
