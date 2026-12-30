import importlib.util
import json
import subprocess
import sys
import tempfile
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
                side_effect=subprocess.CalledProcessError(1, "bench"),
            ),
            self.assertRaises(subprocess.CalledProcessError),
        ):
            bench.run("ignored", 2)

    def test_real_cli_artifacts_and_baseline(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            executable = root / "fake"
            executable.write_text(
                '#!/bin/sh\ni=0\nwhile [ "$i" -lt 11 ]; do echo "100 20"; i=$((i+1)); done\n'
            )
            executable.chmod(0o755)
            out = root / "out"
            sha = "a" * 40
            subprocess.run(
                [
                    sys.executable,
                    str(SCRIPT),
                    "--head",
                    str(executable),
                    "--revision",
                    sha,
                    "--baseline",
                    str(executable),
                    "--baseline-revision",
                    sha,
                    "--out-dir",
                    str(out),
                ],
                check=True,
            )
            data = json.loads((out / "raw.json").read_text())
            self.assertEqual([len(r["samples"]) for r in data["runs"]], [33, 33])
            self.assertIn("100ns", (out / "summary.md").read_text())
            self.assertIn("<svg ", (out / "timing.svg").read_text())
            self.assertNotIn(str(root), (out / "raw.json").read_text())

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

    def test_invalid_revision_does_not_write(self):
        with tempfile.TemporaryDirectory() as temp:
            out = Path(temp) / "out"
            result = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPT),
                    "--head",
                    "ignored",
                    "--revision",
                    "<script>",
                    "--out-dir",
                    str(out),
                ],
                check=False,
                capture_output=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(out.exists())


if __name__ == "__main__":
    unittest.main()
