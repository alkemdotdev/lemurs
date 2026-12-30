# Check the NES 2A03 against nestest

**TL;DR** The shared Lean CPU matched all 8,991 instruction boundaries in the pinned nestest log and finished with both error codes clear.

## Repeat the run

Run these commands from the repository root with Lean and `shasum` on your path.
The optional test keeps both files in the ignored `.local/` directory.

```sh
mkdir -p .local/nestest
rev=95d8f621ae55cee0d09b91519a8989ae0e64753b
base="https://raw.githubusercontent.com/christopherpow/nes-test-roms/$rev/other"
curl -fLsS "$base/nestest.nes" -o .local/nestest/nestest.nes
curl -fLsS "$base/nestest.log" -o .local/nestest/nestest.log
lake exe nestest .local/nestest/nestest.nes .local/nestest/nestest.log
```

[The checker](Nestest.lean) verifies both files before starting the CPU.
Keep the original header and line endings.

| File | Size | SHA-256 |
| --- | ---: | --- |
| [nestest.nes][rom] | 24,592 bytes | `f67d55fd6b3cf0bad1cc85f1df0d739c65b53e79cecb7fea8f77ec0eadab0004` |
| [nestest.log][log] | 859,167 bytes | `442c4dd5539c7e88b3fd73c7b732a7eadbd22b47c2cd9e58397ef147f64f6f8f` |

```text
nestest matched 8991 rows (PC, opcode, A, X, Y, P, SP, CYC), $02=$03=00
```

## What each row checks

[Kevin Horton's automation instructions][guide] set the entry point to
`$C000` and put failure codes in RAM at `$02` and `$03`. We start the
[shared executor](../Hardware/MOS6502/Step.lean) in NES mode with zeroed
RAM. We take A, X and Y at zero, P at `$24`, SP at `$FD` and the initial
clock at 7 CPU cycles from the first log row. We skip reset and supply
no external interrupts.

Before each instruction the checker compares PC, the opcode at PC, A, X,
Y, SP, the full P byte and the cumulative CPU cycle count. P includes
all six physical flags. The log sets bit 5 and clears bit 4. Each bus
read or write advances the clock once. The first difference stops the
run and identifies the row.

The log covers 225 distinct opcode bytes, including 76 marked with an
asterisk. Its last row precedes the `RTS` at `$C66E` on CPU cycle 26,554.
That gives 8,990 intervals to check. The runner executes this last return
and requires both error codes to be zero. The log supplies no subsequent
registers or clock reading.

## What the bus models

The pinned image has a 16-byte header and one 16 KiB [NROM-128][nrom]
program bank mapped at both `$8000` and `$C000`. The checker ignores the
graphics bank. It mirrors [2 KiB of RAM][ram] through `$1FFF` and accepts
the five audio writes to `$4015`, `$4004`, `$4005`, `$4006` and `$4007`
in that order. They consume cycles without producing sound. Any other
access outside the RAM and ROM map, a ROM write or a CPU jam fails the run.

This comparison omits the log's memory annotations and graphics timing.
Agreement at instruction boundaries cannot establish individual bus
transfers, interrupt timing or behavior on physical hardware.

[rom]: https://raw.githubusercontent.com/christopherpow/nes-test-roms/95d8f621ae55cee0d09b91519a8989ae0e64753b/other/nestest.nes
[log]: https://raw.githubusercontent.com/christopherpow/nes-test-roms/95d8f621ae55cee0d09b91519a8989ae0e64753b/other/nestest.log
[guide]: https://raw.githubusercontent.com/christopherpow/nes-test-roms/95d8f621ae55cee0d09b91519a8989ae0e64753b/other/nestest.txt
[nrom]: https://www.nesdev.org/wiki/NROM
[ram]: https://www.nesdev.org/wiki/CPU_memory_map
