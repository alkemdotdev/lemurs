# Play Famicom disks and arcade cartridges

**TL;DR** Give the loader your own Disk System BIOS and a `.fds` file to play a disk, or load a Vs. System or PlayChoice-10 image like any other cartridge.

## Load a disk

The repository has no BIOS. Pass the 8 KiB dump of your own adapter.

| Step | Lean | Rust |
| --- | --- | --- |
| Start with side 1 in the drive | `Console.loadDisk bios image` | `Machine::load_disk(&bios, &image, event-driven)` |
| Eject the disk | `Console.insertSide state 0` | `machine.insert_side(0)` |
| Insert side 2 | `Console.insertSide state 2` | `machine.insert_side(2)` |
| Read back what the game saved | `Cartridge.diskImage state.bus.ppu.cart` | `machine.disk_image()` |

Leave the drive empty for a few pictures between two sides. A game looks for the
empty drive before it reads again. To look at a disk, run

```console
$ cargo run --release -p lemurs-nes-accelerator --example disk-picture -- \
    disksys.rom game.fds 900 picture.ppm 600:2
```

The last argument puts side 2 in the drive at picture 600.

A `.fds` file leaves out the gaps and the checksums of a disk. The loader adds
them, with or without the 16-byte header, and `disk_image` removes them again.

| Part of the track | Length |
| --- | --- |
| Before the first block | 3,538 bytes, from 28,300 bits |
| Between two blocks | 122 bytes, or 60 bytes if the side is too full |
| One side | 77,824 bytes |
| One byte | 149 1/3 CPU cycles |
| One turn | 7.000s |

The wiki gives the lead-in, the gaps, the length of a byte and "about 7 seconds"
for a turn. The length of one side is our assumption.

The model leaves out the refresh watchdog of the adapter's memory (bit 7 of
`$4023`). On the real adapter it interrupts a program that runs for about 3,245
CPU cycles from work RAM alone. The drive never runs out of battery and no disk is
write protected.

## Play a Vs. System cartridge

| Step | Lean | Rust |
| --- | --- | --- |
| Insert a coin for 4 pictures | `Console.setPanel state true false false` | `machine.set_panel([true, false], false)` |
| Press the service button | `Console.setPanel state false false true` | `machine.set_panel([false; 2], true)` |
| Turn DIP switches 1 and 3 on | `Console.setSwitches state 0b101` | `machine.set_switches(0b101)` |
| Name the video chip of an old image | `Cartridge.withVideoChip cart chip` | `machine.set_video_chip(chip)` |

The start buttons sit where a home controller has Select and Start. An NES 2.0
header can seat player 1 at the stick behind `$4017`, and the loader follows it.

Pictures keep their 6-bit color codes. Ask the chip for the colors with
`VideoChip.rgb` in Lean or `machine.video_chip().rgb(code, emphasis)` in Rust. The
answer is empty for a 2C02, which leaves the colors to the television.

An old iNES header cannot name the video chip, so those images start with a 2C03.
A game for another chip then has wrong colors. A game for a 2C05 may show nothing
at all, because that chip swaps `$2000` and `$2001`.

A Vs. DualSystem cartridge needs two consoles with a shared 2 KiB of RAM, which
this model does not have. The loader refuses an NES 2.0 image that asks for them.
