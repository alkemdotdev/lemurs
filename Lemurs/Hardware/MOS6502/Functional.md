# Run Klaus Dormann’s NMOS 6502 functional test

**TL;DR** The shared Lean CPU passed the pinned test after 30,646,177 instructions, including the final jump back to `$3469`.

## Repeat the run

Run this command from the repository root with Lean, `curl` and `shasum`.
CI runs the same command.

```sh
lake exe mos6502-functional --fetch
```

On the first run, [the checker](Functional.lean) downloads the pinned
64KiB image from [Klaus Dormann’s repository][upstream]. It verifies
the length and SHA-256 before saving the file in
`.local/functional/<sha256>/6502_functional_test.bin`. Git ignores this
cache. Later runs work offline and verify the cached bytes every time.
If verification fails, inspect the cached file and move it aside before
retrying. The checker never replaces an existing file.

To use your own copy without downloading anything, pass its path.

```sh
lake exe mos6502-functional path/to/6502_functional_test.bin
```

Both modes hash the same 65,536 bytes the CPU loads into writable RAM.
The [upstream source][source] identifies this test as GPL-3.0-or-later.
Lemurs keeps the image upstream with [its license][license] and source.

```text
NMOS 6502 passed at $3469 after 30646177 instructions (SHA-256 fa12bfc761e6f9057e4cc01a665a7b800ff01ae91f598af1e39a1201d01953fd)
```

## Read the result

Each run starts [the shared CPU](Step.lean) in NMOS mode at `$0400` with
A, X and Y zero, SP set to `$FD` and P set to `$24`. The runner loads the
image at `$0000` and supplies no external interrupts.

[Dormann’s assembler listing][listing] marks completion by storing `$F0`
at `$0200` before the jump at `$3469`. The runner requires both the marker
and one instruction that starts and ends at `$3469`. A jam, a self-loop
elsewhere or 40,000,000 instructions without success fails the run.
The build checks these cases with small synthetic programs, including
one that reaches `$3469` with no instructions left to execute the jump.

This replay exercises documented NMOS instructions and addressing modes.
The decimal tests use valid BCD operands and ignore the N, V and Z flags.
The result does not establish cycle accuracy, unofficial opcode behavior,
external interrupt handling or NES 2A03 arithmetic.

[listing]: https://raw.githubusercontent.com/Klaus2m5/6502_65C02_functional_tests/7954e2dbb49c469ea286070bf46cdd71aeb29e4b/bin_files/6502_functional_test.lst
[upstream]: https://github.com/Klaus2m5/6502_65C02_functional_tests/tree/7954e2dbb49c469ea286070bf46cdd71aeb29e4b
[source]: https://github.com/Klaus2m5/6502_65C02_functional_tests/blob/7954e2dbb49c469ea286070bf46cdd71aeb29e4b/6502_functional_test.a65#L3-L9
[license]: https://github.com/Klaus2m5/6502_65C02_functional_tests/blob/7954e2dbb49c469ea286070bf46cdd71aeb29e4b/license.txt
