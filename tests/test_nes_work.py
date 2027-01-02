import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from infra import nes_work as work

CRATES = "Lemurs/NES/crates"
FILES = {
    "guide": "README.md",
    "engine": f"{CRATES}/accelerator/src/lib.rs",
    "test": f"{CRATES}/accelerator/tests/litmus.rs",
}
# CI has no Valgrind. This stand-in charges 1,000,000 instructions for the startup
# and, for each picture, ten times the scene's number with picture and sound.
CALLGRIND = f"""#!{sys.executable}
import os, sys
from pathlib import Path
program = next(arg for arg in sys.argv[1:] if not arg.startswith("--"))
if "/" not in program:
    sys.exit(f"valgrind: {{program}}: command not found")
option = dict(zip(sys.argv, sys.argv[1:]))
scene = Path("scene").read_text()
if scene == "broken":
    sys.exit("interrupt 25: expected [19, 00], got [18, 00]")
with Path("scene").resolve().with_name("calls").open("a") as calls:
    print(len(" ".join(sys.argv)), *sorted(os.environ), file=calls)
picture = int(scene) * (10 if option["--mode"] == "av" else 1)
total = 1_000_000 + picture * int(option["--frames"])
Path("profile").write_text(f"events: Ir\\nsummary: 1\\ntotals: {{total}}\\n")
"""


class CountTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.valgrind = self.root / "valgrind"
        self.valgrind.write_text(CALLGRIND)
        self.valgrind.chmod(0o755)

    def count(self, *scenes):
        roms = []
        for i, scene in enumerate(scenes):
            roms.append(self.root / f"scene-{i}.nes")
            roms[-1].write_text(scene)
        return work.per_picture(self.valgrind, self.root / "program", roms, jobs=4)

    def test_startup_drops_out(self):
        expected = {"av": [5000, 70], "state": [500, 7]}
        self.assertEqual(self.count("500", "7"), expected)

    def test_short_and_long_runs_start_alike(self):
        # Another stack position would change how the program copies memory.
        with patch.dict("os.environ", CALLER="1"):
            self.count("500")
        calls = (self.root / "calls").read_text().splitlines()
        self.assertEqual(len(calls), 4)
        self.assertEqual(len(set(calls)), 2, "one line for av and one for state")
        self.assertNotIn("CALLER", " ".join(calls))

    def test_failure_names_the_scene(self):
        with self.assertRaisesRegex(ValueError, r"scene-1 \(av\).*\n.*interrupt 25"):
            self.count("500", "broken")


class Shop:
    """Stands in for the builds. The engine's source is its own count."""

    def __init__(self, git, rustc="rustc 1.0"):
        self.git, self.counted = git, []
        self.setup = {"cpu": "Test", "rustc": rustc, "valgrind": "valgrind-3"}

    def count(self, commit):
        self.counted.append(int(self.git("show", f"{commit}:{FILES['engine']}")))
        return {mode: [self.counted[-1]] * 7 for mode in work.MODES}

    def time(self, commits, core):
        return [[[float(core + i)] * 10] * 7 for i in range(len(commits))]


