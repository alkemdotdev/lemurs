import io
import json
import os
import subprocess
import sys
import tempfile
import textwrap
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

from infra import ci_plan

ROOT = Path(__file__).resolve().parents[1]


class PlanTests(unittest.TestCase):
    def classify(self, *paths, event="pull_request", base="before", website=False):
        changed = {Path(p): b"M" for p in paths}
        with patch.object(ci_plan.game_checks, "changes", return_value=changed):
            return ci_plan.plan(ROOT, event, base, website=website)[0]

    def test_main_and_manual_runs_never_skip_jobs(self):
        for event in ["push", "workflow_dispatch", "other", None]:
            plan = self.classify("README.md", event=event)
            self.assertEqual(plan.scope, "full")
            self.assertTrue(plan.media and plan.core)

    def test_a_queued_pr_gets_the_checks_of_its_diff(self):
        plan = self.classify("README.md", event="merge_group")
        self.assertEqual(plan.scope, "docs")
        self.assertEqual(
            self.classify("infra/ci_plan.py", event="merge_group").scope, "full"
        )

    def test_full_checks_for_uncertain_inputs(self):
        self.assertEqual(self.classify("README.md", base="").scope, "full")
        with patch.object(ci_plan.game_checks, "changes", side_effect=OSError()):
            for site in [True, False]:
                plan, _ = ci_plan.plan(ROOT, "pull_request", "bad", website=site)
                self.assertEqual(plan.scope, "full")
        for path in [
            "site/src/lib/lean-index.json",
            "site/src/lib/dash-docs.json",
            "site/build-nes.sh",
            "site/src/unknown.php",
            "Lemurs/NES/Games/SMB1/game.toml",
            "Lemurs/NES/platform.toml",
            "crates/lemurs-cli/src/main.rs",
            ".github/workflows/site.yml",
            "site/package.json",
            "infra/benchmarks.py",
        ]:
            with self.subTest(path=path):
                self.assertEqual(self.classify("docs/guide.md", path).scope, "full")

    def test_documentation_and_media_are_distinct(self):
        for site in [True, False]:
            docs = self.classify("docs/guide.md", "README.md", website=site)
            self.assertEqual(docs.scope, "docs")
            self.assertFalse(docs.core or docs.media)
            cover = self.classify(
                "README.md",
                "docs/brand/cover.webp",
                "docs/brand/media.toml",
                website=site,
            )
            self.assertEqual(cover.scope, "docs")
            self.assertTrue(cover.media)
        sample = self.classify("docs/contributing/ember-bars.svg")
        self.assertEqual(sample.scope, "docs")
        self.assertTrue(sample.media)
        workflow = (ROOT / ".github/workflows/check.yml").read_text()
        self.assertIn(
            "if: needs.plan.outputs.full == 'false' && needs.plan.outputs.media == 'true'\n"
            "        run: python3 -m unittest discover -s tests -p test_figures.py",
            workflow,
        )

    def test_lean_search_pr_still_builds_the_entire_website(self):
        change = [
            "site/src/lib/search.ts",
            "site/src/pages/docs/lean.astro",
            "site/src/pages/docs/lean/[...module].astro",
            "site/tests/lean-docs.spec.ts",
        ]
        for site in [True, False]:
            plan = self.classify(*change, website=site)
            self.assertEqual(plan.scope, "site")
            self.assertFalse(plan.core or plan.media)
        self.assertTrue(self.classify(*change, "site/public/example.webp").media)

    def test_review_never_interpolates_user_text(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            event = root / "event"
            event.write_text(json.dumps({"pull_request": {"body": "::error::example"}}))
            paths = [
                "Lemurs/NES/platform.toml",
                "runs.json",
                "site/src/::warning::.astro",
            ]
            with (
                patch.dict(
                    os.environ,
                    GITHUB_EVENT_NAME="pull_request",
                    GITHUB_EVENT_PATH=str(event),
                    GITHUB_STEP_SUMMARY=str(root / "summary"),
                    GITHUB_OUTPUT=str(root / "out"),
                ),
                patch.object(sys, "argv", ["ci_plan", "--base", "before"]),
                patch.object(
                    ci_plan.game_checks,
                    "changes",
                    return_value={Path(p): b"M" for p in paths},
                ),
                redirect_stdout(io.StringIO()) as log,
            ):
                ci_plan.main()
            report = (root / "summary").read_text()
            self.assertIn("## PR checks", report)
            self.assertIn("Overview", report)
            self.assertIn("cartridge", report)
            self.assertIn("author", report)
            self.assertIn("game URLs", report)
            self.assertIn("desktop", report)
            self.assertIn("::notice", log.getvalue())
            self.assertNotIn("::warning::", log.getvalue())
            self.assertNotIn("::error::", log.getvalue())
            self.assertEqual(
                (root / "out").read_text(),
                "scope=full\nfull=true\ncore=true\nmedia=true\n",
            )

    def test_the_required_check_accepts_only_planned_skips(self):
        workflow = (ROOT / ".github/workflows/check.yml").read_text()
        check = workflow.split("\n  check:\n")[1].split("\n  history:\n")[0]
        script = check.split("        run: |\n")[1].split("\n      - name:")[0]
        script = textwrap.dedent(script)
        jobs = ["plan", "media", "lean", "rust", "tests", "nes"]
        jobs += ["boards", "judge", "bench"]
        self.assertIn(f"needs: [{', '.join(jobs)}]", check)
        # Without always() a failure would skip this job, and GitHub accepts a skip.
        self.assertIn("if: ${{ always() }}", check)

        def passes(scope, **results):
            full, core = scope == "full", scope in ("full", "game")
            media = full or results.pop("with_media", False)
            answers = {"full": full, "core": core, "media": media}
            needs = {job: {"result": "success", "outputs": {}} for job in jobs}
            if scope:
                needs["plan"]["outputs"] = {
                    key: str(value).lower() for key, value in answers.items()
                }
            for job, result in results.items():
                needs[job]["result"] = result
            return not subprocess.run(
                ["bash", "-e", "-c", script],
                check=False,
                env={"PATH": os.environ["PATH"], "NEEDS": json.dumps(needs)},
                stdin=subprocess.DEVNULL,
                capture_output=True,
            ).returncode

        heavy = dict.fromkeys(["nes", "boards", "judge", "bench"], "skipped")
        light = {**dict.fromkeys(["lean", "rust", "tests"], "skipped"), **heavy}
        self.assertTrue(passes("full"))
        self.assertTrue(passes("game", **heavy))
        self.assertTrue(passes("site", with_media=True, **light))
        self.assertTrue(passes("docs", media="skipped", **light))
        for job in jobs:
            for result in ["failure", "cancelled", "skipped"]:
                with self.subTest(job=job, result=result):
                    self.assertFalse(passes("full", **{job: result}))
        self.assertFalse(passes("game", **{**heavy, "lean": "skipped"}))
        self.assertFalse(passes("site", with_media=True, media="skipped", **light))
        self.assertFalse(passes("docs", media="failure", **light))
        # If the plan says nothing, every job has to run.
        self.assertTrue(passes(None))
        self.assertFalse(passes(None, media="skipped", **light))

    def test_both_required_jobs_run_on_stacks_with_read_only_access(self):
        for name in ["check", "site"]:
            workflow = (ROOT / ".github/workflows" / f"{name}.yml").read_text()
            pr = (
                workflow.split("  pull_request:\n")[1]
                .split("\nconcurrency:")[0]
                .split("\n  push:")[0]
            )
            self.assertNotIn("branches:", pr)
            self.assertNotIn("pull_request_target", workflow)
            self.assertIn("types: [opened, synchronize, reopened, edited]", workflow)
            self.assertIn(f"  {name}:\n", workflow)
            self.assertIn("python3 -m infra.ci_plan", workflow)
            self.assertIn("  merge_group:\n", workflow)
            # A cancelled twin for the same commit blocks the merge for good.
            self.assertIn(
                "github.event.action != 'edited' && github.event.pull_request.number",
                workflow,
            )
            self.assertIn(
                f'python3 -m infra.ci_reuse {name} --base "$CHECK_BASE"', workflow
            )
            self.assertNotIn("contents: write", workflow.split("\n  history:")[0])
        self.assertIn('run: node scripts/check-records.ts "$CHECK_BASE"', workflow)
        self.assertIn(
            "github.event_name == 'push' && github.ref == 'refs/heads/main'", workflow
        )
        self.assertIn("run: node ../infra/verify_pages.mjs", workflow)
