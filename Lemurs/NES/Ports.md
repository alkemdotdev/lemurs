# Controllers and expansion devices for the NES and Famicom

**TL;DR** Choose among 33 devices for the console's four sockets and hand each one a typed input for every picture, in Lean and in both Rust engines.

Two standard pads need nothing from this page. `Console.runFrame` and
`Machine::run_frame` take one byte for each pad, as before.

## Connect a light gun

```rust
use lemurs_nes_accelerator::{Device, Input, Machine, Output};

let mut machine = Machine::load_event_driven(&image)?;
let pads = [Device::Pad, Device::Pad, Device::Empty, Device::Empty];
machine.connect(Device::suggested(&image).unwrap_or(pads))?;

let gun = Input::Gun { aim: Some((128, 60)), trigger: true, buttons: 0 };
let frame = machine.play(&[Input::Buttons(8), gun, Input::Idle, Input::Idle], Output::Full)?;
```

`Device::suggested` reads the [default expansion device][header] in byte 15 of
an NES 2.0 header. It returns `None` if the header names nothing that we model.
A movie or a caller can always choose its own devices. No game name or digest
decides.

In Lean, `Console.connect` takes the same devices and `Console.press` takes the
inputs before each `Console.runFrame state 0 0`.

| Socket | Place | Registers |
| ---: | --- | --- |
| 0 | Controller port 1 | D0, D3 and D4 of `$4016` |
| 1 | Controller port 2 | D0, D3 and D4 of `$4017` |
| 2 | Famicom expansion port, or the first socket of an adapter | D1 of `$4016`, D0 to D4 of `$4017` |
| 3 | Second socket of an adapter or of an Arkanoid II controller | D1, D3 and D4 of `$4017` |

Socket 1 is always `$4017`. Player 1 of some Vs. System games sits there.

`Device::sockets` lists where a plug fits. A wrong place or an input that does
not fit is an error and changes nothing.

## Choose an input

| Input | Devices |
| --- | --- |
| `Buttons`, named by `Device::buttons` | Standard pad, Famicom pad II with its microphone, Super NES pad, Virtual Boy pad, Famicom Network pad, TV-NET pads, Hori Track, Pachinko, Power Pad, Family Trainer, Tap-tap Mat, Top Rider, Party Tap, Mahjong, Konami Hyper Shot, Exciting Boxing, Four Score, Hori 4 Players Adapter, port test, Arkanoid II prototype |
| `Keys`, named by `Device::keys` | Family BASIC keyboard, Subor keyboard, Doremikko piano |
| `Gun` | Zapper, Bandai Hyper Shot, Vs. Zapper, City Patrolman gun |
| `Knob` | Arkanoid controller |
| `Motion` | Super NES Mouse, Subor Mouse |
| `Stylus` | Oeka Kids tablet |
| `Barcode` | Barcode Battler |
| `Idle` | Turbo File and Battle Box, or hands off any device |

Two pads on the Famicom's expansion port are `Pad` in sockets 2 and 3. A level on
the microphone lasts one picture, so alternate it to blow. Read and load the
memory of a Turbo File or a Battle Box with `Machine::storage`.

## How a light gun sees

The video chip reports each pixel within 3 pixels of the target. Its color
decides for how long the sensor stays on. A white screen keeps it on for
26 scanlines, as [Zap Ruder measured][zapper]. Rust draws every row while a gun is
connected, and returns only the rows that you ask for. `Output::State` therefore
saves no time.

## What the pages leave open

- **Arkanoid.** One count takes 24 CPU cycles, so the longest conversion takes
  the 7ms that the page gives. A short second strobe restarts the count and returns a low value.
- **City Patrolman.** The header names this gun, and no page describes it. Its wires
  come from the program, which reads X, Y and the trigger one bit at a time. Aim away from
  the screen to reload.
- **Exciting Boxing.** A punch reads 0. The game's own table accepts nothing else.
- **Oeka Kids.** D2 falls after a rising clock. The page's text says so and its
  diagram says the opposite. Anpanman to Oekaki Shiyou!! draws with it. Our tablet
  answers at once.
- **Hori Track.** It answers on `$4016`. Operation Wolf ignores it on `$4017`,
  which the page's table of pins names.
- **Subor keyboard.** NESdev has no page for the matrix. We use the table in
  [nocash's notes][everynes]. Two programs type every letter and digit from it.
- **Doremikko.** A falling OUT0 selects the next row. No game has confirmed it yet.
- **First Famicom.** It clocks a pad on every cycle of a repeated read. We follow
  the NES-001 and the AV Famicom, which clock it once.

Miracle Piano, Power Glove, U-Force, RacerMate, the tape recorder, PS/2 devices
and the unlicensed keyboards have no model. The 3D glasses and R.O.B. send
nothing, so standard pads are enough.

## Check a device

```sh
lake build Lemurs.NES.PortsTests nes-litmus
cargo test --release --locked -p lemurs-nes-accelerator ports
LITMUS_LEAN=/tmp/litmus cargo test --release --locked -p lemurs-nes-accelerator --test ports
```

1. [PortsTests.lean](PortsTests.lean) compares the order of the bits with each page.
2. Lean runs every device through [random steps](Accelerator/Ports.lean) and a
   [Rust test](crates/accelerator/src/ports/vectors.rs) repeats them.
3. [Random programs](crates/accelerator/tests/ports/) strobe and read the ports
   during sample DMA, sprite DMA and light. Lean, the native engine and the event-driven
   engine have to agree on RAM, clocks and pixels.

[header]: https://www.nesdev.org/wiki/NES_2.0#Default_Expansion_Device
[zapper]: https://www.nesdev.org/wiki/Zapper
[everynes]: https://problemkaputt.de/everynes.htm#controllerstypewriterkeyboards
