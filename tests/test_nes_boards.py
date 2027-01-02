import hashlib
import io
import json
import math
import subprocess
import tempfile
import tomllib
import unittest
import zipfile
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from infra import nes_boards as boards
from infra import nes_diagnostics as suite

GLYPHS = {"layout": "packed", "find": "1122334455667788", "at": 8, "chars": " PASX"}
LETTERS = {
    "P": bytes.fromhex("1122334455667788"),
    "A": bytes.fromhex("18243c2424240000"),
    "S": bytes.fromhex("3c20203c04043c00"),
    "X": bytes.fromhex("8142241818244281"),
}
# A font inside an otherwise meaningless image, starting with a blank tile.
IMAGE = b"NES\x1a" + bytes(40) + b"".join(LETTERS.values()) + b"tail"


def screen(text, row=2, column=3):
    """Draw text as ink 1 on backdrop 0."""
    pixels = bytearray(256 * 240)
    for index, char in enumerate(text):
        for y, bits in enumerate(LETTERS.get(char, bytes(8))):
            for x in range(8):
                if bits >> (7 - x) & 1:
                    pixels[(row * 8 + y) * 256 + (column + index) * 8 + x] = 1
    return bytes(pixels)


def seen(text="", **changes):
    return {
        "frames": 100,
        "ram": bytes(2048),
        "picture": screen(text),
        "still_since": 10,
        **changes,
    }


def text_case(**changes):
    return {
        "glyphs": GLYPHS,
        "pass": ["PASS"],
        "fail": ["XXX"],
        "done": ["XXX"],
        **changes,
    }


def case(**changes):
    return {
        "rom": "demo/a.nes",
        "file": "a.nes",
        "sha": hashlib.sha256(IMAGE).hexdigest(),
        "region": "ntsc",
        "frames": 100,
        "verdict": "text",
        "evidence": "author",
        **text_case(),
        **changes,
    }


def args(root, **changes):
    return SimpleNamespace(
        **{"root": Path(root), "engine": "native", "core": None, "timeout": 5} | changes
    )


class ManifestTest(unittest.TestCase):
    def test_every_image_has_one_complete_rule(self):
        rules = tomllib.loads(boards.pinned(*boards.RULES))
        needs = {
            "text": {"glyphs", "pass", "done", "frames", "evidence"},
            "picture": {"picture", "frames", "evidence"},
            "words": {"words", "picture", "rows", "frames", "evidence"},
            "level": {"decibels", "frames", "evidence"},
            "status": {"frames", "evidence"},
            "person": {"why"},
            "blocked": {"why"},
        }
        used = {}
        for group in boards.GROUPS:
            for entry in boards.cases(group):
                with self.subTest(rom=entry["rom"]):
                    program, file = entry["rom"].split("/")
                    self.assertEqual(used.setdefault(program, group), group)
                    rules["program"][program].get("image", {}).pop(file, None)
                    for key in ("title", "author", "license", "origin", "checks"):
                        self.assertTrue(entry[key])
                    missing = needs[entry["verdict"]] - {
                        key for key, value in entry.items() if value is not None
                    }
                    self.assertEqual(missing, set())
                    self.assertIn(entry["region"], {"ntsc", "pal", "dendy"})
                    self.assertIn(
                        entry.get("evidence", "author"),
                        {"console", "author", "documents", "cores"},
                    )
                    url, _ = boards.address(entry)
                    self.assertTrue(url.startswith("https://"))
                    boards.presses(entry.get("pads", ""))
        # Every doubt names a pinned image and gives a reason.
        played = {
            entry["rom"] for group in boards.GROUPS for entry in boards.cases(group)
        }
        for program, images in rules["doubt"].items():
            for file, reason in images.items():
                self.assertIn(f"{program}/{file}", played)
                self.assertTrue(reason)
        # Every rule judges at least one pinned image, and no override is stale.
        self.assertEqual(set(used), set(rules["program"]))
        for program, rule in rules["program"].items():
            self.assertEqual(rule.get("image", {}), {}, program)

    def test_manifest_rejects_unsafe_ambiguous_or_unpinned_rows(self):
        sha = "a" * 64
        self.assertEqual(
            boards.parse_manifest(f"# note\n\n{sha}  demo/a.nes\n"),
            [(sha, "demo", "a.nes")],
        )
        for bad in (
            f"{sha}  ../a.nes",
            f"{sha}  a.nes",
            f"{sha}  demo/b/a.nes",
            f"{sha}  demo/a.exe",
            f"{sha} demo/a.nes",
            f"{'A' * 64}  demo/a.nes",
            f"{sha}  demo/a.nes\n{sha}  demo/a.nes",
        ):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                boards.parse_manifest(bad)
        with self.assertRaisesRegex(ValueError, "expected SHA-256"):
            boards.pinned("boards.sha256", "0" * 64)

    def test_the_release_gate_keeps_its_two_groups(self):
        # nes_matrix.py requires a pass from every case in these groups.
        self.assertEqual(set(suite.GROUPS), {"suite", "sprites"})
        self.assertFalse(set(suite.GROUPS) & set(boards.GROUPS))


