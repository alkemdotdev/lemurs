# Identify Super Mario Bros. (World) for NES

**TL;DR** Run `cargo lemurs identify "$SMB1_ROM"` to check a local cartridge before replaying World 1-1.

Set `SMB1_ROM` to the path of your image. Run the command from the
workspace root or a game directory. Relative paths start at your current
directory. The filename and extension do not affect the match.

```console
$ cargo lemurs identify "$SMB1_ROM"
Super Mario Bros. (World): exact file match (mapper 0)
```

Both the identifier and the [Lean replay](LeanReplay.md) use
[cartridge.json](cartridge.json). The game image stays local.

| Observation | Result |
| --- | --- |
| All 40,976 bytes match, including the 16-byte header | Report the game and mapper |
| Only the 40,960 bytes of program and graphics match | Reject the changed header or trainer |
| The program or graphics differ | Reject the unknown revision |
| Two game manifests claim the same file | Report a duplicate |

## How discovery works

The [NES reader](../../crates/cartridge/src/lib.rs) looks for
`cartridge.json` directly inside each NES game directory. Each descriptor
gives a name, mapper number and two lowercase SHA-256 values. The file
digest covers the entire image. The payload digest covers program and
graphics bytes after the header and any 512-byte trainer.

The reader accepts the standard layout of [iNES](https://www.nesdev.org/wiki/INES)
and the linear-size subset of [NES 2.0](https://www.nesdev.org/wiki/NES_2.0).
It rejects ambiguous legacy headers, extra data, exponent sizes and
unsupported console types. This bounds the file read before allocating its
contents. The [Lean cartridge model](../../Cartridge.lean) separately
decides which boards and hardware features it can run.

To repeat the public checks without a cartridge, run
`cargo test --locked -p lemurs-nes-cartridge` and
`cargo test --locked -p lemurs-cli --test identify`.

To time a complete World 1-1 recording, see [the local stage grader](Stage.md).
