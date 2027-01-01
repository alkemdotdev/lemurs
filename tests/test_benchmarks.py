import gzip
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "infra" / "benchmarks.py"
spec = importlib.util.spec_from_file_location("benchmarks", SCRIPT)
bench = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bench)


class BenchmarkTest(unittest.TestCase):
    def test_rejects_malformed_or_nonpositive_samples(self):
        for output in [
            "1 2\n" * 10,
            "1 2\n" * 10 + "0 2\n",
            "1 2\n" * 10 + "1 2 extra\n",
            "1 2\n" * 12,
        ]:
            with (
                self.subTest(output=output),
                patch.object(
                    bench.subprocess,
                    "run",
                    return_value=subprocess.CompletedProcess([], 0, output, ""),
                ),
                self.assertRaises(ValueError),
            ):
                bench.run("ignored", 2)

    def test_runner_failure_propagates(self):
        with (
            patch.object(
                bench.subprocess,
                "run",
                return_value=subprocess.CompletedProcess([], 1, "", "wrong pixel"),
            ),
            self.assertRaisesRegex(RuntimeError, "wrong pixel"),
        ):
            bench.run(Path("ignored"), 2)

    def make_record(self, root, *options):
        executable = root / "fake"
        executable.write_text(
            '#!/bin/sh\ni=0\nwhile [ "$i" -lt 11 ]; do echo "100 20"; i=$((i+1)); done\n'
        )
        executable.chmod(0o755)
        out = root / "out"
        sha = "a" * 40
        base = "b" * 40
        nes = root / "nes"
        nes.write_text(executable.read_text().replace("100 20", "200 90 40"))
        nes.chmod(0o755)
        groups = [
            (executable, 10000, bench.DASH),
            (nes, None, bench.NES),
            (executable, None, bench.RUST),
        ]
        with (
            patch.object(
                sys,
                "argv",
                [
                    "benchmarks.py",
                    "--base-dir",
                    str(root),
                    "--out-dir",
                    str(out),
                    *options,
                ],
            ),
            patch.object(bench, "compatible", return_value=True),
            patch.object(
                bench,
                "toolchains",
                return_value={"lean": "test", "cargo": "test", "rust": "test"},
            ),
            patch.object(bench, "command", side_effect=[sha, "", base, ""]),
            patch.object(bench, "build", return_value=groups),
            patch("builtins.print"),
        ):
            bench.main()
        return json.loads((out / "raw.json").read_text())

    def test_real_cli_artifacts_and_baseline(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sha = "a" * 40
            base = "b" * 40
            out = root / "out"
            data = self.make_record(root)
            self.assertEqual([len(r["samples"]) for r in data["runs"]], [33, 33])
            self.assertEqual([r["revision"] for r in data["runs"]], [sha, base])
            self.assertIn("100ns", (out / "summary.md").read_text())
            self.assertIn(
                "Each workload has its own scale", (out / "summary.md").read_text()
            )
            self.assertIn("<svg ", (out / "timing.svg").read_text())
            self.assertNotIn(str(root), (out / "raw.json").read_text())
            asset = root / f"{sha}.json.gz"
            asset.write_bytes(gzip.compress((out / "raw.json").read_bytes()))
            line = subprocess.check_output(
                [sys.executable, str(SCRIPT), "--history", str(asset)]
            )
            self.assertEqual(json.loads(line)["median_ns"]["cpu_ns"], 200)
            self.assertEqual(json.loads(line)["revision"], sha)
            for field, bad in [
                ("revision", base),
                ("dirty", True),
                ("label", "Baseline"),
                ("samples", []),
            ]:
                with self.subTest(field=field), self.assertRaises(ValueError):
                    invalid = {**data, "runs": [{**data["runs"][0], field: bad}]}
                    asset.write_bytes(gzip.compress(json.dumps(invalid).encode()))
                    bench.read_history(asset)

            data["runs"][1]["samples"][-1]["cpu_ns"] = False
            asset.write_bytes(gzip.compress(json.dumps(data).encode()))
            with self.assertRaisesRegex(ValueError, "Baseline sample 33"):
                bench.read_history(asset)

    def test_optional_nesemu_history_checks_head_and_all_samples(self):
        with tempfile.TemporaryDirectory() as temp:
            record = self.make_record(Path(temp))
        revision = record["runs"][0]["revision"]
        filename = f"{revision}.json.gz"
        self.assertNotIn("nesemu", bench.history_record(record, filename))
        sample = {
            "name": "Test",
            "warmup": 28,
            "width": 256,
            "height": 240,
            "audio_frames": 0,
            "audio_rate_hz": 0,
            "video_format": "PPU",
        }
        rows = [dict(sample, elapsed_ns=t) for t in (1_000_000, 3_000_000)]
        core = {"name": "Test", "kind": "native", "sha256": "b" * 64, "samples": rows}
        extra = {
            "schema": 1,
            "workload": "ntsc-scroll-v1",
            "commit": revision,
            "dirty": False,
            "cpu": "test",
            "frames": 2,
            "rounds": 2,
            "rom_sha256": "a" * 64,
            "engines": [core],
        }
        record["nesemu"] = extra
        result = bench.history_record(record, filename)["nesemu"]
        self.assertEqual(result["engines"]["Test"]["frames_per_second"], 1000)
        for key, value in [
            ("commit", "f" * 40),
            ("dirty", True),
            ("rounds", 3),
            ("frames", False),
            ("rom_sha256", ""),
            ("engines", [core, core]),
            ("engines", []),
        ]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                bench.nesemu_history({**extra, key: value}, revision)
        blood = "BloodNES 3493200"
        other = {**core, "name": blood, "samples": [{**s, "name": blood} for s in rows]}
        for bad in [None, False, 1, 3]:
            with (
                self.subTest(compared_frames=bad),
                self.assertRaisesRegex(ValueError, "BloodNES pixel"),
            ):
                bench.nesemu_history(
                    {**extra, "engines": [{**other, "compared_frames": bad}]}, revision
                )
        checked = bench.nesemu_history(
            {**extra, "engines": [{**other, "compared_frames": 2}]}, revision
        )
        self.assertEqual(checked["engines"][blood]["compared_frames"], 2)
        rows[-1]["elapsed_ns"] = 0
        with self.assertRaisesRegex(ValueError, "invalid NES trial"):
            bench.history_record(record, filename)

    def nesemu_cases(self):
        def engine(name, times, headless):
            rows = [
                {
                    "name": name,
                    "warmup": 28,
                    "width": 0 if headless else 256,
                    "height": 0 if headless else 240,
                    "audio_frames": 0,
                    "audio_rate_hz": 0,
                    "video_format": "State" if headless else "PPU",
                    "elapsed_ns": t,
                }
                for t in times
            ]
            return {"name": name, "kind": "native", "sha256": "b" * 64, "samples": rows}

        return {
            key: {
                "schema": 1,
                "workload": f"ntsc-{key}-v1",
                "baseline": "TetaNES 1.0.0",
                "commit": "a" * 40,
                "dirty": False,
                "cpu": "test",
                "frames": 240,
                "rounds": 2,
                "rom_sha256": digest * 64,
                "engines": [
                    engine("Test", (6_000_001, 4_000_000), key == "headless"),
                    engine("TetaNES 1.0.0", (8_000_000, 8_000_001), key == "headless"),
                ],
            }
            for key, digest in zip(
                ("scroll", "background", "sprites", "headless"), "abca"
            )
        }

    def test_nesemu_file_and_directory_round_trip(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            cases = self.nesemu_cases()
            for key, report in cases.items():
                (root / key).mkdir()
                (root / key / "raw.json").write_text(json.dumps(report))
            single = self.make_record(root, "--nesemu", str(root / "headless/raw.json"))
            self.assertEqual(single["nesemu"], cases["headless"])
            data = self.make_record(root, "--nesemu", str(root))
            self.assertNotIn("nesemu", data)
            self.assertEqual(data["nesemu_cases"], cases)
            asset = root / ("a" * 40 + ".json.gz")
            asset.write_bytes(gzip.compress(json.dumps(data).encode()))
            history = bench.read_history(asset)["nesemu_cases"]
            self.assertEqual(history.keys(), cases.keys())
            for case in history.values():
                self.assertEqual(case["baseline"], "TetaNES 1.0.0")
                self.assertEqual(case["engines"]["TetaNES 1.0.0"]["speed_ratio"], 1)
                self.assertEqual(
                    case["engines"]["Test"]["speed_ratio"], 16_000_001 / 10_000_001
                )

    def test_nesemu_cases_fail_closed(self):
        revision = "a" * 40
        for key, value in [
            ("workload", "ntsc-background-v1"),
            ("baseline", "Test"),
            ("commit", "f" * 40),
            ("frames", 120),
            ("rounds", 3),
            ("cpu", "other"),
            ("rom_sha256", "c" * 64),
        ]:
            cases = self.nesemu_cases()
            cases["headless"][key] = value
            with self.subTest(key=key), self.assertRaises(ValueError):
                bench.nesemu_cases_history(cases, revision)
        for key, value in [
            ("video_format", "PPU"),
            ("width", 256),
            ("height", 240),
            ("audio_frames", 1),
            ("audio_rate_hz", 48000),
        ]:
            cases = self.nesemu_cases()
            cases["headless"]["engines"][0]["samples"][1][key] = value
            with self.subTest(key=key), self.assertRaises(ValueError):
                bench.nesemu_cases_history(cases, revision)
        for path in [
            ("scroll", "baseline"),
            ("sprites", "engines", 1),
            ("background",),
        ]:
            cases = self.nesemu_cases()
            target = cases
            for key in path[:-1]:
                target = target[key]
            del target[path[-1]]
            with self.subTest(path=path), self.assertRaises(ValueError):
                bench.nesemu_cases_history(cases, revision)

    def test_missing_changed_and_mismatched_baselines(self):
        head = SCRIPT.parents[1]
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp)
            self.assertFalse(bench.compatible(head, base))
            for name in (
                "benchmarks/Dash.lean",
                "benchmarks/NES.lean",
                bench.TRACE,
                "infra/benchmarks.py",
                "lean-toolchain",
                "rust-toolchain.toml",
            ):
                (base / name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(head / name, base / name)
            with patch.object(bench, "toolchains", return_value={"lean": "test"}):
                self.assertTrue(bench.compatible(head, base))
            with patch.object(
                bench, "toolchains", side_effect=[{"rust": "1"}, {"rust": "2"}]
            ):
                self.assertFalse(bench.compatible(head, base))
            (base / bench.TRACE).write_text("changed")
            self.assertFalse(bench.compatible(head, base))

    def test_bad_history_reports_filename_and_field(self):
        with tempfile.TemporaryDirectory() as temp:
            asset = Path(temp) / ("a" * 40 + ".json.gz")
            asset.write_bytes(gzip.compress(b'{"schema":2,"runs":[{"revision":"a"}]}'))
            result = subprocess.run(
                [sys.executable, str(SCRIPT), "--history", str(asset)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(asset.name, result.stderr)
            self.assertIn("workload", result.stderr)
            self.assertNotIn("Traceback", result.stderr)

    def test_release_job_preserves_history_and_recovers_empty_assets(self):
        workflow = (SCRIPT.parents[1] / ".github/workflows/check.yml").read_text()
        check, archive = workflow.split("\n  history:\n")
        self.assertNotIn("contents: write", check)
        self.assertIn(
            "github.event_name == 'push' && github.ref == 'refs/heads/main'", archive
        )
        self.assertIn("python3 infra/benchmarks.py --history", check)
        for forbidden in ("--clobber", "actions/checkout", "DELETE"):
            self.assertNotIn(forbidden, archive)
        script = textwrap.dedent(archive.split("run: |\n")[1])
        validate = textwrap.dedent(
            check[
                check.index('          raw="$RUNNER_TEMP/measurements') : check.index(
                    "          count=$(git rev-list"
                )
            ]
        )
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            sha = "a" * 40
            (root / "measurements").mkdir()
            (root / "data").mkdir()
            raw = root / "measurements/raw.json"
            output = root / "outputs"
            # Intercept every GitHub command. The reader, checksum, jq and gzip run for real.
            fake = """
gh() {
  case "$1 $2" in
    'run download') return 0 ;;
    'release view') test -f tag || return 1; echo 1 ;;
    'release create') echo "$*" >tag ;;
    'api --paginate') echo "$ASSETS" ;;
    'release upload') echo "$*" >>uploads ;;
    *) return 1 ;;
  esac
}
"""

            def execute(source, cwd, **env):
                return subprocess.run(
                    ["bash", "-eo", "pipefail", "-c", source],
                    check=False,
                    cwd=cwd,
                    env={
                        "PATH": os.environ["PATH"],
                        "GITHUB_SHA": sha,
                        "BATCH": "1",
                        "RUNNER_TEMP": temp,
                        "GITHUB_OUTPUT": str(output),
                        "GITHUB_RUN_ID": "42",
                        "GITHUB_RUN_ATTEMPT": "3",
                        **env,
                    },
                    capture_output=True,
                    text=True,
                )

            raw.write_text(
                json.dumps(
                    {
                        "schema": 2,
                        "runs": [{"label": "Head", "revision": sha, "dirty": False}],
                    }
                )
            )
            self.assertNotEqual(execute(validate, SCRIPT.parents[1]).returncode, 0)
            self.assertFalse(output.exists())
            data = self.make_record(root)
            raw.write_text(json.dumps(data))
            wrong = execute(validate, SCRIPT.parents[1], GITHUB_SHA="b" * 40)
            self.assertNotEqual(wrong.returncode, 0)
            self.assertIn("measured revision", wrong.stderr)
            self.assertFalse(output.exists())
            result = execute(validate, SCRIPT.parents[1])
            self.assertEqual(result.returncode, 0, result.stderr)
            digest = output.read_text().strip().removeprefix("digest=")

            def archive_run(assets):
                return execute(
                    fake + script, root, DIGEST=digest, ASSETS=json.dumps(assets)
                )

            downloaded = root / "data/raw.json"
            downloaded.write_text("{}")
            self.assertNotEqual(archive_run([]).returncode, 0)
            self.assertFalse((root / "tag").exists())
            shutil.copyfile(raw, downloaded)
            name = f"{sha}.json.gz"
            fallback = f"{sha}-42-3.json.gz"
            uploads = root / "uploads"
            for assets, expected in [
                ([], name),
                ([{"state": "uploaded", "name": name, "size": 42}], None),
                ([{"state": "starter", "name": name, "size": 0}], fallback),
                ([{"state": "uploaded", "name": name, "size": 0}], fallback),
                (
                    [
                        {"state": "starter", "name": name, "size": 0},
                        {"state": "uploaded", "name": fallback, "size": 42},
                    ],
                    None,
                ),
            ]:
                with self.subTest(assets=assets):
                    uploads.write_text("")
                    result = archive_run(assets)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(
                        uploads.read_text().splitlines(),
                        [f"release upload benchmark-history-1 {expected}"]
                        if expected
                        else [],
                    )
                    if expected:
                        self.assertEqual(
                            bench.read_history(root / expected)["revision"], sha
                        )
            self.assertIn("--prerelease --latest=false", (root / "tag").read_text())
            result = archive_run([{"state": "starter", "name": name, "size": 7}])
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Unexpected asset state", result.stderr)
            self.assertFalse(uploads.read_text())

    def test_saved_chart_matches_original_samples(self):
        example = SCRIPT.parents[1] / "benchmarks/examples/dash"
        data = json.loads((example / "raw.json").read_text())
        svg, summary = bench.render(data)
        self.assertEqual(svg, (example / "timing.svg").read_text())
        self.assertIn("No comparable base", summary)

    def test_slowdown_must_repeat(self):
        def samples(xs):
            return {"samples": [{"full_ns": x} for x in xs for _ in range(11)]}

        base = samples([100, 100, 100])
        self.assertTrue(bench.slower([samples([120, 122, 125]), base], "full_ns"))
        self.assertFalse(bench.slower([samples([120, 97, 125]), base], "full_ns"))
        self.assertFalse(bench.slower([base, base], "full_ns"))


if __name__ == "__main__":
    unittest.main()
