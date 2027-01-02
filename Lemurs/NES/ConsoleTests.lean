import Lemurs.NES.Console

/-! Cold-start and cross-device checks. All cartridge bytes here are synthetic. -/
namespace Lemurs.NES.Console.Tests

/-- An NROM image that starts at $8000 and holds only NOPs after the given code. -/
private def image (code : Array UInt8 := #[]) : ByteArray :=
  let header : ByteArray := ⟨#[0x4e, 0x45, 0x53, 0x1a, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩
  let prg : ByteArray := ⟨code ++ Array.replicate (16384 - code.size) 0xea⟩
  header ++ ((prg.set! 0x3ffc 0).set! 0x3ffd 0x80)

private def blank : Except String State := load image

private def check (test : State → Bool) : Bool :=
  match blank with
  | .error _ => false
  | .ok s => test s

#guard check fun s =>
  let n := step s
  s.cpu.pc == 0x8000 && s.cpu.sp == 0xfd && s.bus.cycles == 7 && s.bus.ppu.cycles == 21 &&
    n.cpu.pc == 0x8001 && n.bus.cycles == 9 && n.bus.ppu.cycles == 27 &&
    (softReset n).cpu.pc == 0x8000 && (softReset n).cpu.sp == 0xfa

-- A mirrored RAM access drives the open bus. Reading APU status preserves it.
#guard check fun s =>
  let b := cpuWrite s.bus 0x1809 0xe5
  let (v, a) := cpuRead b 9
  let (status, c) := cpuRead a 0x4015
  v == 0xe5 && status == 0x20 && (cpuRead c 0x4018).1 == 0xe5 &&
    peek (softReset { s with bus := c }) 0x809 == 0xe5

-- Strobe high reads live A. The falling edge samples both pads independently.
#guard check fun s =>
  let b := cpuWrite { s.bus with pad1 := 1, apu.even := true } 0x4016 1
  let (a, c) := cpuRead b 0x4016
  let (d, e) := cpuRead { c with pad1 := 2, pad2 := 5 } 0x4016
  let f := (cpuRead (cpuWrite e 0x4016 0) 0).2
  let g := cpuWrite { f with pad1 := 0, pad2 := 0 } 0x4016 0
  let (p, h) := cpuRead g 0x4016
  let (q, i) := cpuRead h 0x4017
  let (r, j) := cpuRead i 0x4016
  let (t, k) := cpuRead j 0x4017
  let l := (6 : Nat).repeat (fun x => (cpuRead (cpuRead x 0).2 0x4016).2) k
  a == 1 && d == 0 && p == 0 && q == 1 && r == 1 && t == 0 && (cpuRead (cpuRead l 0).2 0x4016).1 == 1

-- A neutral pad shifts in ones. An empty port stays low after all eight buttons.
#guard [false, true].all fun connected =>
  let s := powerWith {} { pad2Connected := connected }
  let clock := fun (b : Devices) => (cpuRead (cpuRead b 0x4017).2 0).2
  let b := (8 : Nat).repeat clock s.bus
  (cpuRead s.bus 0x4017).1 &&& 1 == 0 &&
    (cpuRead b 0x4017).1 &&& 1 == (if connected then 1 else 0) &&
    (cpuRead (clock b) 0x4017).1 &&& 1 == (if connected then 1 else 0)

#guard match runFrame (powerWith {} { pad2Connected := false }) 0 1 with
  | .error msg => msg == "controller 2 is disconnected"
  | .ok _ => false

-- The halt and resumed reads see different serial bits. Alignment does not add a third clock.
#guard check fun s =>
  [false, true].all fun even =>
    let b := { s.bus with apu.even := even, apu.dmc.remaining := 1, latch1 := 2 }
    let (v, c) := cpuRead b 0x4016
    c.cycles - b.cycles == (if even then 4 else 5) && c.apu.dmc.buffer == 0xea &&
      (cpuRead c 0).2.latch1 == 0xc0 && v == 0xe1 && c.dma.isSome && !c.fault

-- A pair of consecutive writes can miss the get-to-put edge entirely.
#guard check fun s =>
  let pulse := fun even =>
    let b := { s.bus with latch1 := 0xff, apu.even := even }
    cpuWrite (cpuWrite b 0x4016 1) 0x4016 0
  (pulse true).latch1 == 0 && (pulse false).latch1 == 0xff

-- An aborted DMC load never releases /OE. The first non-port read clocks the pad once.
#guard check fun s =>
  let b := { s.bus with apu.dmc.abortDelay := 1, latch1 := 1 }
  let (a, c) := cpuRead b 0x4016
  let (d, e) := cpuRead c 0x4016
  c.cycles == b.cycles + 2 && a &&& 1 == 1 && d == a && (cpuRead e 0).2.latch1 == 0x80

-- With $4016 halted, a DMC get can activate an internal register at the same time.
#guard check fun s =>
  let b := { s.bus with
    latch1 := 1, latch2 := 1, apu.frameIrq := true, apu.dmc.remaining := 1 }
  let sample := fun (address : UInt16) => cpuRead { b with apu.dmc.address := address } 0x4016
  let (_, status) := sample 0xc015
  let (v, same) := sample 0xc016
  let (w, other) := sample 0xc017
  !status.apu.frameIrq && status.apu.dmc.buffer == 0x50 &&
    v == 0xe1 && same.latch1 == 1 && same.apu.dmc.buffer == 0xe0 &&
    w == 0xe0 && other.latch1 == 0x80 && other.latch2 == 0x80 && other.apu.frameIrq

-- A DMC read of $C015 overlaps the internal status port. Its external byte has D5 set.
-- The resumed status read keeps the old internal D5, and the pins keep the sample byte.
#guard check fun s =>
  let b := { s.bus with apu.dmc := { remaining := 1, address := 0xc015 } }
  let (v, c) := cpuRead b 0x4015
  let (pins, d) := cpuRead c 0x4000
  let (w, _) := cpuRead d 0x4015
  v == 0 && c.internalBus == 0 && c.openBus == 0xea && pins == 0xea && w == 0x20

-- During DMC DMA even a zero low bit on the pins leaves the controller's 1 visible.
#guard check fun s =>
  let b := { s.bus with latch1 := 1, apu.dmc := { remaining := 1, address := 0xc016 } }
  let (v, c) := cpuRead b 0x4000
  v == 0xe1 && c.latch1 == 0x80 && c.internalBus == 0xe1 && c.apu.dmc.buffer == 0xe0

-- With the CPU halted at $4001, internal status and pad reads recur every 32 bytes.
-- The second $4015 read sees the earlier frame interrupt acknowledged.
#guard check fun s =>
  let b := { s.bus with
    openBus := 0x50, internalBus := 0x50, oamPage := some 0x40,
    latch1 := 0xff, apu.frameIrq := true, apu.triangle := 4 }
  let (_, c) := cpuRead b 0x4001
  let o := c.ppu.oam
  o[0x15]! == 0x44 && o[0x16]! == 0x41 && o[0x17]! == 0x40 &&
    o[0x35]! == 0x04 && o[0x36]! == 0x01 && o[0x37]! == 0 && !c.apu.frameIrq

-- Page $40 on the external bus alone cannot activate internal APU or pad registers.
#guard check fun s =>
  let b := { s.bus with latch1 := 1, latch2 := 1, apu.frameIrq := true, oamPage := some 0x40 }
  let (_, c) := cpuRead b 0x8000
  c.latch1 == 1 && c.latch2 == 1 && c.apu.frameIrq

-- A displaced OAM get costs two cycles. Verify all 256 puts including the OAM address wrap.
private def dma (s : State) (even dmc : Bool) : Bool :=
  let data := ByteArray.mk ((Array.range 2048).map Nat.toUInt8)
  let b := { s.bus with
    ram := data, ppu.oamAddr := 0xfc, oamPage := some 2,
    apu.even := even, apu.dmc.remaining := if dmc then 1 else 0 }
  let (v, c) := cpuRead b 0x8000
  let stalls := (if even then 514 else 513) + (if dmc then 2 else 0)
  v == 0xea && c.cycles == b.cycles + stalls + 1 && c.ppu.cycles == 3 * c.cycles &&
    c.apu.dmc.full == dmc && c.ppu.oamAddr == 0xfc && !c.fault && c.oamPage.isNone &&
    (List.range 256).all fun n =>
      let byte := if n % 4 == 2 then n &&& 0xe3 else n
      c.ppu.oam[(n + 0xfc) % 256]! == byte.toUInt8

#guard check fun s => [false, true].all fun even => dma s even false && dma s even true

-- CPU writes finish before either DMA engine can halt the next read.
#guard check fun s =>
  let b := cpuWrite s.bus 0x4014 1
  let c := cpuWrite b 0x4014 2
  c.cycles == s.bus.cycles + 2 && c.oamPage == some 2 && c.dma.isNone

-- The chip profile is a property of the bus, independent of cartridge identity.
#guard check fun s =>
  let mem := (s.bus.ram.set! 0 0xab).set! 1 0x11
  let m := { s with cpu.pc := 0, bus.ram := mem }
  let a := step m
  let b := ((Bus.step { interface with lxaMask := 0xee }).run m).2
  a.cpu.a == 0x11 && a.cpu.x == 0x11 && b.cpu.a == 0 && b.cpu.x == 0 &&
    a.bus.cycles == b.bus.cycles && a.cpu.pc == 2 && b.cpu.pc == 2

end Lemurs.NES.Console.Tests

namespace Lemurs.NES.Console.Tests

-- The boot phase changes the wait for the first DMA read by one CPU cycle.
-- Exclude the completed CPU read itself from the stall duration.
private def stall (first : Bool) : Nat :=
  let s := powerWith {} { getFirst := first }
  let armed := cpuWrite s.bus 0x4014 0
  (cpuRead armed 0).2.cycles - armed.cycles - 1

#guard stall true == 514 && stall false == 513
#guard (powerWith {} {dot := 2}).bus.ppu.dot == 23
#guard (powerWith (Cartridge.blank 4) {dot := 2}).bus.ppu.cart.parts.a12.m2Phase == 2

-- The seven reset clocks invert the first half-cycle. Check the DMC
-- divider and the sequencer through two expiries in each alignment.
#guard Id.run do
  for first in [true, false] do
    let mut apu := (powerWith {} {getFirst := first}).bus.apu
    if apu.even == first then return false
    for _ in [:1450] do
      if apu.even != (apu.phase % 2 == 0) || apu.even != (apu.dmc.timer % 2 == 1) then
        return false
      apu := APU.tick apu
  return true

/-- CPU cycles of the sample fetches, counted from the first of the seven reset reads. -/
private def fetches (s : State) : List Nat := Id.run do
  let start := s.bus.cycles - 7
  let mut bus := ((5 : Nat).repeat step s).bus
  let mut found := []
  for _ in [:2300] do
    let next := (cpuRead bus 0x8000).2
    -- The halted read completes in the cycle after the fetch.
    if next.cycles > bus.cycles + 1 then found := found ++ [next.cycles - 2 - start]
    bus := next
  return found

-- Reset fixes the first output clock of the sample channel and with it each later fetch.
-- LDX #$FF and four stores select the fastest rate and start a looped sample. Only NOPs
-- follow. The expected cycles come from a gate-level simulation of the 2A03 that ran these
-- bytes, https://github.com/emu-russia/breaks. The reset button starts over when it comes
-- up, which takes a Famicom until the next picture.
#guard
  let code := #[0xa2, 0xff, 0x8e, 0x10, 0x40, 0x8e, 0x12, 0x40, 0x8e, 0x13, 0x40, 0x8e, 0x15, 0x40]
  let chip := fun getFirst => if getFirst then [30, 1400, 1832, 2264] else [29, 1403, 1835, 2267]
  match Cartridge.parseWith .compatibility (image code) with
  | .error _ => false
  | .ok cart => Startup.all.all fun startup ↦ [true, false].all fun getFirst =>
    let s := powerWith (Cartridge.withStartup cart startup) { getFirst } false
    let pressed := softReset s
    -- Seven reads later the other half-cycle comes.
    fetches s == chip getFirst && fetches pressed == chip !pressed.bus.apu.even

-- Two status reads, one CPU cycle apart, straddle vblank. Re-enabling NMI
-- only raises the pin when the read left the next vblank flag intact.
private def access (line dot : Nat) : Bool × Bool := Id.run do
  let s := power {}
  let ppu := {s.bus.ppu with warming := false, scanline := line, dot, status := 0}
  let (data, bus) := cpuRead {s.bus with ppu} 0x2002
  let mut bus := bus
  for _ in [:9] do bus := (cpuRead bus 0).2
  let enabled := cpuWrite bus 0x2000 0x80
  return (data &&& 0x80 != 0, enabled.nmi)

#guard access 240 338 == (false, true)
#guard access 240 339 == (false, false)
#guard access 241 0 == (true, false)

end Lemurs.NES.Console.Tests
