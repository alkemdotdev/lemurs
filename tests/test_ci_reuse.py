import io
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

from infra import ci_reuse

WANTED = "passed-check-aaa-bbb"


def artifact(**changes):
    source = {"id": 7, "repository_id": 1, "head_repository_id": 1}
    source.update(changes.pop("workflow_run", {}))
    return {"name": WANTED, "expired": False, "workflow_run": source, **changes}


def run(**changes):
    return {
        "id": 7,
        "path": ".github/workflows/check.yml",
        "event": "pull_request",
        "conclusion": "success",
        "html_url": "https://example.test/7",
        **changes,
    }


class ReuseTests(unittest.TestCase):
    def test_only_a_successful_run_of_this_repository_proves_anything(self):
        self.assertTrue(ci_reuse.proves(artifact(), run(), WANTED, "check"))
        self.assertTrue(
            ci_reuse.proves(artifact(), run(event="merge_group"), WANTED, "check")
        )
        for bad, source in [
            (artifact(workflow_run={"head_repository_id": 2}), run()),
            (artifact(workflow_run={"repository_id": None}), run()),
            (artifact(expired=True), run()),
            (artifact(name=WANTED + "x"), run()),
            ({"name": WANTED, "expired": False}, run()),
            (artifact(), run(conclusion="failure")),
            (artifact(), run(conclusion=None)),
            (artifact(), run(event="workflow_dispatch")),
            (artifact(), run(path=".github/workflows/site.yml")),
            (artifact(), run(id=8)),
        ]:
            with self.subTest(bad=bad, source=source):
                self.assertFalse(ci_reuse.proves(bad, source, WANTED, "check"))

    def test_a_good_run_behind_a_bad_one_still_counts(self):
        runs = {7: run(conclusion="failure"), 9: run(id=9, html_url="nine")}

        def fetch(path, token):
            if "/actions/artifacts?" in path:
                self.assertIn(f"name={WANTED}", path)
                second = artifact(workflow_run={"id": 9})
                return {"artifacts": [artifact(), second]}
            return runs[int(path.rsplit("/", 1)[1])]

        self.assertEqual(ci_reuse.earlier(WANTED, "check", "o/r", "t", fetch), "nine")
        runs[9]["conclusion"] = "cancelled"
        self.assertIsNone(ci_reuse.earlier(WANTED, "check", "o/r", "t", fetch))

    def test_the_name_follows_files_and_base_but_not_the_commit(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)

            def git(*args):
                identity = ["-c", "user.name=t", "-c", "user.email=t@example.test"]
                subprocess.run(
                    ["git", *identity, *args],
                    cwd=root,
                    check=True,
                    capture_output=True,
                )

            git("init", "-q")
            for text in ["base", "change"]:
                (root / "file").write_text(text)
                git("add", ".")
                git("commit", "-qm", text)
            first = ci_reuse.name("check", "HEAD^1", root)
            git("commit", "-q", "--amend", "-m", "Same files, another commit")
            self.assertEqual(ci_reuse.name("check", "HEAD^1", root), first)
            self.assertNotEqual(ci_reuse.name("site", "HEAD^1", root), first)
            self.assertNotEqual(ci_reuse.name("check", "HEAD", root), first)
            (root / "file").write_text("other")
            git("commit", "-qam", "Other files", "--amend")
            self.assertNotEqual(ci_reuse.name("check", "HEAD^1", root), first)
            with self.assertRaises(subprocess.CalledProcessError):
                ci_reuse.name("check", "", root)

    def answer(self, event, **patches):
        with tempfile.TemporaryDirectory() as temp:
            out = Path(temp) / "out"
            variables = {
                "GITHUB_EVENT_NAME": event,
                "GITHUB_OUTPUT": str(out),
                "GITHUB_STEP_SUMMARY": str(Path(temp) / "summary"),
                "GITHUB_REPOSITORY": "o/r",
                "GITHUB_TOKEN": "t",
            }
            with (
                patch.dict(os.environ, variables),
                patch.object(ci_reuse, "name", return_value=WANTED),
                patch.object(ci_reuse, "earlier", **patches),
                patch.object(sys, "argv", ["ci_reuse", "check", "--base", "b"]),
                redirect_stdout(io.StringIO()),
            ):
                ci_reuse.main()
            return out.read_text()

    def test_main_and_every_doubt_lead_to_a_full_run(self):
        found = f"artifact={WANTED}\nreused=true\n"
        self.assertEqual(self.answer("pull_request", return_value="url"), found)
        self.assertEqual(self.answer("merge_group", return_value="url"), found)
        for event in ["push", "workflow_dispatch", ""]:
            self.assertEqual(
                self.answer(event, return_value="url"), "artifact=\nreused=false\n"
            )
        new = f"artifact={WANTED}\nreused=false\n"
        self.assertEqual(self.answer("pull_request", return_value=None), new)
        for error in [OSError(), KeyError("artifacts"), ValueError()]:
            self.assertEqual(self.answer("pull_request", side_effect=error), new)


if __name__ == "__main__":
    unittest.main()
