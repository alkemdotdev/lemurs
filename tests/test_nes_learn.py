import unittest

from infra import nes_learn as learn

BANK = learn.data("6000")
LATCH = learn.lines("8000:0-2")


def note(program, names=(1, 2, 1, 2)):
    return {"program $8000": 0x4000 | program, "names": names, "register": 0}


def board(writes):
    """$6000 holds a bank of 16 KiB. Address line A1 at $8000 clears its low bit, and A2
    swaps the name tables. Bit 7 of the first write to $6000 stops later ones."""
    bank = mode = 0
    locked = False
    for place, value in writes:
        if place == 0x6000 and not locked:
            bank, locked = value & 3, value >> 7
        elif place >= 0x8000:
            mode = place & 7
    low = bank & 2 if mode & 2 else bank
    return note(low << 4, (1, 1, 2, 2) if mode & 4 else (1, 2, 1, 2))


def play(cases):
    return map(board, cases)


class LearnTests(unittest.TestCase):
    def test_names_the_bits_that_matter(self):
        tables = learn.learn(play, [BANK, LATCH])
        text = {part: learn.describe(*table) for part, table in tables.items()}
        self.assertEqual(text["program $8000 A14"], "[6000.0 A1] 1 for 10")
        self.assertEqual(text["program $8000 A15"], "6000.1")
        self.assertEqual(text["program $8000 A16"], "0")
        self.assertEqual(text["names"], "[A2] 0 gives 01 02 01 02; 1 gives 01 01 02 02")
        self.assertNotIn("register", text)

    def test_reports_an_input_that_nobody_named(self):
        calls = iter(range(10**6))

        def moody(cases):
            return [note((next(calls) % 3 == 0) << 4) for _ in cases]

        names, table = learn.learn(moody, [BANK])["program $8000 A14"]
        self.assertIn("something that is not listed", learn.describe(names, table))

    def test_a_lock_shows_up_as_a_bit_of_the_earlier_write(self):
        tables = learn.learn(
            play, [BANK, learn.data("6000")._replace(bits=tuple("abcdefgh"))]
        )
        names, _ = tables["program $8000 A15"]
        self.assertEqual(names, ["6000.1", "6000.7", "b"])

    def test_registers_keep_the_order_of_their_writes(self):
        self.assertEqual(learn.bank("6").writes(5), [(0x8000, 6), (0x8001, 5)])
        self.assertEqual(learn.fixed("a001=80").writes(0), [(0xA001, 0x80)])
        self.assertEqual(learn.lines("8000:4-5").writes(3), [(0x8030, 0)])
        for bad in ("4000:0", "8000:5-2", "8000:0-15"):
            with self.assertRaises(learn.argparse.ArgumentTypeError):
                learn.lines(bad)

    def test_windows_that_share_a_line_appear_once(self):
        parts = [f"program ${0x8000 + 0x2000 * i:04x} A15" for i in range(4)]
        self.assertEqual(learn.join(parts), "program A15")
        self.assertEqual(learn.join(parts[:2]), "program A15 at $8000 $a000")
        self.assertEqual(
            learn.join(["work $6000", "work $7000", "names"]), "work, names"
        )


if __name__ == "__main__":
    unittest.main()
