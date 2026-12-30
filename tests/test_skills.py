"""Exercise the same checks contributors run, using a tiny temporary project."""

import tempfile
import unittest
from pathlib import Path

from infra.skills import sync


class SkillTest(unittest.TestCase):
    source = Path(".agents/skills/lemurs-demo/SKILL.md")
    detail = source.parent / "references/steps.md"
    copy = Path(".claude/skills/lemurs-demo/SKILL.md")

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        files = {
            Path("AGENTS.md"): f"[Demo]({self.source.as_posix()})",
            Path("CLAUDE.md"): "@AGENTS.md\n",
            Path("GEMINI.md"): "@./AGENTS.md\n",
            self.source: (
                '---\nname: lemurs-demo\ndescription: "Try the example."\n---\n'
                "[Steps](references/steps.md#run) and [source](https://example.org/).\n"
            ),
            self.detail: "# Run\n",
        }
        for path, text in files.items():
            (self.root / path).parent.mkdir(parents=True, exist_ok=True)
            (self.root / path).write_text(text, encoding="utf-8")
        self.tracked = set(files)

    def generate(self):
        self.assertEqual(sync(self.root, self.tracked, write=True), [])
        self.tracked.add(self.copy)

    def test_both_paths_resolve_to_one_reference(self):
        self.generate()
        body = (self.root / self.copy).read_text(encoding="utf-8")
        self.assertIn(
            "[Steps](../../../.agents/skills/lemurs-demo/references/steps.md#run)", body
        )
        self.assertIn("[source](https://example.org/)", body)
        (self.root / self.detail).write_text("# Run\nTry a second case.")
        self.assertEqual(sync(self.root, self.tracked), [])

    def test_stale_or_unstaged_copy_cannot_pass(self):
        self.generate()
        self.assertTrue(sync(self.root, self.tracked - {self.copy}))
        dest = self.root / self.copy
        dest.write_text("My change")
        self.assertTrue(sync(self.root, self.tracked))
        self.assertTrue(sync(self.root, self.tracked - {self.copy}, write=True))
        self.assertEqual(dest.read_text(), "My change")
        self.generate()
        self.assertEqual(sync(self.root, self.tracked), [])

    def test_dangling_reference_and_obsolete_adapter(self):
        self.generate()
        self.assertTrue(sync(self.root, self.tracked - {self.detail}))
        (self.root / "AGENTS.md").write_text("No game check")
        self.assertTrue(sync(self.root, self.tracked))
        self.assertTrue(
            any("obsolete" in s for s in sync(self.root, self.tracked - {self.source}))
        )

    def test_invalid_source_cannot_generate_an_adapter(self):
        source = self.root / self.source
        source.write_text(source.read_text().replace("lemurs-demo", "lemurs-other"))
        self.assertTrue(sync(self.root, self.tracked, write=True))
        self.assertFalse((self.root / self.copy).exists())

    def test_root_imports_point_to_the_same_file(self):
        self.generate()
        for name in ("GEMINI.md", "CLAUDE.md"):
            with self.subTest(name=name):
                p = self.root / name
                original = p.read_text()
                p.write_text("@missing.md")
                self.assertTrue(sync(self.root, self.tracked))
                p.write_text(original)
