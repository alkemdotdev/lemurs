import Lemurs.NES.APU

/-! NTSC APU checks at CPU bus boundaries, independent of the cartridge and CPU. -/
namespace Lemurs.NES.APU.Tests

private def clocks (s : State) (n : Nat) : State := n.repeat tick s

private def put (s : State) (addr : Nat) (v : UInt8) := tick (write s addr v)

-- Restart while a buffered byte drains. The halt still waits until the second following get.
#guard
  let d : DMC := { full := true, bits := 1 }
  let a := write { init with dmc := { d with timer := 3 } } 0x4015 16
  let b := write { init with even := false, dmc := { d with timer := 2 } } 0x4015 16
  let c := write { init with dmc := { d with timer := 1 } } 0x4015 16
  (fetch (clocks a 3)).isNone && (fetch (clocks b 2)).isNone && (fetch (clocks c 3)).isNone &&
    fetch (clocks a 4) == some 0xc000 && fetch (clocks b 3) == some 0xc000 &&
    fetch (clocks c 4) == some 0xc000

-- A disable on the last bit or its halt still allows a complete transfer.
-- The stopped reader reports zero bytes and cannot loop or raise an IRQ.
#guard
  let d : DMC := { full := true, bits := 1, timer := 1, remaining := 1,
                   loopSample := true, irqEnabled := true }
  let s := { init with dmc := d }
  let a := put s 0x4015 0
  let b := put (tick s) 0x4015 0
  let c := tick (supply (clocks b 2) 0x55)
  !a.even && b.even && fetch a == some 0xc000 && fetch b == some 0xc000 &&
    (readStatus a 0).1 == 0 && (fetch c).isNone && c.dmc.full && c.dmc.buffer == 0x55 &&
    !irq c && c.dmc.remaining == 0

-- On the early G a simultaneous get and reload leaves the byte buffered. A get
-- one APU cycle earlier feeds the shifter and triggers the next looping fetch.
#guard
  let d : DMC := { bits := 1, timer := 1, period := 54, remaining := 1, loopSample := true }
  let a := tick (supply { init with dmc := d } 0x77)
  let b := clocks (supply { init with dmc := { d with timer := 3 } } 0x77) 3
  a.dmc.full && (fetch a).isNone && !b.dmc.full && b.dmc.shift == 0x77 &&
    fetch b == some 0xc000 && (clocks a 432).dmc.shift == 0x77

-- A write on either phase synchronizes to the same get. Mode 1 immediately clocks
-- both envelopes and lengths. A mode 0 write with inhibit clears the IRQ at once.
#guard
  let s := { init with pulse1 := 2, enabled := 1, frameIrq := true }
  let a := write s 0x4017 0xc0
  let b := write (tick s) 0x4017 0xc0
  !irq a && (clocks a 3).pulse1 == 2 && (clocks b 2).pulse1 == 2 &&
    (clocks a 4).pulse1 == 1 && clocks a 4 == clocks b 3 && (clocks b 3).fiveStep

-- Three consecutive assertions at the end of a four-step frame.
#guard
  let a := { init with phase := 29827, even := false }
  let (v1, b) := readStatus (tick a) 0
  let (v2, c) := readStatus (tick b) 0
  let (v3, d) := readStatus (tick c) 0
  !irq a && v1 == 64 && v2 == 64 && v3 == 64 && d.phase == 0 && !irq (tick d) &&
    !irq (tick { a with fiveStep := true }) && !irq (tick { a with inhibit := true })

-- A pair of consecutive reads straddles the status clear only when the first read
-- lands on a put. A get still acknowledges the IRQ line before the second read.
#guard
  let a := { init with frameIrq := true }
  let (first, b) := readStatus a 0
  let (second, c) := readStatus (tick b) 0
  let (third, _) := readStatus (tick c) 0
  let (fourth, d) := readStatus (tick a) 0
  first == 64 && !irq b && second == 64 && third == 0 &&
    fourth == 64 && (readStatus (tick d) 0).1 == 0 &&
    (readStatus (clocks b 2) 0).1 == 0 && (readStatus (softReset b) 0).1 == 0

-- With IRQ inhibited the sequencer still drives the status bit for two cycles.
#guard
  let a := { init with phase := 29827, even := false, inhibit := true }
  let states := [a, tick a, clocks a 2, clocks a 3]
  (states.map fun s ↦ (readStatus s 0).1) == [0, 64, 64, 0] && !(states.any irq) &&
    (readStatus (tick { a with fiveStep := true }) 0).1 == 0

-- The previous halt bit controls this half frame. A simultaneous length reload
-- is accepted only if the counter was already zero.
#guard
  let a := { init with phase := 14912, pulse1 := 1, enabled := 1 }
  let b := put a 0x4000 32
  let c := put a 0x4003 0x18
  let d := put { a with pulse1 := 0 } 0x4003 0x18
  b.pulse1 == 0 && b.channels.pulse1.envelope.control == 32 &&
    c.pulse1 == 0 && c.channels.pulse1.envelope.start && d.pulse1 == 2 &&
    (put d 0x4015 0).pulse1 == 0 && (put init 0x4003 0x18).pulse1 == 0

