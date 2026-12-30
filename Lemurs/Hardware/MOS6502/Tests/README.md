# Compare NMOS 6502 and NES 2A03 instruction traces

**TL;DR** Run `cargo lemurs difftest smoke` to check one complete bus trace for every opcode byte on both CPU profiles.

## Pick an observation

| Command after `cargo lemurs difftest` | What must agree |
| --- | --- |
| `smoke` | 512 pinned cases, full registers, final memory and every bus access |
| `vectors --fetch` | Download any missing files and check all 5,120,000 cases |
| `vectors DIR` | Check the existing files in `DIR` offline |
| `vectors DIR --level instruction` | Registers and final memory |
| `vectors DIR --level cycle --field address --field direction` | Ordered addresses, access directions and cycle count |
| `random --seed 24 --steps 256 --programs 16` | Every instruction boundary against TetaNES 1.0.0 |
| `random --seed 24 --field pc --field c` | Program counter and carry flag only |

Explicit field selections replace the default set. The runner always checks
that the trace is complete and the CPU halts only where expected. It prints
the selection with the result. The input sent to [Lean](../Oracle.lean)
contains initial state, RAM and instruction count. Rust keeps the expected
answers separate.

Vector fields are `pc`, `s`, `a`, `x`, `y`, `p`, `ram` and `cycles`.
At cycle level you can also select `address`, `data` and `direction`.
Selecting a bus field requires matching lengths so a missing read fails.
The checker reads final values from model memory, independently of the
logged writes.

## Replay generated programs

```sh
cargo lemurs difftest random --seed 24 --programs 1024 --steps 1024
cargo lemurs difftest random --seed 24 --programs 1 --steps 1
```

The first program uses the specified 64-bit seed. Each subsequent program
adds 1 with wrapping. A mismatch reports the seed, instruction number,
PC, opcode, differing values and a command ending at the first bad step.

The [generator](../../../NES/crates/cpucheck/src/programs.rs) builds short
original NROM programs. It favors byte boundaries and mixes forward and
backward branches, bounded loops, nested subroutines, stack wrapping,
zero-page pointer wrapping, indexed page crossings and read-modify-write
instructions. Seed 24 starts with a taken branch across a page.

The default comparison uses PC, SP, A, X, Y, six physical flags, cycles
per instruction and 2 KiB of work RAM. Select individual flags with
`c`, `z`, `i`, `d`, `v` or `n`. The generator keeps accesses in program
memory and ordinary work RAM. It exercises a subset of documented instructions.
Use the vectors to compare exact read and write order. Device effects and
interrupt timing need separate tests.

## Fetch only the cases you want

Check indirect JMP on the NES first. This downloads one 4,736,767-byte
file and checks 10,000 cases. Repeat without `--fetch` to run offline.

```sh
cargo lemurs difftest vectors --fetch --profile nes6502 --opcode 6c
cargo lemurs difftest vectors --profile nes6502 --opcode 6c
```

For NMOS decimal arithmetic, use `--profile 6502 --opcode 69` for ADC or
`--profile 6502 --opcode e9` for SBC. Both profiles treat all 64KiB as RAM.

| Selection | Files | Cases |
| --- | ---: | ---: |
| One opcode on one profile | 1 | 10,000 |
| One profile | 256 | 2,560,000 |
| Both profiles | 512 | 5,120,000 |

### Run the full collection

The full set occupies 2.015GiB. We keep [512 smoke cases](smoke.jsonl)
and a [SHA-256 manifest](sha256.txt) in Git. That keeps a normal checkout
small and lets contributors fetch individual opcodes without a submodule.

```sh
cargo lemurs difftest vectors --fetch
cargo lemurs difftest vectors .local/vectors --jobs 4
```

- The default directory is `.local/vectors` under the current directory.
  Pass an existing corpus directory to reuse it.
- `--fetch` uses curl to download missing selected files from the
  [pinned revision](https://github.com/SingleStepTests/65x02/tree/2f6980a2d95757486c7bee24355c360e40e2a224).
  After an interruption, repeat the command. Only missing files need a download.
- Each run checks the exact bytes it sends to the parser. A failed download
  never becomes a cache entry. A digest mismatch stops that file’s check and
  preserves the original. Move it aside before retrying with `--fetch`.

The smoke set contains the first case from each file in manifest order,
with whitespace normalized. The upstream data is [MIT licensed](LICENSE.txt),
copyright Thomas Harte et al. CI uses this offline subset and 16 fixed
programs of 256 instructions each.

## Read the evidence

| Reference | Observed on 2026-12-30 | Limit |
| --- | ---: | --- |
| SingleStepTests NMOS 6502 | 2,560,000 cases passed | Fixed flat RAM and deterministic unstable-opcode choices |
| SingleStepTests NES 2A03 | 2,560,000 cases passed | No mapped devices |
| TetaNES with seed 24 | 1,024 programs × 1,024 instructions passed | Instruction boundaries |
| [Klaus Dormann](../Functional.md) | 30,646,177 instructions to the success loop | NMOS functional test |
| [nestest](../../../NES/Nestest.md) | 8,991 matching log rows | 8,990 complete intervals |

Keep the references independent. Reproduce every disagreement, save a small
example, and record which side each source supports. A matching suite covers
its cases. Exact timing claims for a console revision require hardware
observations, especially for unstable opcodes, interrupt races and DMA.
