import io
import random
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from unittest.mock import patch

from infra import nes_probe as probe

BOARD = probe.Board(324, 2, "Sample", (0x5000, 0x8000, 0xA001), False)
SMALL = probe.SETUPS[0]
CORES = {"mesen": "a", "fceumm": "b"}
STEPS = [probe.Step(((0x8000, 7), (0xA001, 0x80)), 0x8000, 0x5000, 0x1FE8)] * 2


def word(data, place):
    return int.from_bytes(data[place : place + 2], "little")


def rom(kind="banks", setup=SMALL, **options):
    return probe.image(BOARD, setup, kind, STEPS, **options)


def fake(model):
    """Let a function of the engine and the writes so far stand in for the engines."""

    def run(_self, engine, _setup, steps, _noisy=False):
        writes, notes = [], []
        for step in steps:
            writes += step.writes
            notes.append({"program $8000": 0, "names": (1, 2), **model(engine, writes)})
        return notes

    return patch.object(probe.Probe, "run", run)


class CartridgeTests(unittest.TestCase):
    def test_header_names_the_board_and_its_chips(self):
        header = rom(setup=(2048, 512, 8, 32))[:16]
        self.assertEqual(header[:4], b"NES\x1a")
        # 324 is $144. Byte 9 holds the upper digits of 128 and 64 banks.
        self.assertEqual(header[4:12].hex(" "), "80 40 41 48 21 00 09 07")
        self.assertEqual([probe.shift(n) for n in (0, 8, 32)], [0, 7, 9])

    def test_any_bank_starts_the_same_program(self):
        for kind in probe.KINDS:
            data = bytearray(rom(kind)[16 : 16 + 128 * 1024])
            for kib in range(128):
                place = kib * 1024 + probe.NUMBER
                self.assertEqual(word(data, place), 0x4000 | kib)
                data[place : place + 2] = b"\xff\xff"
            block = bytes(data[:2048])
            self.assertEqual(data, block * 64)
            code, nmi, irq = probe.program(kind)
            self.assertEqual(block[0x400 : 0x400 + len(code)], code)
            vectors = [word(block, place) for place in (0x7FA, 0x7FC, 0x7FE)]
            self.assertEqual(vectors, [nmi, 0xF800 + probe.BOOT, irq])
            # The program reads its steps from the place where they begin.
            self.assertEqual(word(code, len(code) - 2), probe.CODE + len(code))

    def test_pattern_rom_is_numbered(self):
        data = rom()
        places = [16 + (128 + kib) * 1024 for kib in range(64)]
        self.assertEqual(
            [word(data, p) for p in places], [0x8000 | n for n in range(64)]
        )

    def test_noise_reaches_only_the_empty_rom(self):
        quiet, noisy = rom(), rom(noisy=True)
        self.assertEqual(quiet[16 : 16 + probe.NUMBER], b"\xff" * probe.NUMBER)
        self.assertGreater(len(set(noisy[16 : 16 + probe.NUMBER])), 200)
        code = slice(16 + 0x400, 16 + 0x400 + len(probe.program("banks")[0]))
        self.assertEqual(quiet[code], noisy[code])

    def test_steps_are_encoded_in_the_order_of_the_program(self):
        table = probe.encode(STEPS[:1], "banks")
        self.assertEqual(table.hex(" "), "02 00 80 07 01 a0 80 00 80 00 50 1f e8 ff")
        self.assertEqual(
            probe.encode(STEPS[:1], "timers").hex(" "), "02 00 80 07 01 a0 80 ff"
        )
        with self.assertRaisesRegex(ValueError, "too many steps"):
            probe.image(BOARD, SMALL, "banks", STEPS * 20)


class PlanTests(unittest.TestCase):
    def test_every_plan_repeats_and_fits(self):
        for kind in probe.KINDS:
            for seed in range(20):
                steps = probe.plan(BOARD, kind, seed)
                self.assertEqual(steps, probe.plan(BOARD, kind, seed))
                probe.image(BOARD, SMALL, kind, steps)
                self.assertTrue(all(0x4020 <= s.look < 0x6000 for s in steps))
        self.assertNotEqual(
            probe.plan(BOARD, "banks", 0), probe.plan(BOARD, "banks", 1)
        )

    def test_a_board_with_bus_conflicts_writes_where_the_rom_is_empty(self):
        board = BOARD._replace(conflicts=True)
        for seed in range(20):
            for step in probe.plan(board, "banks", seed):
                for address, _ in step.writes:
                    self.assertTrue(address < 0x8000 or not address & 0x400)

    def test_a_board_without_constants_still_gets_registers(self):
        steps = [
            s
            for n in range(20)
            for s in probe.plan(BOARD._replace(marks=()), "banks", n)
        ]
        pages = {address >> 12 for s in steps for address, _ in s.writes}
        self.assertLessEqual({5, 6, 8, 0xA, 0xC, 0xE}, pages)


