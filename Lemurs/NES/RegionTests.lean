import Lemurs.NES.Console

/-! The three consoles, checked against the numbers that NESdev publishes. All cartridge
bytes here are synthetic.

* https://www.nesdev.org/wiki/Cycle_reference_chart
* https://www.nesdev.org/wiki/APU_Frame_Counter
* https://www.nesdev.org/wiki/APU_Noise
* https://www.nesdev.org/wiki/APU_DMC
* https://www.nesdev.org/wiki/PPU_OAM
* https://www.nesdev.org/wiki/PPU_power_up_state
* https://github.com/christopherpow/nes-test-roms/blob/95d8f621/pal_apu_tests/readme.txt
-/
namespace Lemurs.NES.RegionTests
open Console

private def cart (region : Region) (mapper : Nat := 0) : Cartridge.State :=
  let prg : ByteArray := ⟨Array.replicate 32768 0xea⟩
  Cartridge.withRegion (Cartridge.blank mapper (prg := (prg.set! 0x7ffc 0).set! 0x7ffd 0x80)) region

private def console (region : Region) : State := powerWith (cart region) {} false

private def each (f : Region → α) : List α := Region.all.map f

/-! ## The picture -/

private def video (region : Region) (mask : UInt8) : PPU.State :=
  { cart := cart region, region, mask, pixels := { framebuffer := .empty, emphasis := .empty } }

/-- Dots until a condition holds. -/
private def dotsUntil (s : PPU.State) (stop : PPU.State → Bool) : Nat := Id.run do
  let mut s := s
  for n in [1:110000] do
    s := PPU.tick s
    if stop s then return n
  return 0

-- A whole picture, then the last 41 dots of an even and an odd one with rendering on.
-- Only NTSC ever skips a dot.
#guard each (fun r ↦ dotsUntil (video r 0) (·.frame == 1)) == [89342, 106392, 106392]
#guard each (fun r ↦ [false, true].map fun odd ↦
    dotsUntil { video r 0x18 with scanline := r.preRenderLine, dot := 300, odd } (·.frame == 1)) ==
  [[41, 40], [41, 41], [41, 41]]

-- The flag rises 1, 1 and 51 lines after the picture ends. It holds for 20, 70 and 20 lines.
-- Registers that wait for the PPU to start come free on the dot that clears it.
#guard each (fun r ↦
    let s := { video r 0 with warming := true, scanline := 240 }
    [dotsUntil s (·.status == 0x80), dotsUntil s (!·.warming),
     dotsUntil { s with status := 0x80 } (·.status == 0)]) ==
  [[1 * 341 + 1, 21 * 341 + 1, 21 * 341 + 1], [1 * 341 + 1, 71 * 341 + 1, 71 * 341 + 1],
   [51 * 341 + 1, 71 * 341 + 1, 71 * 341 + 1]]

-- A read on the dot before the flag cancels it. Line 241 means nothing special on a Dendy.
#guard each (fun r ↦ [241, 291].map fun scanline ↦
    (PPU.tick (PPU.cpuRead { video r 0 with scanline } 0x2002).2).status) ==
  [[0, 0], [0, 0], [0, 0]]
#guard each (fun r ↦ [241, 291].map fun scanline ↦
    let s := (PPU.cpuRead { video r 0 with scanline } 0x2002).2
    (s.suppress, (PPU.tick { s with suppress := false }).status)) ==
  [[(true, 0x80), (false, 0)], [(true, 0x80), (false, 0)], [(false, 0), (true, 0x80)]]

