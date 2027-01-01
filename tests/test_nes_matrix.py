import json
import tempfile
import unittest
from pathlib import Path

from infra import nes_matrix


class RequiredEngines(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for group, total in [("suite", 68), ("sprites", 16), ("coin", 147)]:
            folder = self.root / group
            folder.mkdir()
            field, key = ("tests", "address") if group == "coin" else ("cases", "rom")
            for engine in nes_matrix.LEMURS:
                data = {
                    "engine": engine,
                    "total": total,
                    "passed": total,
                    "status": "pass",
                    "revision": "a" * 40,
                    "dirty": False,
                    field: [{key: str(i), "status": "pass"} for i in range(total)],
                }
                (folder / f"{engine}.json").write_text(json.dumps(data))

    def test_every_engine_must_pass_each_distinct_check(self):
        nes_matrix.check_reports(self.root, nes_matrix.LEMURS)
        for engine in nes_matrix.LEMURS:
            for group in ["suite", "sprites", "coin"]:
                path = self.root / group / f"{engine}.json"
                original = path.read_text()
                field = "tests" if group == "coin" else "cases"
                for outcome in ["unsupported-mapper", "fail", "blocked", "duplicate"]:
                    with self.subTest(engine=engine, group=group, outcome=outcome):
                        report = json.loads(original)
                        if outcome == "duplicate":
                            report[field][1] = report[field][0]
                        else:
                            report[field][0]["status"] = outcome
                        path.write_text(json.dumps(report))
                        with self.assertRaisesRegex(
                            ValueError, f"{engine} did not pass"
                        ):
                            nes_matrix.check_reports(self.root, nes_matrix.LEMURS)
                path.write_text(original)