class StepTests(unittest.TestCase):
    """Three pull requests in a small repository, in place of the real eleven."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.git("init", "-q")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.com")
        self.git("config", "commit.gpgSign", "false")
        self.mains = 0
        # The worker reaches the engine through its manifest, like the real one.
        for crate, needs in [
            ("bench-nesemu", 'serde = "1"\nengine = { path = "../accelerator" }'),
            ("accelerator", ""),
        ]:
            folder = self.root / CRATES / crate
            folder.mkdir(parents=True)
            (folder / "Cargo.toml").write_text(f"[dependencies]\n{needs}\n")
        steps = {1: "Before", 2: "Lines", 3: "Sound"}
        self.enterContext(patch.multiple(work, ROOT=self.root, STEPS=steps))

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True).strip()

    def merge(self, title, **files):
        for name, text in files.items():
            file = self.root / FILES[name]
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(text)
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", title)

    def history(self, *counts, other=""):
        """Merge the three pull requests into a new main and list their commits."""
        self.mains += 1
        self.git("checkout", "-q", "--orphan", f"main-{self.mains}")
        self.merge("Plan #1, #2 and #3")
        for pull, count in enumerate(counts, 1):
            title = f"Change {pull} (#{pull})"
            self.merge(title, engine=str(count), guide=other, test=other)
        return work.merged("HEAD")

    def update(self, record, commits, core=None, **options):
        shop = Shop(self.git, **options)
        return work.update(record, commits, shop, core), shop.counted

    def test_finds_squashed_commits_by_their_number(self):
        commits = self.history(900, 500, 100)
        self.merge('Revert "Change 2 (#2)" (#7)')
        self.assertEqual(work.merged("HEAD"), commits)
        with self.assertRaisesRegex(ValueError, "doesn't have #2, #3"):
            work.merged(commits[0])

    def test_new_commits_of_the_same_program_keep_their_numbers(self):
        before, counted = self.update({}, self.history(900, 500, 100), core=57)
        self.assertEqual(counted, [900, 500, 100])
        commits = self.history(900, 500, 100, other="Another merge came first.")
        after, counted = self.update(before, commits)
        self.assertEqual(counted, [])
        for old, new, commit in zip(before["steps"], after["steps"], commits):
            self.assertNotEqual(old["tree"], new["tree"])
            self.assertEqual(new["commit"], commit)
            self.assertEqual(new["tree"], self.git("rev-parse", f"{commit}^{{tree}}"))
            self.assertEqual(new, old | {key: new[key] for key in ("commit", "tree")})

    def test_counts_only_the_program_that_changed(self):
        before, _ = self.update({}, self.history(900, 500, 100), core=57)
        after, counted = self.update(before, self.history(900, 450, 100))
        self.assertEqual(counted, [450])
        self.assertEqual([step["av"][0] for step in after["steps"]], [900, 450, 100])
        self.assertEqual(
            ["fps" in step for step in after["steps"]], [True, False, True]
        )

    def test_speeds_of_both_ends_go_together(self):
        before, _ = self.update({}, self.history(900, 500, 100), core=57)
        after, _ = self.update(before, self.history(900, 500, 90))
        self.assertFalse(any("fps" in step for step in after["steps"]))

    def test_another_compiler_counts_every_step_again(self):
        before, _ = self.update({}, self.history(900, 500, 100), core=57)
        changed = self.history(900, 500, 90)
        after, counted = self.update(before, changed, rustc="rustc 1.1")
        self.assertEqual(counted, [900, 500, 90])
        self.assertEqual(after["rustc"], "rustc 1.1")

    def test_the_compiler_matters_only_for_a_new_count(self):
        before, _ = self.update({}, self.history(900, 500, 100), core=57)
        moved = self.history(900, 500, 100, other="Another merge came first.")
        after, counted = self.update(before, moved, rustc="rustc 1.1")
        self.assertEqual((after["rustc"], counted), ("rustc 1.0", []))

    def test_an_unknown_tree_is_not_the_same_program(self):
        [commit, *_] = self.history(900, 500, 100)
        self.assertTrue(work.same_program(commit, commit))
        self.assertFalse(work.same_program("0" * 40, commit))


class RecordTests(unittest.TestCase):
    def setUp(self):
        self.text = work.RECORD.read_text()
        self.record = json.loads(self.text)

    def test_holds_every_step_and_the_speeds_of_both_ends(self):
        steps = self.record["steps"]
        self.assertEqual({s["pull"]: s["name"] for s in steps}, work.STEPS)
        self.assertEqual(self.record["scenes"], list(work.SCENES))
        for step in steps:
            for mode in work.MODES:
                self.assertEqual(len(step[mode]), len(work.SCENES))
                self.assertTrue(all(type(n) is int and n > 0 for n in step[mode]))
        timed = [step["pull"] for step in steps if "fps" in step]
        self.assertEqual(timed, [steps[0]["pull"], steps[-1]["pull"]])
        for step in (steps[0], steps[-1]):
            self.assertEqual(
                [len(trials) for trials in step["fps"]],
                [work.TRIALS] * len(work.SCENES),
            )
        self.assertEqual(work.dump(self.record), self.text)

    def test_every_commit_is_on_this_branch(self):
        if work.output("git", "rev-parse", "--is-shallow-repository") == "true":
            self.skipTest("a shallow clone doesn't have the commits")
        for step in self.record["steps"]:
            with self.subTest(pull=step["pull"]):
                # After a rebase, run infra/nes_work.py --steps.
                work.run("git", "merge-base", "--is-ancestor", step["commit"], "HEAD")
                tree = work.output("git", "rev-parse", f"{step['commit']}^{{tree}}")
                self.assertEqual(tree, step["tree"])


if __name__ == "__main__":
    unittest.main()
