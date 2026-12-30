# NTSC NES clock and vertical blanking

**TL;DR** This NTSC model checks the CPU and picture clock rates, frame lengths and vertical blanking events under a caller-supplied schedule.

## What this model covers

| Component | What Lean checks | What the caller supplies |
| --- | --- | --- |
| CPU and picture processor (PPU) | The number of master ticks between edges | Initial phase of each clock |
| PPU scan | Dot, scanline, frame parity and the short odd frame | Initial position and rendering state |
| Vertical blanking | Flag changes, status reads and interrupt requests | Order of ticks, reads and CPU samples |

This is a timing model for those three questions. It does not run CPU
instructions, generate pixels or schedule the audio unit, DMA, cartridge
interrupts or controller reads. The frame-length proof assumes rendering
stays constant. A mid-frame change needs a separate trace.

## Count the edges

| Event | When it happens in the model |
| --- | --- |
| One PPU dot | Every 4 master ticks |
| One CPU edge | Every 12 master ticks |
| Start of vertical blanking | Arrival at scanline 241, dot 1 |
| Clear vertical blanking and sprite flags | Arrival at scanline 261, dot 1 |
| End of an odd frame with rendering enabled | Scanline 261, dot 339 jumps to scanline 0, dot 0 |

[`ClockPhases`](Clock.lean) counts the master ticks since each device's last
edge. For example, `{ ppu := 3, cpu := 10 }` puts the PPU one tick from
its next edge and the CPU two ticks away. The model checks all 48 starting
phase pairs. The caller supplies the starting phases and frame parity.
[PPUClock.lean](PPUClock.lean) proves the first wrap occurs at 89,341 dots
for an odd frame with rendering on and 89,342 dots otherwise.

## See why the order matters

Vertical blanking is the interval between visible frames. When enabled,
its flag drives the non-maskable interrupt (NMI) line.

- A status read at scanline 241, dot 0 suppresses the next flag set.
- During blanking, enabling NMI asserts the line. The model uses true
  for assertion even though the physical signal is active low.
- Sampling a new assertion latches a pending edge. Reading status then
  clears the line, but the CPU still has the pending request.
- Reading status before the sample can prevent the CPU from seeing the edge.

A status read returns the three flags and the low five bits from the I/O
latch. It updates the latch and clears the blanking flag and write toggle.

## Reproduce the checks

```sh
lake build
lake env leanchecker --fresh Lemurs.NES.Timing.PPUClock
lake env leanchecker --fresh Lemurs.NES.Timing.Clock
```

The model leaves simultaneous status reads and flag changes to the caller.
It omits power-on timing, rendering write delays, I/O latch decay and
interrupt entry. Physical console timing still needs independent measurement.

The timing assumptions follow the NESdev descriptions of
[frame timing](https://www.nesdev.org/wiki/PPU_frame_timing),
[rendering](https://www.nesdev.org/wiki/PPU_rendering),
[registers](https://www.nesdev.org/wiki/PPU_registers) and
[NMI](https://www.nesdev.org/wiki/NMI).