-- Only the second following get can start a load. Disabling a channel does not
-- discard the buffered byte. Starting another sample waits for the buffer to empty.
#guard
  let a := put init 0x4010 0x8f
  let b := write a 0x4015 16
  let c := clocks b 3
  let d := supply (clocks c 2) 0x55
  let e := put d 0x4015 0
  let f := put e 0x4015 16
  (fetch (clocks b 2)).isNone && fetch c == some 0xc000 &&
    (readStatus d 0xff).1 == 0xa0 && irq (readStatus d 0).2 &&
    !irq (write d 0x4010 15) && !irq e && e.dmc.full && (fetch f).isNone &&
    (readStatus f 0).1 == 16

-- A nonempty reader wraps addresses. A looping reader takes current register
-- values only when fetching its final byte and never asserts an end IRQ.
#guard
  let s := { init with dmc := { address := 0xffff, remaining := 2, irqEnabled := true } }
  let a := supply s 0x55
  let b := write (write (write s 0x4010 0xc0) 0x4012 1) 0x4013 2
  let c := supply { b with dmc.remaining := 1 } 0xaa
  a.dmc.address == 0x8000 && a.dmc.remaining == 1 && b.dmc.remaining == 2 &&
    c.dmc.address == 0xc040 && c.dmc.remaining == 33 && !irq c

-- Reload at the end of the eighth bit. The next bit goes to the DAC one period later.
#guard
  let d : DMC := { buffer := 1, full := true, bits := 1, timer := 1, period := 54,
                   remaining := 1, address := 0xc001 }
  let a := tick { init with dmc := d }
  let b := clocks (supply (clocks a 3) 0) 50
  !a.even && fetch a == some 0xc001 && !a.dmc.silent && a.dmc.bits == 8 &&
    b.dmc.output == 0 && (tick b).dmc.output == 2 && (clocks b 55).dmc.output == 0

-- DAC adjustments cannot wrap at either endpoint or alter bit zero.
private def delta (level bits : UInt8) : UInt8 :=
  let d : DMC := { output := level, shift := bits, silent := false, timer := 1 }
  (tick { init with dmc := d }).dmc.output

#guard delta 0 0 == 0 && delta 1 0 == 1 && delta 2 0 == 0 && delta 125 1 == 127 &&
  delta 126 1 == 126 && delta 127 1 == 127

-- Explicit and implicit stops one APU cycle before the reload allow a one-cycle halt.
#guard
  let d : DMC := { remaining := 1, bits := 1, timer := 3, full := true }
  let s := { init with dmc := d }
  let a := clocks (write s 0x4015 0) 3
  let b := clocks (supply { s with dmc.full := false } 0xaa) 3
  abortHalt a && abortHalt b && (fetch a).isNone && !abortHalt (tick a) &&
    !abortHalt (clocks (write { s with dmc.timer := 5 } 0x4015 0) 3)

-- The chip divides the DMC clock with a nine-bit shift register. Each put shifts it. A one
-- enters at the top if bits 0 and 4 differ or if no bit is set. Once only bit 0 is set, the
-- next put reloads it.
private def shifts (start : Nat) : Nat := Id.run do
  let mut bits := start
  for n in [:512] do
    if bits == 1 then return n
    let one := bits == 0 || (bits ^^^ bits >>> 4) &&& 1 == 1
    bits := bits >>> 1 ||| if one then 256 else 0
  return 512

-- The chip's sixteen reload values give the documented periods. Reset leaves zero, which is
-- none of them.
#guard
  let reloads := [0x173, 0x08a, 0x143, 0x0db, 0x1ee, 0x03f, 0x07d, 0x1d1,
                  0x009, 0x0dc, 0x0f1, 0x0f9, 0x08d, 0x189, 0x18e, 0x156]
  let periods := (List.range 16).map fun i ↦ (write init 0x4010 i.toUInt8).dmc.period.toNat
  reloads.map (2 * shifts · + 2) == periods &&
    (timerAfterReset false).toNat == 2 * shifts 0 &&
    (timerAfterReset true).toNat == 2 * (shifts 0 - 2) + 1

#guard
  let s := put (put (put init 0x4010 0x8f) 0x4011 0xff) 0x4017 0x80
  let a := softReset { s with frameIrq := true, pulse2 := 3, enabled := 2 }
  (readStatus a 0).1 == 0 && a.fiveStep && a.dmc.period == 54 &&
    (levels a).triangle == 15 && (levels a).dmc == 1 && mix a != 0

end Lemurs.NES.APU.Tests