-- The PAL encoders black out line 0 and two pixels at either side. Neither greyscale nor
-- emphasis reaches them. PPUMASK bit 5 emphasizes red on NTSC and green on the others.
#guard each (fun r ↦
    let s := { video r 0x21 with
      palette := ⟨Array.replicate 32 0x2a⟩
      pixels := { framebuffer := ⟨Array.replicate 61440 0x3f⟩,
                  emphasis := ⟨Array.replicate 61440 7⟩ } }
    let p := ((2 * 341).repeat PPU.tick s).pixels
    [0, 255, 256, 257, 258, 509, 510, 511].map fun i ↦ (p.framebuffer[i]!, p.emphasis[i]!)) ==
  [List.replicate 8 (0x20, 1),
   [(0x0e, 0), (0x0e, 0), (0x0e, 0), (0x0e, 0), (0x20, 2), (0x20, 2), (0x0e, 0), (0x0e, 0)],
   [(0x0e, 0), (0x0e, 0), (0x0e, 0), (0x0e, 0), (0x20, 2), (0x20, 2), (0x0e, 0), (0x0e, 0)]]

/-! ## Sprite memory in the long vertical blank -/

-- The 2C07 blocks $2004 from line 265 to line 310 and steps the address every other dot.
#guard each (fun r ↦ [264, 265, 310, 311].map fun scanline ↦
    (PPU.cpuWrite { video r 0 with scanline, oamAddr := 8 } 0x2004 0x55).oam[8]!) ==
  [[0x55, 0x55, 0x55, 0x55], [0x55, 0, 0, 0x55], [0x55, 0x55, 0x55, 0x55]]
#guard each (fun r ↦
    let s := { video r 0 with scanline := 264, dot := 340 }
    [1, 3, 341, 342, 46 * 341, 47 * 341].map fun dots ↦ (dots.repeat PPU.tick s).oamAddr) ==
  [[0, 0, 0, 0, 0, 0], [0, 1, 170, 170, 46 * 170 % 256, 46 * 170 % 256], [0, 0, 0, 0, 0, 0]]
-- NTSC code finishes in time. Its whole blank, 20 lines of 113⅔ cycles, ends before line 265.
#guard (Region.pal.dotsIn (20 * 341 / 3) + 340) / 341 == 22

-- Rendering that starts at a stray address copies a row over the first one, but not on a 2C07.
#guard each (fun r ↦
    let s := { video r 0x18 with scanline := r.preRenderLine, oamAddr := 0x40
                                 oam := ⟨(Array.range 256).map Nat.toUInt8⟩ }
    (PPU.tick s).oam[3]!) == [0x43, 3, 0x43]

/-! ## The power switch and the reset button -/

-- The PPU of an NTSC or PAL console ignores $2000 at first. A Dendy takes it at once. The
-- caller or a board can choose otherwise, and the region never overrules them.
#guard
  let ctrl := fun (c : Cartridge.State) ↦ (cpuWrite (power c).bus 0x2000 0x80).ppu.ctrl
  let wired := fun (c : Cartridge.State) ↦ { c with board.startup := some .famicom }
  each (fun r ↦ ctrl (cart r)) == [0, 0, 0x80] &&
    each (fun r ↦ Startup.all.map fun s ↦ ctrl (Cartridge.withStartup (cart r) s)) ==
      List.replicate 3 [0, 0x80, 0x80] &&
    each (fun r ↦ ctrl (Cartridge.withRegion (wired (cart r)) r)) == [0x80, 0x80, 0x80]

-- A reset takes seven cycles on every console. It restarts the beam of an NES-001 and
-- clears $2000. A Famicom and a clone keep both registers and draw on until the next
-- picture, 2,498 CPU cycles later. So no NMI can strike for the next 240 lines.
#guard Startup.all.map (fun startup ↦
    let s := power (Cartridge.withStartup (cart .ntsc) startup)
    let s := { s with cpu.pc := 0x1234, bus.apu.pulse1 := 9, bus.ppu.warming := false
                      bus.ppu.ctrl := 0x80, bus.ppu.mask := 0x1e, bus.ppu.scanline := 240
                      bus.ppu.dot := 9 }
    let n := softReset s
    let p := n.bus.ppu
    ((p.scanline, p.dot, p.ctrl, p.mask), (p.warming, p.cycles - s.bus.ppu.cycles),
      (n.cpu.pc, n.bus.apu.pulse1, n.bus.nmi))) ==
  let draws := ((0, 22, 0x80, 0x1e), (false, 7515), (0x8000, 0, false))
  [((0, 21, 0, 0), (true, 21), (0x8000, 0, false)), draws, draws]

