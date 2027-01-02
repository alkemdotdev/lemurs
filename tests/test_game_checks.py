import io
import json
import subprocess
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

from infra import ci_plan
from infra import game_checks as checks

ROOT = Path(__file__).resolve().parent.parent
REAL_CARGO_GRAPH = checks.cargo_graph
ONE = "Lemurs/Toy/Games/One"
TWO = "Lemurs/Toy/Games/Two"
GAMES = ["toy/one", "toy/two"]
OWNERS = {Path(ONE): "toy/one", Path(TWO): "toy/two"}


class SelectionTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.git("init", "-q")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.com")
        self.git("config", "commit.gpgSign", "false")
        for owner in OWNERS:
            self.write(f"{owner}/game.toml", f'display_name = "{owner.name}"\n')
            self.write(f"{owner}/Model.lean", "import Lean\ndef x := 1\n")
        self.write("Lemurs/Toy/Shared.lean", "import Lean\n")
        self.write("Lemurs.lean", "import Lemurs.Toy.Games.One.Model\n")
        self.write("Lemurs/NES/Games/SMB1/LeanReplay.lean", "import Std\n")
        self.write("site/src/lib/lean-index.json", "{}")
        self.base = self.commit()
        self.graph = {"packages": [], "resolve": {"nodes": []}}
        self.metadata = self.enterContext(
            patch.object(checks, "cargo_graph", return_value=self.graph)
        )

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True)

    def write(self, name, data):
        file = self.root / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(data, encoding="utf-8")

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "change")
        return self.git("rev-parse", "HEAD").strip()

    def selection(self):
        return checks.select(self.root, self.base, OWNERS, GAMES)[0]

    def change_one(self):
        self.write(f"{ONE}/Model.lean", "def x := 2\n")
        self.commit()

    def test_pr_scope_checks_dependencies_before_skipping_diagnostics(self):
        def scope():
            return ci_plan.plan(self.root, "pull_request", self.base)[0].scope

        self.assertEqual(scope(), "full")
        self.change_one()
        self.assertEqual(scope(), "game")
        self.write("site/src/lib/lean-index.json", '{"modules":[]}')
        self.commit()
        self.assertEqual(scope(), "game")
        self.metadata.side_effect = OSError()
        self.assertEqual(scope(), "full")
        self.metadata.side_effect = None
        self.write(f"{TWO}/Model.lean", "import Lemurs.Toy.Games.One.Model\n")
        self.base = self.commit()
        self.write(f"{ONE}/Model.lean", "def x := 4\n")
        self.commit()
        self.assertEqual(scope(), "full")

    def test_compiler_index_follows_the_model_change(self):
        self.write("site/src/lib/lean-index.json", '{"modules":[]}')
        self.commit()
        self.assertEqual(self.selection(), GAMES)
        self.change_one()
        self.assertEqual(self.selection(), ["toy/one"])

    def test_one_game(self):
        self.change_one()
        self.assertEqual(self.selection(), ["toy/one"])

    def test_platform_and_game_manifests_must_be_registered_even_without_a_base(self):
        platform = {
            "directory": "Lemurs/Toy",
            "games": {
                "one": {"directory": ONE, "commands": {"check": "model-one"}},
                "two": {"directory": TWO, "commands": {"check": "model-two"}},
            },
        }
        registry = {"platforms": {"toy": platform}}
        self.write("Lemurs/Toy/platform.toml", "")
        self.commit()
        tracked = checks.tracked_manifests(self.root)
        self.assertEqual(checks.game_registry(registry, tracked), (OWNERS, GAMES))

        self.write("Lemurs/NES/platform.toml", "")
        self.commit()
        with self.assertRaisesRegex(RuntimeError, "Lemurs/NES/platform.toml"):
            checks.game_registry(registry, checks.tracked_manifests(self.root))
        del platform["games"]["one"]
        with self.assertRaisesRegex(RuntimeError, f"{ONE}/game.toml"):
            checks.game_registry(registry, tracked)

    def test_shared_then_game_change_in_multiple_commits(self):
        self.write("Lemurs/Toy/Shared.lean", "def shared := 1\n")
        self.commit()
        self.change_one()
        self.assertEqual(self.selection(), GAMES)
        self.assertEqual(
            checks.select(self.root, "HEAD^1", OWNERS, GAMES)[0], ["toy/one"]
        )

    def test_dirty_graph_or_unrelated_history(self):
        self.change_one()
        other = self.git("commit-tree", "HEAD^{tree}", "-m", "unrelated").strip()
        self.assertEqual(checks.select(self.root, other, OWNERS, GAMES)[0], GAMES)
        self.write("Lemurs/Toy/Shared.lean", "def shared := 1\n")
        self.assertEqual(self.selection(), GAMES)

    def test_multiple_games_or_unregistered_game(self):
        self.write(f"{TWO}/Model.lean", "def x := 2\n")
        self.change_one()
        self.assertEqual(self.selection(), GAMES)
        self.base = self.git("rev-parse", "HEAD").strip()
        self.write("Lemurs/NES/Games/SMB1/LeanReplay.lean", "def y := 1\n")
        self.commit()
        self.assertEqual(self.selection(), GAMES)

    def test_rename_add_remove_and_manifest_change(self):
        self.git("mv", f"{ONE}/Model.lean", f"{ONE}/New.lean")
        after = self.commit()
        self.assertEqual(self.selection(), GAMES)
        self.base = after
        self.write(f"{ONE}/Model.lean", "def x := 3\n")
        after = self.commit()
        self.assertEqual(self.selection(), GAMES)
        self.base = after
        self.git("rm", "-q", f"{ONE}/New.lean")
        after = self.commit()
        self.assertEqual(self.selection(), GAMES)
        self.base = after
        self.write(f"{ONE}/game.toml", 'display_name = "One"\n# edited\n')
        self.commit()
        self.assertEqual(self.selection(), GAMES)

    def test_missing_and_empty_base_or_registry_mismatch(self):
        self.assertEqual(self.selection(), GAMES)
        self.change_one()
        for base in (None, "", "0" * 40, "--help", "missing"):
            self.assertEqual(checks.select(self.root, base, OWNERS, GAMES)[0], GAMES)
        other = [*GAMES, "toy/three"]
        owners = {**OWNERS, Path("Lemurs/Toy/Games/Three"): "toy/three"}
        self.assertEqual(checks.select(self.root, self.base, owners, other)[0], other)

    def test_site_only_owner_can_isolate_but_has_no_model(self):
        self.change_one()
        self.assertEqual(
            checks.select(self.root, self.base, OWNERS, ["toy/two"])[0], []
        )
        self.write(f"{TWO}/Model.lean", "import Lemurs.Toy.Games.One.Model\n")
        self.base = self.commit()
        self.write(f"{ONE}/Model.lean", "def x := 3\n")
        self.commit()
        self.assertEqual(
            checks.select(self.root, self.base, OWNERS, ["toy/two"])[0], ["toy/two"]
        )

    def test_cross_game_shared_and_unknown_lean_imports(self):
        for path, source in [
            (f"{TWO}/Model.lean", "import Lemurs.Toy.Games.One.Model"),
            ("Lemurs/Toy/Shared.lean", "import Lemurs.Toy.Games.One.Model"),
            (f"{TWO}/Model.lean", "public import Lean"),
            (f"{TWO}/Model.lean", "import Lemurs.NES.Games.SMB1.LeanReplay"),
            (f"{TWO}/Model.lean", "import Lemurs"),
            ("Lemurs.lean", "import Lean\ndef extra := 1"),
        ]:
            with self.subTest(source=source):
                self.write(f"{TWO}/Model.lean", "import Lean\n")
                self.write("Lemurs/Toy/Shared.lean", "import Lean\n")
                self.write(path, source)
                self.write(f"{ONE}/Model.lean", "def x := 1\n")
                self.base = self.commit()
                self.change_one()
                self.assertEqual(self.selection(), GAMES)

    def test_named_benchmark_is_a_checked_leaf(self):
        self.write("Lemurs/Toy/Games/Dash/game.toml", 'display_name = "Dash"\n')
        self.write("benchmarks/Dash.lean", "import Lemurs.Toy.Games.Dash.Model\n")
        self.base = self.commit()
        self.change_one()
        games = [*GAMES, "toy/dash"]
        owners = {**OWNERS, Path("Lemurs/Toy/Games/Dash"): "toy/dash"}
        self.assertEqual(
            checks.select(self.root, self.base, owners, games)[0], ["toy/one"]
        )
        self.write(f"{TWO}/Model.lean", "import benchmarks.Dash\n")
        self.base = self.commit()
        self.write(f"{ONE}/Model.lean", "def x := 3\n")
        self.commit()
        self.assertEqual(checks.select(self.root, self.base, owners, games)[0], games)

    def test_incomplete_cargo_graph(self):
        self.change_one()
        self.graph["packages"] = [
            {"id": "one", "manifest_path": str(self.root / ONE / "Cargo.toml")}
        ]
        self.assertEqual(self.selection(), GAMES)
        self.metadata.side_effect = subprocess.CalledProcessError(1, ["cargo"])
        self.assertEqual(self.selection(), GAMES)

    def test_real_cargo_metadata_includes_optional_renamed_dependency(self):
        self.metadata.side_effect = REAL_CARGO_GRAPH
        self.write(
            "Cargo.toml", f'[workspace]\nresolver="3"\nmembers=["{ONE}", "{TWO}"]\n'
        )
        for name, folder in [("one", ONE), ("two", TWO)]:
            self.write(f"{folder}/src/lib.rs", "")
            self.write(
                f"{folder}/Cargo.toml", f'[package]\nname="{name}"\nversion="0.1.0"\n'
            )
        self.lock()
        self.base = self.commit()
        self.change_one()
        self.assertEqual(self.selection(), ["toy/one"])
        with (self.root / TWO / "Cargo.toml").open("a", encoding="utf-8") as f:
            f.write(
                '[dependencies]\nrenamed = { package = "one", path = "../One", optional = true }\n'
            )
        self.lock()
        self.base = self.commit()
        self.write(f"{ONE}/Model.lean", "def x := 3\n")
        self.commit()
        self.assertEqual(self.selection(), GAMES)

    def test_incoming_dependency_from_another_workspace_widens_selection(self):
        self.metadata.side_effect = REAL_CARGO_GRAPH
        self.write("Cargo.toml", f'[workspace]\nresolver="3"\nmembers=["{ONE}"]\n')
        self.write(f"{ONE}/src/lib.rs", "")
        self.write(f"{ONE}/Cargo.toml", '[package]\nname="one"\nversion="0.1.0"\n')
        self.write("worker/src/lib.rs", "")
        self.write(
            "worker/Cargo.toml",
            '[workspace]\n[package]\nname="worker"\nversion="0.1.0"\n',
        )
        self.lock()
        self.lock("worker")
        self.base = self.commit()
        self.change_one()
        self.assertEqual(self.selection(), ["toy/one"])
        with (self.root / "worker/Cargo.toml").open("a", encoding="utf-8") as manifest:
            manifest.write(f'[dependencies]\none = {{ path = "../{ONE}" }}\n')
        self.lock("worker")
        self.base = self.commit()
        self.write(f"{ONE}/Model.lean", "def x := 3\n")
        self.commit()
        self.assertEqual(self.selection(), GAMES)

    def lock(self, folder="."):
        subprocess.run(
            ["cargo", "generate-lockfile", "--offline", "--quiet"],
            cwd=self.root / folder,
            check=True,
        )

    def test_missing_package_widens_selection(self):
        self.write(f"{ONE}/crates/example/Cargo.toml", "[package]\n")
        self.base = self.commit()
        self.change_one()
        self.assertEqual(self.selection(), GAMES)


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        self.games = {
            "one": {"directory": ONE, "commands": {"check": "model-one"}},
            "two": {"directory": TWO, "commands": {"check": "model-two"}},
            "guide": {"directory": "Lemurs/Toy/Games/Article", "commands": {}},
        }
        self.registry = {
            "platforms": {"toy": {"directory": "Lemurs/Toy", "games": self.games}}
        }
        self.enterContext(patch.object(checks, "tracked_manifests", return_value=set()))

    def test_registry_keeps_folders_independent_from_public_ids(self):
        owners, models = checks.game_registry(self.registry, set())
        self.assertEqual(owners[Path("Lemurs/Toy/Games/Article")], "toy/guide")
        self.assertEqual(models, GAMES)
        for path in (ONE, "../outside", "Lemurs/Toy/Games/.."):
            with (
                self.subTest(path=path),
                self.assertRaisesRegex(RuntimeError, "folder"),
            ):
                self.games["guide"]["directory"] = path
                checks.game_registry(self.registry, set())

    def test_stops_on_a_failed_check(self):
        failed = subprocess.CalledProcessError(1, ["cargo"])
        discovered = subprocess.CompletedProcess(
            [], 0, stdout=json.dumps(self.registry)
        )
        with (
            patch.object(checks.sys, "argv", ["selector"]),
            patch.object(
                checks.subprocess, "run", side_effect=[discovered, failed]
            ) as run,
            redirect_stdout(io.StringIO()),
            self.assertRaises(subprocess.CalledProcessError),
        ):
            checks.main()
        self.assertEqual(
            run.call_args_list[0].args[0], ["cargo", "lemurs", "list", "--json"]
        )
        self.assertEqual(run.call_args.args[0], ["cargo", "lemurs", "check", "toy/one"])

    def test_empty_registry_is_not_a_pass(self):
        with (
            patch.object(checks.sys, "argv", ["selector"]),
            patch.object(
                checks.subprocess,
                "run",
                return_value=subprocess.CompletedProcess(
                    [], 0, stdout='{"platforms":{}}'
                ),
            ),
            self.assertRaisesRegex(RuntimeError, "registered game"),
        ):
            checks.main()

    def test_workflow_uses_event_history_and_keeps_console_checks(self):
        workflow = (ROOT / ".github/workflows/check.yml").read_text()
        for expected in [
            "fetch-depth: 0",
            "persist-credentials: false",
            'python3 infra/game_checks.py --base "$CHECK_BASE"',
            "github.event.pull_request.base.sha || github.event.before",
            "lake build nes-smb1",
            'curl --retry 3 -fsSL "$base/AccuracyCoin.nes"',
            'python3 infra/nes_matrix.py --lemurs-only --coin "$RUNNER_TEMP/AccuracyCoin.nes"',
            "lake exe nes-frame-check",
            "python3 infra/benchmarks.py",
            "lake build nes-kungfu",
            "RevisionCheck.lean",
            "OpeningFigure.lean",
        ]:
            self.assertIn(expected, workflow)
        self.assertNotIn("cargo lemurs check", workflow)


if __name__ == "__main__":
    unittest.main()