class FetchTest(unittest.TestCase):
    def test_raw_files_must_match_their_pin(self):
        source = {"github": "o/r", "commit": "c0"}
        entry = case(source=source, path="a dir", names={"a.nes": "#1.nes"})
        url = "https://raw.githubusercontent.com/o/r/c0/a%20dir/%231.nes"
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            with patch.object(boards, "urlopen", return_value=io.BytesIO(b"no")) as get:
                with self.assertRaisesRegex(ValueError, "demo/a.nes: expected"):
                    boards.fetch(root, [entry])
                self.assertEqual(get.call_args.args[0], url)
            self.assertFalse((root / "demo/a.nes").exists())
            with patch.object(boards, "urlopen", return_value=io.BytesIO(IMAGE)):
                boards.fetch(root, [entry])
            self.assertEqual((root / "demo/a.nes").read_bytes(), IMAGE)
            with patch.object(boards, "urlopen") as get:
                boards.fetch(root, [entry])
                get.assert_not_called()

    def test_archives_yield_only_the_named_member(self):
        data = io.BytesIO()
        with zipfile.ZipFile(data, "w") as archive:
            archive.writestr("../escape.nes", b"bad")
            archive.writestr("x/a.nes", IMAGE)
        data = data.getvalue()
        source = {
            "archive": "https://github.com/o/r/a.zip",
            "sha256": hashlib.sha256(data).hexdigest(),
        }
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder) / "inner"

            def get(_url, timeout):
                return io.BytesIO(data)

            with patch.object(boards, "urlopen", side_effect=get):
                boards.fetch(root, [case(source=source, path="x")])
                with self.assertRaisesRegex(ValueError, "has no y/a.nes"):
                    boards.fetch(root, [case(rom="b/a.nes", source=source, path="y")])
                wrong = {**source, "sha256": "0" * 64}
                with self.assertRaisesRegex(ValueError, "unexpected archive"):
                    boards.fetch(root, [case(rom="c/a.nes", source=wrong, path="x")])
            files = [p for p in Path(folder).rglob("*") if p.is_file()]
            self.assertEqual(files, [root / "demo/a.nes"])

    def test_only_named_hosts_and_bounded_sizes(self):
        with patch.object(boards, "urlopen") as get:
            for url in ("http://github.com/a", "https://example.com/a", "file:///a"):
                with self.assertRaisesRegex(ValueError, "unexpected download host"):
                    boards.retrieve(url, 10)
            get.assert_not_called()
        with (
            patch.object(boards, "urlopen", return_value=io.BytesIO(bytes(11))),
            self.assertRaisesRegex(ValueError, "exceeds 10 bytes"),
        ):
            boards.retrieve("https://github.com/a", 10)