class CompareTests(unittest.TestCase):
    def test_note_names_each_part(self):
        words = [0x4010, 0x4018, 0x4020, 0x4078, 0x6363, 0x7373]
        tiles = [0x8002, 0x8003, 0xC504, 0xC50C, 0x8000, 0x8001, 0x8002, 0x8003]
        data = b"\x52" + b"".join(n.to_bytes(2, "little") for n in words + tiles)
        seen = probe.note(data + bytes([3, 4, 3, 4]), "banks")
        self.assertEqual(seen["program $a000"], 0x4018)
        self.assertEqual(seen["work $7000"], 0x7373)
        self.assertEqual(
            (seen["patterns $0400"], seen["patterns $0800"]), (0x8003, "RAM")
        )
        self.assertEqual(seen["pattern RAM"], (4, 12))
        self.assertEqual((seen["names"], seen["register"]), ((3, 4, 3, 4), 0x52))
        self.assertEqual(probe.note(b"\x01\x0e\x01", "timers"), {"interrupt": 0x10E})
        self.assertEqual(probe.note(b"\x00\x0e\x01", "timers"), {"interrupt": None})

    def test_the_first_difference_tells_power_on_from_a_write(self):
        ours = [{"names": 1, "program $8000": n, "work $6000": 0} for n in (5, 6, 7)]
        theirs = [{**n, "work $6000": 9} for n in ours]
        theirs[1]["program $8000"] = theirs[2]["program $8000"] = 0
        self.assertEqual(
            probe.compare(ours, theirs),
            {"program": (1, "program $8000", True), "work": (2, "work $6000", False)},
        )
        self.assertEqual(probe.compare(ours, ours), {})

    def test_interrupts_may_come_two_loops_apart(self):
        for theirs, same in ((12, True), (13, False), (None, False)):
            self.assertEqual(probe.alike("interrupt", 10, theirs), same)
        self.assertFalse(probe.alike("program $8000", 10, 11))

    def test_shrink_keeps_only_what_the_difference_needs(self):
        rng = random.Random(1)
        steps = [
            probe.Step(tuple((rng.randrange(0x8000, 0x9000), n) for n in range(3)))
            for _ in range(20)
        ]
        first, last = steps[4].writes[1], steps[19].writes[2]

        def still(steps):
            writes = [w for s in steps for w in s.writes]
            return first in writes and last in steps[-1].writes

        found = [s.writes for s in probe.shrink(steps, still)]
        self.assertEqual([w for w in found if w], [(first,), (last,)])


class ReportTests(unittest.TestCase):
    def report(self, model, board=BOARD):
        with fake(model):
            return probe.Probe("exe", CORES, board, "banks").report(seeds=2)

    def test_agreement_takes_one_line(self):
        lines, result = self.report(lambda _engine, _writes: {})
        self.assertEqual(result, "agrees")
        self.assertEqual(lines, ["324.2 Sample, banks: mesen 10/10, fceumm 10/10"])

    def test_cores_that_differ_alike_share_the_smallest_case(self):
        def model(engine, writes):
            decoded = engine == "native" and any(a == 0xA001 for a, _ in writes)
            return {"program $8000": 0x4020 if decoded else 0x4000}

        lines, result = self.report(model)
        self.assertEqual(result, "differs")
        self.assertRegex(
            lines[1],
            r"^  program \$8000 after \$a001=\w\w: native program 32 KiB, "
            r"mesen program 0 KiB, fceumm program 0 KiB$",
        )
        self.assertEqual(len(lines), 2)

    def test_a_refusal_is_neither_agreement_nor_difference(self):
        def model(engine, _writes):
            if engine != "native":
                raise probe.Refused
            return {}

        self.assertEqual(self.report(model)[1], "refused")

    def test_a_program_that_stops_is_reported(self):
        def model(engine, _writes):
            if engine == "native":
                raise probe.Lost("CPU jam")
            return {}

        self.assertIn("  native: CPU jam", self.report(model)[0])

    def test_values_read_like_banks(self):
        shown = [probe.show(v) for v in (0x4010, 0x8003, 0x6363, 7, None, (), (3, 4))]
        self.assertEqual(
            shown,
            [
                "program 16 KiB",
                "patterns 3 KiB",
                "$6363",
                "$07",
                "none",
                "none",
                "03 04",
            ],
        )


class TableTests(unittest.TestCase):
    ROW = (
        'Wiring { name: "A \\"B\\"", mapper: 45, submappers: &[0, 3], '
        "parts: &[Part::A12Counter], marks: &[0x8000, 4128], conflicts: true, x: 1 }"
    )

    def test_each_submapper_becomes_a_board(self):
        boards = probe.parse_table(self.ROW + self.ROW.replace("45", "7"))
        self.assertEqual([str(b) for b in boards], ["7.0", "7.3", "45.0", "45.3"])
        self.assertEqual(boards[0].marks, (0x8000, 0x1020))
        self.assertTrue(boards[0].conflicts)
        with self.assertRaisesRegex(ValueError, "no boards"):
            probe.parse_table("nothing here")

    def test_boards_are_chosen_by_number_submapper_or_range(self):
        boards = probe.parse_table(self.ROW + self.ROW.replace("45", "7"))

        def names(*wanted):
            return [str(b) for b in probe.chosen(boards, wanted)]

        self.assertEqual(names("45.3", "7"), ["7.0", "7.3", "45.3"])
        self.assertEqual(names("8-50"), ["45.0", "45.3"])
        self.assertEqual(len(names()), 4)
        with self.assertRaisesRegex(ValueError, "no board has the number 9"):
            names("9")

    def test_cores_need_a_known_name_and_a_file(self):
        with tempfile.NamedTemporaryFile() as file:
            path = str(Path(file.name).resolve())
            self.assertEqual(probe.library(f"mesen={file.name}"), ("mesen", path))
        argv = ["nes_probe.py", "--core", "other=/dev/null"]
        with patch("sys.argv", argv), redirect_stderr(io.StringIO()) as error:
            self.assertRaises(SystemExit, probe.main)
        self.assertIn("expected mesen", error.getvalue())


if __name__ == "__main__":
    unittest.main()
