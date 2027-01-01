import hashlib
import io
import json
import subprocess
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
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

    def test_tetanes_reports_failures_and_timeouts_separately(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            exe = root / "custom-target" / "release" / "examples" / "nes-suites"
            exe.parent.mkdir(parents=True)
            exe.write_text(
                "#!/bin/sh\n"
                'case "$2" in\n'
                '  pass.nes) echo "PASS $2 2f resets=0 code=\\$00"; exit 0;;\n'
                '  fail.nes) echo "FAIL $2 2f resets=0 code=\\$02 Failed";;\n'
                '  timeout.nes) echo "FAIL $2 timeout ${3}f resets=0 no running signature";;\n'
                "esac\nexit 1\n"
            )
            report = root / "results.json"
            artifact = json.dumps(
                {
                    "reason": "compiler-artifact",
                    "target": {"name": "nes-suites", "kind": ["example"]},
                    "executable": str(exe),
                }
            )
            argv = [
                "batch",
                str(root),
                "--engine",
                "tetanes",
                "--report",
                str(report),
                "--max-frames",
                "8",
            ]
            with (
                patch.object(
                    suite,
                    "cases",
                    return_value=[
                        ("a", "pass.nes"),
                        ("b", "fail.nes"),
                        ("c", "timeout.nes"),
                    ],
                ),
                patch.object(suite, "ROOT", root),
                patch.object(
                    suite.subprocess,
                    "check_output",
                    side_effect=[b"a" * 40, b"", artifact.encode()],
                ) as calls,
                patch.object(suite.sys, "argv", argv),
                redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(suite.main(), 1)
            self.assertIn("lemurs-nes-tetanes", calls.call_args.args[0])
            data = json.loads(report.read_text())
            self.assertEqual(data["engine"], "tetanes")
            self.assertEqual(
                data["status_counts"],
                {"pass": 1, "diagnostic-failed": 1, "frame-timeout": 1},
            )
            self.assertEqual(data["status"], "failed")
            self.assertEqual(data["cases"][2]["frames"], 8)
            self.assertNotIn(directory, report.read_text())

    def test_workers_use_the_same_pass_and_reset_rules(self):
        def status(raw):
            result = subprocess.CompletedProcess([], 0, raw, b"")
            return suite.worker_result(NAME, 63, result)["status"]

        self.assertEqual(status(b"63 2 0\ntest\nPassed\n"), "pass")
        self.assertEqual(status(b"63 2 2\nFailed\n"), "diagnostic-failed")
        self.assertEqual(status(b"timeout\n"), "frame-timeout")
        for marker in ("unsupported-mapper", "no-ram", "no-reset"):
            self.assertEqual(status(f"{marker}\n".encode()), marker)
            self.assertEqual(status(f"{marker}\nPassed".encode()), "invalid-result")
        for raw in (
            b"63 2 0\nwrong\x00\nPassed",
            b"63 2 0\n" + b" " * 8188 + b"Passed",
            b"63 1 0\nPassed",
            b"64 2 0\nPassed",
            b"63 2 0\nNot Passed",
            b"63 2 0\n\xff\nPassed",
            b"63 2 0\nwrong\rPassed",
            b"63 2 0\nPassed\nextra",
            b"1 2 0\nPassed",
            b"63 2 128\nPassed",
            b"63 2 0",
        ):
            with self.subTest(raw=raw):
                self.assertEqual(status(raw), "invalid-result")

    def test_bloodnes_rejects_a_changed_image_before_launch(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "a.nes").write_bytes(b"changed")
            args = SimpleNamespace(
                engine="bloodnes", group="suite", root=root, max_frames=10, timeout=1
            )
            with patch.object(suite.subprocess, "run") as run:
                row = suite.run_one("unused", args, ("0" * 64, "a.nes"))
                self.assertEqual(row["status"], "hash-mismatch")
                missing = suite.run_one("unused", args, ("0" * 64, "missing.nes"))
                self.assertEqual(missing["status"], "input-error")
                run.assert_not_called()

    def test_no_fallback_to_lean_for_missing_core(self):
        with (
            patch.object(
                suite.sys,
                "argv",
                ["batch", "--fetch", "--group", "sprites", "--engine", "mesen"],
            ),
            patch.object(suite, "build") as build,
            redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as exit_code,
        ):
            suite.main()
        self.assertEqual(exit_code.exception.code, 2)
        build.assert_not_called()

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

    def test_libretro_uses_the_private_report_even_if_the_core_prints_a_pass(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            image = root / NAME
            image.parent.mkdir()
            image.write_bytes(b"synthetic")
            sha = hashlib.sha256(image.read_bytes()).hexdigest()
            args = SimpleNamespace(
                engine="mesen",
                core="library",
                group="suite",
                root=root,
                max_frames=63,
                timeout=1,
            )

            def fake(cmd, **kw):
                self.assertEqual(
                    cmd[:5], ["tool", "--engine", "mesen", "--core", "library"]
                )
                self.assertNotEqual(cmd[5], image)
                self.assertEqual(cmd[5].read_bytes(), image.read_bytes())
                if report:
                    cmd[-1].write_bytes(report)
                return subprocess.CompletedProcess(cmd, 0, b"63 2 0\nPassed", b"log")

            for report, expected in [
                (b"", "invalid-result"),
                (b"63 2 0\nPassed", "pass"),
                (b"63 2 2\nFailed", "diagnostic-failed"),
                (b"no-ram\n", "no-ram"),
            ]:
                with patch.object(suite.subprocess, "run", side_effect=fake):
                    row = suite.run_one("tool", args, (sha, NAME))
                self.assertEqual(row["status"], expected)

    def test_standalone_worker_identity_precedes_any_trial(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            worker = root / "worker"
            worker.write_text('#!/bin/sh\necho \'{"name":"another engine"}\'\n')
            report = root / "result"
            argv = [
                "batch",
                directory,
                "--engine",
                "yane",
                "--worker",
                str(worker),
                "--report",
                str(report),
            ]
            with (
                patch.object(suite, "run_one") as run,
                patch.object(suite.sys, "argv", argv),
                redirect_stderr(io.StringIO()),
            ):
                self.assertEqual(suite.main(), 1)
                run.assert_not_called()
                self.assertEqual(
                    json.loads(report.read_text())["status"], "setup-failed"
                )

    def test_sprite_worker_receives_an_explicit_engine_and_clean_report_path(self):
        args = SimpleNamespace(
            engine="quicknes",
            core="core",
            worker=None,
            group="sprites",
            root="ROOT",
            max_frames=90,
            timeout=1,
        )
        name = "sprite_hit_tests_2005.10.05/01.basics.nes"

        def fake(cmd, **kw):
            self.assertEqual(
                cmd[:6], ["tool", "--engine", "quicknes", "--core", "core", "--out"]
            )
            self.assertEqual(cmd[-3:], ["ROOT", name, "90"])
            cmd[6].write_bytes(
                f"PASS {name} 19f code=$01 PASSED 384 pixels checked\n".encode()
            )
            return subprocess.CompletedProcess(cmd, 0, b"debug", b"extra")

        with patch.object(suite.subprocess, "run", side_effect=fake):
            row = suite.run_one("tool", args, ("digest", name))
            self.assertEqual(row["status"], "pass")
            self.assertEqual(row["pixels"], 384)