-- Only a clone masks the frame interrupt at power-on. A write to $4017 unmasks it.
#guard Startup.all.map (fun startup ↦
    let s := (power (Cartridge.withStartup (cart .ntsc) startup)).bus
    (s.apu.inhibit, (cpuWrite s 0x4017 0).apu.inhibit)) ==
  [(false, false), (false, false), (true, false)]

/-! ## The two clocks -/

/-- Run NOPs until the NMI pin moves or the picture ends. -/
private def cyclesUntil (s : Devices) (stop : Devices → Bool) : Nat := Id.run do
  let mut s := s
  for n in [1:80000] do
    s := (cpuRead s 0x8000).2
    if stop s then return n
  return 0

-- Two pictures take 59,561⅓, 66,495 and 70,928 CPU cycles with rendering off.
#guard each (fun r ↦
    let s := (console r).bus
    cyclesUntil { s with cycles := 0, ppu.dot := 0 } (·.ppu.frame == 2)) == [59562, 66495, 70928]

-- The NMI pin falls 2,273⅓, 7,459⅜ and 2,273⅓ cycles before the next picture starts.
#guard each (fun r ↦
    let s := (console r).bus
    let ppu := { s.ppu with scanline := r.vblankLine, dot := 0, ctrl := 0x80 }
    let s := { s with cycles := 0, ppu }
    let low := cyclesUntil s (·.nmi)
    (low, cyclesUntil s (·.ppu.frame == 1))) ==
  [(1, (21 * 341 + 2) / 3), (1, (71 * 341 * 5 + 15) / 16), (1, (21 * 341 + 2) / 3)]

-- Ten PAL cycles last 32 dots. The fifth and the tenth take four, always after the access.
#guard each (fun r ↦
    let s := { (console r).bus with cycles := 0 }
    (List.range 10).map fun n ↦
      (((n + 1).repeat (fun s ↦ (cpuRead s 0x8000).2) s).ppu.cycles - s.ppu.cycles)) ==
  [[3, 6, 9, 12, 15, 18, 21, 24, 27, 30], [3, 6, 9, 12, 16, 19, 22, 25, 28, 32],
   [3, 6, 9, 12, 15, 18, 21, 24, 27, 30]]

-- The MMC3 filter counts CPU cycles. They end on dots 3, 6, 9, 12 and 16 of a PAL pattern.
-- The third one after A12 falls comes 7 to 10 dots later, and 7 to 9 dots on the others.
#guard each (fun r ↦ (List.range 16).map fun start ↦
    let low := (cart r 4).parts.a12
    let low := { low with a12 := true, latch := 9 }.observe 0 start
    (List.range 20).findIdx fun n ↦ (low.observe 0x1000 (start + n)).counter == 9) ==
  [[9, 8, 7, 9, 8, 7, 9, 8, 7, 9, 8, 7, 9, 8, 7, 9],
   [9, 8, 7, 9, 8, 7, 10, 9, 8, 10, 9, 8, 10, 9, 8, 7],
   [9, 8, 7, 9, 8, 7, 9, 8, 7, 9, 8, 7, 9, 8, 7, 9]]

/-! ## Sound -/

private def noisePeriod (r : Region) (rate : Nat) : Nat :=
  (APU.tick (APU.write (APU.init r) 0x400e rate.toUInt8)).channels.noise.period.toNat
private def samplePeriod (r : Region) (rate : Nat) : Nat :=
  (APU.write (APU.init r) 0x4010 rate.toUInt8).dmc.period.toNat

