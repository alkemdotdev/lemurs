"""Synthetic mutations of a known emulator screen. No console data required."""

import json
import unittest

from record import FIELDS, HERE, SCHEMA, VALIDATOR, validate


class ReadoutTests(unittest.TestCase):
    def setUp(self) -> None:
        self.raw = (HERE / "lean.json").read_bytes()
        self.data = json.loads(self.raw)

    def test_every_possible_byte_for_each_row(self) -> None:
        VALIDATOR.check_schema(SCHEMA)
        for field in FIELDS:
            for value in range(256):
                self.data["readings"][field] = f"{value:02X}"
                valid = field in ("PLP", "RTI") or value in (0, 16)
                self.assertEqual(VALIDATOR.is_valid(self.data), valid, (field, value))
            self.data["readings"][field] = "10"

    def test_hardware_and_emulator_are_distinct(self) -> None:
        with self.assertRaisesRegex(ValueError, "hardware"):
            validate(self.raw, "hardware")
        for start in ("power", "menu", "reset"):
            self.data["profile"].update(
                kind="hardware", model="synthetic", start=start, warmupSeconds=None
            )
            sample = json.dumps(self.data).encode()
            self.assertEqual(validate(sample, "hardware"), self.data["readings"])
            with self.assertRaisesRegex(ValueError, "emulator"):
                validate(sample, "emulator")

    def test_reject_incomplete_and_extra_fields(self) -> None:
        for group in [self.data, self.data["profile"], self.data["readings"]]:
            for key in list(group):
                value = group.pop(key)
                self.assertFalse(VALIDATOR.is_valid(self.data), key)
                group[key] = value
            group["extra"] = None
            self.assertFalse(VALIDATOR.is_valid(self.data))
            del group["extra"]

    def test_reject_malformed_records(self) -> None:
        for before, after in [
            (b"lemurs.readout.v1", b"lemurs.readout.v2"),
            (b"nes.latch", b"nes.other"),
            (b"581fde7b", b"181fde7b"),
            (b"2A03", b"   "),
            (b"2A03", b"\\n"),
            (b"2A03", b"A" * 121),
            (b"power", b"auto"),
            (b"emulator", b"combined"),
            (b": 0,", b": -1,"),
            (b": 0,", b": 5.00000000000000001,"),
            (b": 0,", b": 2147483648,"),
            (b": 0,", b": NaN,"),
            (b": 0,", b": true,"),
            (b'"10"', b"10"),
            (b'"34"', b'"F"'),
            (b'"34"', b'"AB0"'),
            (b'"34"', b'"AB\\n"'),
            (b'"34"', b'"ab"'),
            (b'"34"', b'"GG"'),
            (b'"34"', b'"34", "PLP": "34"'),
        ]:
            with self.subTest(after=after), self.assertRaises(ValueError):
                validate(self.raw.replace(before, after, 1), "emulator")
        with self.assertRaises(ValueError):
            validate(self.raw + b" " * 16384, "emulator")


if __name__ == "__main__":
    unittest.main()