class ScreenTest(unittest.TestCase):
    def test_reads_letters_with_the_font_of_the_image(self):
        table = boards.font(GLYPHS, IMAGE)
        grid = boards.cells(screen("PASS"))
        self.assertTrue(boards.shows(grid, table, "PASS"))
        self.assertTrue(boards.shows(grid, table, " PA"))
        self.assertFalse(boards.shows(grid, table, "PASSX"))
        self.assertEqual(boards.transcript(grid, table), ["   PASS"])

    def test_one_wrong_pixel_breaks_a_letter(self):
        pixels = bytearray(screen("PASS"))
        pixels[2 * 8 * 256 + 3 * 8] ^= 1
        table = boards.font(GLYPHS, IMAGE)
        self.assertFalse(boards.shows(boards.cells(bytes(pixels)), table, "PASS"))

    def test_layouts_and_a_missing_font(self):
        planes = b"".join(
            rows[:4] + bytes(4) + bytes(4) + rows[4:] for rows in LETTERS.values()
        )
        tile = {**GLYPHS, "layout": "tile", "find": "11223344", "at": 16}
        self.assertEqual(boards.font(tile, bytes(16) + planes)["S"], LETTERS["S"])
        # Row y of tile t sits at 64 y + 32 (t odd) + t / 2.
        striped = bytearray(5 * 64)
        for y in range(5):
            striped[64 * y + 33] = LETTERS["S"][y]
        found = boards.font(
            {"layout": "striped", "find": "aa", "at": 320, "chars": " PAS"},
            bytes(striped) + b"\xaa",
        )
        self.assertEqual(found["S"], LETTERS["S"][:5] + bytes(3))
        with self.assertRaisesRegex(ValueError, "does not contain"):
            boards.font(GLYPHS, b"nothing here")