#guard each (fun r ↦ (List.range 16).map (noisePeriod r)) ==
  let ntsc := [4, 8, 16, 32, 64, 96, 128, 160, 202, 254, 380, 508, 762, 1016, 2034, 4068]
  [ntsc, [4, 8, 14, 30, 60, 88, 118, 148, 188, 236, 354, 472, 708, 944, 1890, 3778], ntsc]
#guard each (fun r ↦ (List.range 16).map (samplePeriod r)) ==
  let ntsc := [428, 380, 340, 320, 286, 254, 226, 214, 190, 160, 142, 128, 106, 84, 72, 54]
  [ntsc, [398, 354, 316, 298, 276, 236, 210, 198, 176, 148, 132, 118, 98, 78, 66, 50], ntsc]
-- The 2A07 has the same shift register with other reload values. We assume it of the clone.
#guard each (fun r ↦ (APU.power r true).dmc.timer) == [1019, 1019, 1019]
#guard each (fun r ↦ (APU.power r false).dmc.timer) == [1022, 1022, 1022]

/-- The cycles from a $4017 write to each length clock and each rise of the interrupt. -/
private def sequence (r : Region) (mode : UInt8) (cycles : Nat) : List Nat × List Nat := Id.run do
  let mut s := APU.write { APU.init r with pulse1 := 250, even := false } 0x4017 mode
  let mut clocks := []
  let mut raises := []
  for n in [1:cycles] do
    let next := APU.tick { s with frameIrq := false }
    if next.pulse1 != s.pulse1 then clocks := clocks ++ [n]
    if next.frameIrq && (raises.getLast?.getD 0) + 3 < n then raises := raises ++ [n]
    s := next
  return (clocks, raises)

-- The readme of pal_apu_tests lists the delays between steps. The write itself is one cycle
-- of each first delay. Mode 0 clocks lengths on steps 2 and 4, mode 1 on the write, 2 and 5.
-- NTSC: 7459 + 7456 and 7458 + 7458. PAL: 8315 + 8314 and 8312 + 8314.
#guard each (fun r ↦ (sequence r 0 68000).1.take 4) ==
  let ntsc := [14916, 29832, 44746, 59662]
  [ntsc, [16630, 33256, 49884, 66510], ntsc]
#guard each (fun r ↦ (sequence r 0x80 84000).1.take 4) ==
  let ntsc := [3, 14916, 37284, 52198]
  [ntsc, [3, 16630, 41568, 58196], ntsc]
-- A four-step sequence lasts 29,830 or 33,254 cycles. Mode 1 never interrupts.
#guard each (fun r ↦ (sequence r 0 67000).2) ==
  [[29831, 59661], [33255, 66509], [29831, 59661]]
#guard each (fun r ↦ (sequence r 0x80 84000).2) == [[], [], []]

/-! ## A halted 2A07 leaves registers alone -/

private def sample (r : Region) (addr : Nat) (from_ : UInt16) : UInt8 × Devices :=
  let s := (console r).bus
  cpuRead { s with latch1 := 2, latch2 := 1, ppu.buffer := 7, ppu.v := 0x2000, apu.even := false
                   apu.dmc.remaining := 1, apu.dmc.address := from_ } addr

-- The pad loses a bit to a sample fetch on the 2A03. The read at last takes the first bit
-- on the 2A07, where the same fetch costs the same number of cycles.
#guard each (fun r ↦
    let (v, s) := sample r 0x4016 0xc000
    (v &&& 1, (cpuRead s 0).2.latch1, s.apu.dmc.buffer)) ==
  [(1, 0xc0, 0xea), (0, 0x81, 0xea), (1, 0xc0, 0xea)]
-- $C017 selects the other pad on the 2A03 only.
#guard each (fun r ↦ (cpuRead (sample r 0x4016 0xc017).2 0).2.latch2) == [0x80, 1, 0x80]
-- The fetch repeats a $2007 read three times on the 2A03.
#guard each (fun r ↦ (sample r 0x2007 0xc000).2.ppu.v) == [0x2004, 0x2001, 0x2004]

end Lemurs.NES.RegionTests
