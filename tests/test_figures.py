"""The figure check tells the Ember style from a custom look."""

import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from importlib.util import find_spec
from io import StringIO
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "infra"))

import figures

PLAIN = (
    '<svg xmlns="http://www.w3.org/2000/svg"><title>Speed</title>'
    '<rect width="9" height="9" fill="#ffffff"/></svg>'
)


class FigureTest(unittest.TestCase):
    def test_published_charts_and_the_guide_pass(self):
        charts = [*ROOT.glob("benchmarks/nesemu/example/*/*.svg")]
        charts += ROOT.glob("docs/contributing/ember-*.svg")
        self.assertGreaterEqual(len(charts), 30)
        for chart in charts:
            with self.subTest(chart=chart.name):
                self.assertEqual(figures.differences(chart.read_text(encoding="utf-8")), [])

    def test_a_plain_chart_is_reported_with_the_differences(self):
        found = "; ".join(figures.differences(PLAIN))
        for reason in ("warm paper", "dark sleeve", "stripes", "Fraunces", "white fill"):
            self.assertIn(reason, found)

    def test_a_pull_request_body_is_checked_figure_by_figure(self):
        with tempfile.TemporaryDirectory() as folder:
            body = Path(folder, "body.md")
            Path(folder, "plain.svg").write_text(PLAIN, encoding="utf-8")
            good = ROOT / "docs/contributing/ember-bars.svg"
            Path(folder, "good.svg").write_bytes(good.read_bytes())
            out = StringIO()
            with redirect_stdout(out):
                body.write_text("![Speed](good.svg)\n", encoding="utf-8")
                self.assertEqual(figures.check([str(body)]), 0)
                body.write_text("![Speed](good.svg)\n![Cost](plain.svg)\n", encoding="utf-8")
                self.assertEqual(figures.check([str(body)]), 1)
            self.assertIn("custom", out.getvalue())
            self.assertIn("plain.svg", out.getvalue())
            self.assertIn("Keep a custom look if someone asked for it", out.getvalue())

    @unittest.skipUnless(find_spec("fontTools") and find_spec("PIL"), "needs fonttools and pillow")
    def test_every_kind_of_figure_passes_its_own_check(self):
        with tempfile.TemporaryDirectory() as folder:
            at = Path(folder)
            tone = [("a", 3, "after"), ("b", 1, "empty")]
            drawn = [
                figures.bars(at / "b.svg", "T", "S", [("x", 1, 2), ("y", None, 3)], note="n"),
                figures.ranking(
                    at / "r.svg", "T", "S", [("G", "before", [("x", 2.0)])], 1, "u", "v"
                ),
                figures.flow(at / "f.svg", "T", "S", [("before", "x", ["a", ("b", "bad")])]),
                figures.lanes(at / "l.svg", "T", "S", ["0", "1"], [("x", ["a", "a"])], mark=1),
                figures.parts(at / "p.svg", "T", "S", [("x", tone)], setup="host"),
            ]
            for file in drawn:
                self.assertEqual(
                    figures.differences(file.read_text(encoding="utf-8")), [], file.name
                )


if __name__ == "__main__":
    unittest.main()