class JudgeTest(unittest.TestCase):
    def text(self, text, changes=None, **view):
        return boards.judge_text(text_case(**changes or {}), IMAGE, seen(text, **view))

    def test_text_needs_the_whole_result_to_stay_on_screen(self):
        self.assertEqual(self.text("PASS"), {"status": "pass"})
        self.assertEqual(self.text("PAS")["status"], "frame-timeout")
        self.assertEqual(self.text("")["status"], "frame-timeout")
        self.assertEqual(self.text("XXX")["status"], "diagnostic-failed")
        self.assertEqual(self.text("PASS XXX")["status"], "diagnostic-failed")
        moving = self.text("PASS", still_since=90)
        self.assertEqual(moving["reason"], "still changing")

    def test_a_finished_screen_without_the_expected_value_fails(self):
        rule = {"fail": [], "done": ["A"], "pass": ["PASS", "AX"]}
        found = self.text("PASS", rule)
        self.assertEqual(found["status"], "diagnostic-failed")
        self.assertEqual(found["missing"], ["AX"])
        self.assertEqual(found["text"], ["   PASS"])

    def test_ram_must_agree_with_the_screen(self):
        rule = {"ram": {"f8": "01"}}
        found = self.text("PASS", rule)
        self.assertEqual(found["status"], "diagnostic-failed")
        self.assertEqual(found["missing"], ["$f8: expected 01, got 00"])
        ram = bytearray(2048)
        ram[0xF8] = 1
        self.assertEqual(self.text("PASS", rule, ram=ram), {"status": "pass"})

    def test_status_byte_needs_a_start_and_never_hides_a_failure(self):
        rule = {"status": True}
        started = [(1, 0), (3, 0x80), (9, 0)]
        self.assertEqual(
            self.text("", rule, status=started), {"status": "pass", "read": "$6000"}
        )
        # Zeroed RAM looks like a pass without the earlier $80.
        for log in ([], [(1, 0)], [(1, 0), (3, 0x80)]):
            self.assertEqual(self.text("", rule, status=log)["status"], "frame-timeout")
        failed = [(3, 0x80), (9, 4)]
        self.assertEqual(
            self.text("PASS", rule, status=failed)["status"], "diagnostic-failed"
        )
        # Without the rule, the byte has no meaning.
        self.assertEqual(self.text("", status=started)["status"], "frame-timeout")
        only = boards.judge_status({}, b"", seen(status=started))
        self.assertEqual(only["status"], "pass")
        self.assertEqual(
            boards.judge_status({}, b"", seen(status=failed))["status"],
            "diagnostic-failed",
        )
        self.assertEqual(boards.judge_status({}, b"", seen())["status"], "no-verdict")

    def test_pictures_match_exactly_within_the_named_rows(self):
        digest = hashlib.sha256(screen("PASS")).hexdigest()
        judge = boards.judge_picture
        self.assertEqual(
            judge({"picture": digest}, b"", seen("PASS"))["status"], "pass"
        )
        self.assertEqual(
            judge({"picture": digest}, b"", seen("PAS"))["status"], "picture-mismatch"
        )
        self.assertEqual(
            judge({"picture": digest}, b"", seen())["status"], "frame-timeout"
        )
        top = {"rows": [0, 8], "picture": hashlib.sha256(bytes(8 * 256)).hexdigest()}
        self.assertEqual(judge(top, b"", seen("PASS"))["status"], "pass")

    def test_words_need_every_value_and_the_same_screen(self):
        rule = {
            "words": {"lines": [2, 262, 262]},
            "picture": hashlib.sha256(screen("PASS")).hexdigest(),
        }

        def judge(lines, text="PASS"):
            ram = bytes(2) + lines.to_bytes(2, "little") + bytes(2044)
            return boards.judge_words(rule, b"", seen(text, ram=ram))

        self.assertEqual(judge(262)["status"], "pass")
        self.assertEqual(judge(262, "PAS")["status"], "picture-mismatch")
        self.assertEqual(judge(312)["missing"], ["lines: expected 262 to 262, got 312"])
        self.assertEqual(judge(0)["status"], "frame-timeout")

    def test_levels_compare_the_first_two_steady_tones(self):
        rate = 6000

        def square(height, seconds):
            return [
                height if (n * 880 // rate) % 2 else -height
                for n in range(int(rate * seconds))
            ]

        quiet = [0] * rate
        samples = [*quiet, *square(3000, 0.5), *quiet]  # a short buzz does not count
        samples += [*square(1000, 2), *quiet, *square(2000, 2), *quiet]
        view = {"samples": samples, "audio_rate": rate}
        found = boards.judge_level({"decibels": [5, 7]}, b"", view)
        self.assertEqual(found["status"], "pass")
        self.assertAlmostEqual(found["decibels"], 20 * math.log10(2), delta=0.05)
        found = boards.judge_level({"decibels": [-1, 1]}, b"", view)
        self.assertEqual(found["status"], "diagnostic-failed")
        one = {"samples": [*quiet, *square(1000, 2)], "audio_rate": rate}
        for view in (
            one,
            {"samples": [], "audio_rate": rate},
            {**one, "samples": quiet},
        ):
            self.assertEqual(
                boards.judge_level({"decibels": [-9, 9]}, b"", view)["status"],
                "no-verdict",
            )


class RunTest(unittest.TestCase):
    def run_case(self, entry, play=None, **options):
        with tempfile.TemporaryDirectory() as root:
            image = Path(root) / "demo/a.nes"
            image.parent.mkdir()
            image.write_bytes(options.pop("image", IMAGE))
            with patch.object(boards, "play_host", side_effect=play) as host:
                row = boards.run_case("exe", args(root, **options), entry)
        return row["status"], host.called, row

    def test_cases_without_a_verdict_never_start_an_engine(self):
        for changes, status in (
            ({"verdict": "person", "why": "listen"}, "not-run"),
            ({"verdict": "blocked", "why": "no BIOS"}, "blocked"),
            ({"sha": "0" * 64}, "hash-mismatch"),
            ({"rom": "demo/missing.nes"}, "input-error"),
        ):
            with self.subTest(status=status):
                found, started, _ = self.run_case(case(**changes))
                self.assertEqual((found, started), (status, False))

    def test_a_doubted_image_never_counts_as_a_failure_or_a_pass(self):
        doubt = "names a board that does not exist"
        seen = {"status": "diagnostic-failed"}
        for judged, status in (
            (seen, "doubted"),
            ({"status": "unsupported"}, "doubted"),
            ({"status": "pass"}, "pass"),
            ({"status": "run-error"}, "run-error"),
        ):
            with patch.object(boards, "judge_case", return_value=judged):
                row = boards.run_case("exe", None, case(doubt=doubt))
            self.assertEqual(row["status"], status)
        self.assertEqual(
            boards.summarize([{"status": "doubted"}])["status"], "incomplete"
        )
        with patch.object(boards, "judge_case", return_value=seen):
            self.assertEqual(boards.run_case("exe", None, case()), seen)

    def test_each_way_to_stop_has_its_own_status(self):
        for error, status in (
            (boards.Unsupported("mapper 24"), "unsupported"),
            (subprocess.TimeoutExpired("x", 1), "process-timeout"),
            (OSError("frame 9: jam"), "run-error"),
        ):
            found, started, row = self.run_case(case(), error)
            self.assertEqual((found, started), (status, True))
            self.assertNotEqual(row["status"], "pass")
        found, _, row = self.run_case(case(), [seen("PASS")])
        self.assertEqual((found, row["frames"]), ("pass", 100))

    def test_a_core_may_play_a_pal_case(self):
        found, started, _ = self.run_case(
            case(region="pal"), [seen("PASS")], engine="mesen", core="lib"
        )
        self.assertEqual((found, started), ("pass", True))

    def test_a_group_passes_only_when_every_case_passes(self):
        def status(*names):
            return boards.summarize([{"status": name} for name in names])

        self.assertEqual(status("pass", "pass")["status"], "pass")
        for missing in ("unsupported", "blocked", "not-run"):
            self.assertEqual(status("pass", missing)["status"], "incomplete")
        for failed in ("diagnostic-failed", "frame-timeout", "no-verdict", "run-error"):
            self.assertEqual(status("pass", "blocked", failed)["status"], "failed")
        self.assertEqual(
            status("pass", "blocked", "pass")["status_counts"],
            {"blocked": 1, "pass": 2},
        )
        self.assertNotEqual(status()["status"], "pass")

    def test_lean_pipe_separates_refusal_from_a_failed_run(self):
        worker = """#!/usr/bin/env python3
import sys, time
size, count = map(int, sys.argv[2:4])
data = sys.stdin.buffer.read()
image, rows = data[:size], data[size:]
if image == b"refuse":
    sys.exit("unsupported mapper 24.0")
if image == b"hang":
    time.sleep(60)
for n in range(1, count + 1):
    if image == b"jam" and n == 3:
        sys.exit("frame 3: jam")
    sys.stdout.buffer.write(f"{n} 8000 0 240 0\\n".encode())
    # Show the pad as a color, and use two kinds of black behind it.
    frame = bytearray([0x0F, 0x1D] * 30720)
    frame[5] = 0x20 if rows[3 * n - 2] else 0x0F
    sys.stdout.buffer.write(bytes([rows[3 * n - 3]]) * 2048 + frame + bytes(61440))
"""
        with tempfile.TemporaryDirectory() as folder:
            exe = Path(folder) / "nes-playback"
            exe.write_text(worker)
            exe.chmod(0o700)
            entry = {"frames": 6, "pads": "4:08:9", "reset": [6], "region": "pal"}
            found = boards.play_lean(exe, entry, b"image", 20)
            self.assertEqual((found["frames"], found["still_since"]), (6, 4))
            self.assertEqual(found["ram"], b"\x01" * 2048)
            self.assertEqual(found["picture"][:7], bytes([0, 0, 0, 0, 0, 1, 0]))
            self.assertEqual(len(set(found["picture"])), 2)
            with self.assertRaisesRegex(boards.Unsupported, "mapper 24"):
                boards.play_lean(exe, entry, b"refuse", 20)
            with self.assertRaisesRegex(OSError, "frame 3: jam"):
                boards.play_lean(exe, entry, b"jam", 20)
            with self.assertRaises(subprocess.TimeoutExpired):
                boards.play_lean(exe, entry, b"hang", 1)

    def test_host_passes_the_whole_rule_and_reads_a_private_report(self):
        entry = case(region="pal", pads="1:08:2", reset=[5, 9], verdict="level")

        def fake(command, **_):
            command = [str(part) for part in command]
            self.assertEqual(
                command[1:-3],
                ["--engine", "nestopia", "--sha256", entry["sha"], "--core", "lib"]
                + ["--any-region", "--option", "nestopia_favored_system=pal"]
                + ["--option", "nestopia_force_system=pal", "--pads", "1:08:2"]
                + ["--reset", "5,9", "--audio", command[-4]],
            )
            self.assertEqual(Path(command[-3]).read_bytes(), IMAGE)
            self.assertEqual(command[-2], "100")
            Path(command[-4]).write_bytes(b"\x01\x00\xff\xff")
            report = {"outcome": "observed", "ram": "00", "picture": "0001"}
            Path(command[-1]).write_text(json.dumps(report))
            return subprocess.CompletedProcess(command, 0, b"PASS", b"")

        options = args("", engine="nestopia", core="lib")
        with patch.object(boards.subprocess, "run", side_effect=fake):
            found = boards.play_host("exe", options, entry, IMAGE, 5)
        self.assertEqual(found["samples"], (1, -1))
        self.assertEqual(found["picture"], b"\0\1")
        silent = subprocess.CompletedProcess([], 1, b"PASS", b"log\nError: frame 9\n")
        with (
            patch.object(boards.subprocess, "run", return_value=silent),
            self.assertRaisesRegex(OSError, "Error: frame 9"),
        ):
            boards.play_host("exe", options, entry, IMAGE, 5)

    def test_our_own_engines_take_the_region_by_name(self):
        def fake(command, **_):
            command = [str(part) for part in command]
            self.assertEqual(command[5:7], ["--region", "dendy"])
            report = {"outcome": "unsupported", "reason": "mapper 24"}
            Path(command[-1]).write_text(json.dumps(report))
            return subprocess.CompletedProcess(command, 0, b"", b"")

        entry = case(region="dendy")
        with (
            patch.object(boards.subprocess, "run", side_effect=fake),
            self.assertRaisesRegex(boards.Unsupported, "mapper 24"),
        ):
            boards.play_host("exe", args("", engine="native"), entry, IMAGE, 5)


class CommandTest(unittest.TestCase):
    def main(self, *argv):
        out = io.StringIO()
        with (
            patch.object(suite.sys, "argv", ["nes_diagnostics.py", *map(str, argv)]),
            redirect_stdout(out),
            redirect_stderr(out),
        ):
            return suite.main(), out.getvalue()

    def test_options_stay_with_the_groups_that_use_them(self):
        for argv in (
            ("roms", "--group", "boards", "--engine", "tetanes"),
            ("roms", "--only", "x"),
            ("roms", "--show"),
            ("roms", "--group", "boards", "--cache", "x"),
            ("roms", "--group", "boards", "--max-frames", "9"),
        ):
            with self.subTest(argv=argv), self.assertRaises(SystemExit) as stop:
                self.main(*argv)
            self.assertEqual(stop.exception.code, 2)

    def test_region_report_describes_the_clock_tests_and_their_inputs(self):
        with tempfile.TemporaryDirectory() as folder:
            exe = Path(folder) / "nes-observe"
            exe.write_bytes(b"binary")
            report = Path(folder) / "report.json"
            with (
                patch.object(suite, "build", return_value=exe),
                patch.object(boards, "run", return_value=[{"status": "pass"}]) as run,
            ):
                code, _ = self.main(
                    folder,
                    "--group",
                    "regions",
                    "--only",
                    "clock-rate/*",
                    "--engine",
                    "native",
                    "--report",
                    report,
                )
            self.assertEqual(code, 0)
            cases = run.call_args.args[2]
            self.assertEqual({c["region"] for c in cases}, {"ntsc", "pal", "dendy"})
            self.assertTrue(all(c["pads"] for c in cases))
            profile = json.loads(report.read_text())["profile"]
            self.assertEqual(profile, "Lemurs native, region per case, FCEUX boot, put-first DMA, inputs per case")

    def test_original_ntsc_report_keeps_its_neutral_profile(self):
        with tempfile.TemporaryDirectory() as folder:
            report = Path(folder) / "report.json"
            with patch.object(
                suite, "run", side_effect=lambda _, r: r.update(status="pass")
            ):
                code, _ = self.main(folder, "--engine", "native", "--report", report)
            self.assertEqual(code, 0)
            self.assertEqual(
                json.loads(report.read_text())["profile"], suite.PROFILES["native"]
            )

    def test_report_keeps_refusals_apart_from_failures(self):
        rows = [
            {"rom": "demo/a.nes", "status": "pass"},
            {"rom": "demo/b.nes", "status": "unsupported", "reason": "mapper 24"},
        ]
        with tempfile.TemporaryDirectory() as folder:
            exe = Path(folder) / "nes-playback"
            exe.write_bytes(b"binary")
            report = Path(folder) / "out/report.json"
            with (
                patch.object(boards, "cases", return_value=[case()]),
                patch.object(boards, "run", return_value=rows),
                patch.object(suite, "build", return_value=exe) as build,
            ):
                code, text = self.main(folder, "--group", "boards", "--report", report)
            build.assert_called_once_with("boards", "lean")
            data = json.loads(report.read_text())
        self.assertEqual(code, 1)
        self.assertIn("incomplete: 1 pass, 1 unsupported, 2 total", text)
        self.assertEqual(data["status"], "incomplete")
        self.assertEqual(data["status_counts"], {"pass": 1, "unsupported": 1})
        self.assertEqual(data["manifest_sha256"], boards.GROUPS["boards"][1])
        self.assertEqual(data["rules_sha256"], boards.RULES[1])
        self.assertNotIn("rom_revision", data)


if __name__ == "__main__":
    unittest.main()
