# Check sprite zero and sprite overflow on the Lean NES

**TL;DR** The Lean NES passed 11 sprite-zero tests and 5 sprite-overflow tests, including a check of all 384 pixels in each result label.

## Reproduce the run

Run `python3 infra/nes_diagnostics.py --fetch --group sprites` for a
temporary copy of all 16 pinned public tests.

### Keep a local copy

From the repository root, download Shay Green’s
[sprite-zero tests][hit] and [sprite-overflow tests][overflow] into an
ignored directory. The [manifest](Tests/sprites.sha256) pins the SHA-256
of each complete iNES file. Keep the ROMs outside Git.

```sh
(
  set -eu
  revision=95d8f621ae55cee0d09b91519a8989ae0e64753b
  base="https://raw.githubusercontent.com/christopherpow/nes-test-roms/$revision"
  while read -r digest name; do
    curl --fail --silent --show-error --location --create-dirs \
      --output ".local/roms/$name" "$base/$name"
  done < Lemurs/NES/Tests/sprites.sha256
)
uv run infra/nes_diagnostics.py .local/roms --group sprites
```

The batch runner starts each test on a fresh NTSC console with both
controllers neutral. Each series runs in order because later tests rely on
earlier ones. Read the results in `.local/nes-sprites.json`. These cases are
separate from the [68 diagnostics that report through cartridge RAM](Diagnostics.md).

Run one case with its exact manifest path. An optional final argument sets
a positive frame limit. The default is 3,600 frames.

```console
$ lake exe nes-sprites .local/roms sprite_hit_tests_2005.10.05/01.basics.nes
PASS sprite_hit_tests_2005.10.05/01.basics.nes 34f code=$01 PASSED 384 pixels checked
```

A limit of `1` makes this example time out. A timeout, incorrect file,
failed test or pixel mismatch returns exit status 1. Invalid arguments
return 2.

## Read the result

The [sprite-zero reporter][hit-result] and [overflow reporter][overflow-result]
write the result code to CPU RAM at `$00F8`. Both use `$01` for success.
Their [sprite-zero console][hit-console] and [overflow console][overflow-console]
draw the result at tile column 2, row 6.

The [checker](SpriteDiagnostics.lean) samples the first instruction boundary
after the visible picture ends. It requires all four observations.

1. The 30 nametable bytes starting at `$20C2` read `PASSED` followed by
   spaces on two consecutive frames.
2. On the second frame, CPU RAM at `$00F8` reads `$01`.
3. On that frame, the rectangle from (16, 48) through (63, 55) matches the
   six letters in pattern memory. Each letter has an empty low plane and
   both clear and set bits in its high plane. The expected colors are `$0F`
   for the background and `$30` for the lettering, with no emphasis.
4. The 384 color bytes in that rectangle match a SHA-256 digest derived
   directly from the fonts in all 16 original files. This catches a bad
   font upload even if the renderer faithfully draws the corrupted letters.

The tests exercise clipping, flips, sprite height, collision timing and
the diagonal overflow scan. The pixel check covers the result label.
It cannot establish that the rest of the picture matches a physical NES.

## Reproduce the label without running the emulator

Both test consoles load 59 characters starting at ASCII space. Each
character has 8 rows. The leftmost pixel uses the high bit of its row.
Read the font pointer from the two immediate loads before the character
loop in `init_console`. The 16KiB program repeats at `$C000`.

Run this from the same directory as the batch command. It prints
`a5e03be9daf906eaf240b20b327e866671159cebd1b7464d6afe9e57dec54b89`.

```python
from hashlib import sha256
from pathlib import Path

labels = set()
for line in Path("Lemurs/NES/Tests/sprites.sha256").read_text().splitlines():
    digest, name = line.split()
    rom = (Path(".local/roms") / name).read_bytes()
    assert sha256(rom).hexdigest() == digest
    loop = bytes.fromhex("a0 00 a9 3b 85 f2")  # LDY #0, LDA #59, STA $F2
    assert rom.count(loop) == 1
    i = rom.index(loop)
    address = rom[i - 7] | (rom[i - 3] << 8)
    start = 16 + address % 16384
    font = rom[start:start + 59 * 8]
    labels.add(bytes(
        0x30 if font[(letter - 32) * 8 + y] & (0x80 >> x) else 0x0f
        for y in range(8) for letter in b"PASSED" for x in range(8)
    ))

assert len(labels) == 1
print(sha256(labels.pop()).hexdigest())
```

[hit]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/sprite_hit_tests_2005.10.05/readme.txt
[overflow]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/sprite_overflow_tests/readme.txt
[hit-result]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/sprite_hit_tests_2005.10.05/source/runtime/validation.a
[overflow-result]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/sprite_overflow_tests/source/validation.a
[hit-console]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/sprite_hit_tests_2005.10.05/source/runtime/console.a
[overflow-console]: https://github.com/christopherpow/nes-test-roms/blob/95d8f621ae55cee0d09b91519a8989ae0e64753b/sprite_overflow_tests/source/console.a
