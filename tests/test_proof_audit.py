"""Exercise the actual Lean gate on an isolated Lake package."""

import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


class ProofAuditTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        subprocess.run(["git", "init", "-q"], cwd=self.root, check=True)
        self.write("lean-toolchain", (ROOT / "lean-toolchain").read_text())
        self.write("lakefile.toml", 'name = "lemurs"\n[[lean_lib]]\nname = "Lemurs"\n')
        self.write("Lemurs.lean", "theorem ok : True := trivial\n")
        self.write(".lake/packages/vendor/Lemurs/Bad.lean", "invalid source\n")

    def write(self, name, source):
        file = self.root / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(source, encoding="utf-8")

    def rejected(self, *messages):
        result = subprocess.run(
            ["lake", "env", "lean", "--run", str(ROOT / "infra/ProofAudit.lean")],
            cwd=self.root,
            check=False,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        self.assertNotEqual(result.returncode, 0, result.stdout)
        for message in messages:
            self.assertIn(message, result.stdout)

    def test_module_missing_from_umbrella_is_still_audited(self):
        self.write(
            "Lemurs/Extra/Hidden.lean",
            "axiom shortcut : True\n"
            "theorem helper : True := shortcut\n"
            "private theorem hidden : True := helper\n",
        )
        self.rejected("hidden depends on unexpected axiom shortcut")

    def test_entry_point_cannot_hide_a_placeholder(self):
        self.write(
            "Lemurs/Runner.lean",
            "def main : IO Unit := pure ()\n"
            "set_option warn.sorry false in\n"
            "theorem unfinished : True := by sorry\n",
        )
        self.rejected("unfinished depends on unexpected axiom sorryAx")

    def test_cached_anonymous_example_still_fails_the_build(self):
        self.write("Lemurs/Example.lean", "example : False := by sorry\n")
        # The CI build can have compiled this file before the audit starts.
        subprocess.run(
            ["lake", "build", "Lemurs.Example"],
            cwd=self.root,
            check=True,
            capture_output=True,
        )
        self.rejected("Example.lean", "declaration uses `sorry`")

    def test_proof_valued_definition_with_muted_warnings(self):
        self.write(
            "Lemurs/Unsupported.lean",
            "set_option linter.defProp false\n"
            "set_option warn.sorry false\n"
            "def unsupported : False := by sorry\n",
        )
        self.rejected("unsupported contains sorryAx")

    def test_sibling_theorem_cannot_mask_an_axiom(self):
        self.write(
            "Lemurs/A.lean",
            "axiom same : True\ntheorem usingAxiom : True := same\n",
        )
        self.write("Lemurs/B.lean", "theorem same : True := trivial\n")
        self.rejected(
            "Lemurs.A: declared unexpected axiom same", "duplicate declaration same"
        )

    def test_same_named_theorems_cannot_hide_a_proof(self):
        self.write(
            "Lemurs/A.lean",
            "set_option warn.sorry false\ntheorem same : True := by sorry\n",
        )
        self.write("Lemurs/B.lean", "theorem same : True := trivial\n")
        self.rejected("duplicate declaration same", "Lemurs.A", "Lemurs.B")


if __name__ == "__main__":
    unittest.main()
