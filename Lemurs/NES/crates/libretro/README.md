# Lemurs NES for libretro

**TL;DR** Build one library to play NES games on the Lemurs event-driven engine in RetroArch or any other libretro frontend.

```console
$ cargo build --profile libretro -p lemurs-nes-libretro
$ cp target/libretro/liblemurs_libretro.so ~/.config/retroarch/cores/lemurs_libretro.so
$ retroarch -L ~/.config/retroarch/cores/lemurs_libretro.so game.nes
```

On macOS the library ends in `.dylib`. On Windows it is `lemurs_libretro.dll`.

## What works

| Feature | Behavior |
| --- | --- |
| Cartridges | Every board in the [support table](../../Boards/Support.md), from iNES and NES 2.0 files. A refused file names what its header asks for. |
| Consoles | NTSC, PAL and Dendy at their own speed, and Vs. System with its arcade colors. L inserts a coin and R is the service button. |
| Disks | `.fds` files with your own `disksys.rom` in the system directory. Swap sides from the frontend's disk menu. A written disk goes to `NAME.lemurs.fds` in the save directory. |
| Picture | 256 px × 240 px in 32-bit or 16-bit color. Crop the edges, decode a composite signal or read `lemurs.pal` from the system directory. |
| Sound | 48 kHz stereo through the three filters of an NES, or the plain DAC level. |
| Controllers | Two or four pads, Zapper, Arkanoid controller, Power Pad and Super NES Mouse. Automatic follows the cartridge header. Turbo sits on X and Y. |
| Save states | Save, load, rewind, run-ahead and netplay. A state only loads into the same game and region with the same controllers. |
| Cheats | Game Genie codes, `AAAA:VV` and `AAAA?CC:VV`. |
| Memory | Battery saves, work RAM and a memory map for achievements. |
| Skipped output | The engine draws nothing if the frontend asks for no picture. |

Flash chips and serial memories start empty each time. Vs. System switches stay
off. The core does not read keyboards, tablets, barcodes or a microphone yet.

## How it fits together

- [`console.rs`](src/console.rs) holds the game and all behavior in safe Rust.
- [`lib.rs`](src/lib.rs) exports the C functions and [`frontend.rs`](src/frontend.rs) calls back.
  All unsafe code is in these two files.
- [`controllers.rs`](src/controllers.rs) turns buttons into device inputs. Two standard pads skip it.
- [`options.rs`](src/options.rs) lists each setting once. Old and new frontends get the same list.

A frontend may keep a pointer to RAM and use it between frames. The core gives
it a copy and carries changes both ways. Nothing is copied until a frontend asks.

## Compare it with other cores

[Bloodnes](https://github.com/AZHenley/bloodnes) times emulators on 50 games with its own small host.
[`contest.py`](contest.py) runs that host and those inputs on any cores. Supply
a Bloodnes checkout, `libretro.h` and your own cartridges. If you have built
Bloodnes there, it takes part too.

```console
$ python3 contest.py --bloodnes ~/bloodnes --include ~/libretro-common/include \
    --games ~/cartridges --core lemurs_libretro.so --core fceumm_libretro.so
```

It names each game that it cannot find and each one that a core refuses. Means
cover only the games that every core played, so they are comparable with each
other and not with a table of all 50.
