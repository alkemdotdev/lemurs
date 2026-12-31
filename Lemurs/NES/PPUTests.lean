import Lemurs.NES.PPU

/-! CPU-facing register and timing checks with synthetic CHR RAM and CIRAM.
Each access occurs at the supplied dot. A tick advances before applying events. -/
namespace Lemurs.NES.PPU.Tests

private def blank : State := { cart := {} }
private def beforeVblank : State := { blank with scanline := 241, ctrl := 0x80 }
private def endVblank : State := { blank with scanline := 261, status := 0xe0, ctrl := 0x80 }

-- PPUSTATUS at dot 0 suppresses the next set. Dot 1 returns the set bit once.
#guard
  let (value, s) := cpuRead beforeVblank 0x3ffa
  value == 0 && s.suppress && !nmi (tick s) && !(tick s).suppress
#guard
  let s := tick beforeVblank
  let (value, s') := cpuRead { s with latch := 0x9a, w := true } 0x2002
  nmi s && value == 0x9a && !nmi s' && !s'.w && (cpuRead s' 0x2002).1 == 0x1a
#guard
  let s := cpuWrite endVblank 0x2008 0
  !nmi s && nmi (cpuWrite s 0x2000 0x80) && (tick s).status == 0

-- The short frame depends on both parity and enable, including sprites alone.
#guard
  let s := { blank with scanline := 261, dot := 339, odd := true }
  let skipped := tick { s with mask := 0x10 }
  skipped.dot == 0 && skipped.scanline == 0 && skipped.frame == 1 && !skipped.odd &&
    (tick s).dot == 340 && (tick { s with mask := 8, odd := false }).dot == 340
#guard
  let s := cpuWrite blank 0x2001 8
  let early := tick s
  !rendering early && rendering (tick early)

-- A mask change must reach the odd-frame decision by dot 339.
#guard
  let s := { blank with scanline := 261, odd := true }
  let onTime := tick (tick (tick (cpuWrite { s with dot := 337 } 0x2001 8)))
  let late := tick (tick (cpuWrite { s with dot := 338 } 0x2001 8))
  onTime.dot == 0 && onTime.scanline == 0 && late.dot == 340 && late.scanline == 261

-- Power and reset inhibit the scroll, control and mask ports until pre-render.
#guard
  let s := cpuWrite (cpuWrite (init {}) 0x2000 0xff) 0x2005 0x61
  let ready := tick { s with scanline := 261 }
  s.ctrl == 0 && !s.w && s.latch == 0x61 && (cpuWrite ready 0x2000 0xff).ctrl == 0xff
#guard
  let s := softReset { endVblank with v := 0x2100, buffer := 0x11, oamAddr := 0xab
                                      odd := true, frame := 5, cycles := 1000000 }
  s.warming && !s.odd && s.frame == 5 && s.cycles == 1000000 && s.scanline == 0 &&
    s.v == 0x2100 && s.oamAddr == 0xab && s.buffer == 0 && !nmi s && s.status == 0x80

-- Open bits are sampled, not refreshed. Status drives D7..5. Palette drives D5..0.
#guard
  let s := cpuWrite { blank with status := 0xe0 } 0x2002 0xff
  let (value, s) := cpuRead { s with cycles := decayDots - 1 } 0x2002
  value == 0xff && openBus (tick s) == 0xe0
#guard
  let s := cpuWrite { blank with v := 0x3f10 } 0x2007 0xff
  let (value, s) := cpuRead { s with cycles := decayDots - 1, v := 0x3f00 } 0x2007
  value == 0xff && openBus (tick s) == 0x3f
#guard
  let s := cpuWrite blank 0x2003 0x55
  let (value, s) := cpuRead { s with cycles := decayDots - 1 } 0x2001
  value == 0x55 && (cpuRead (tick s) 0x2006).1 == 0

-- Each line expires independently, even when all eight were driven together.
#guard
  let s := cpuWrite { blank with cycles := 100, retention := ⟨1,2,3,4,5,6,7,8⟩ } 0x2000 0xff
  (List.range 9).map (fun i => openBus { s with cycles := 100 + i }) ==
    [0xff, 0xfe, 0xfc, 0xf8, 0xf0, 0xe0, 0xc0, 0x80, 0]

-- Polling status refreshes D5, but D4 still expires on dot 110.
#guard
  let r : LatchRetention := { d4 := 10, d5 := 10 }
  let s := cpuWrite { blank with cycles := 100, status := 0x20, retention := r } 0x2000 0x1f
  let (a, s) := cpuRead { s with cycles := 109 } 0x2002
  let (b, s) := cpuRead (tick s) 0x2002
  a == 0x3f && b == 0x2f && s.lowAt == 100 && s.bit5At == 110 && openBus (tick s) == 0x2f

-- Palette refreshes D4 and D5. D6 and D7 keep their original ages.
#guard
  let r : LatchRetention := { d4 := 10, d5 := 10, d6 := 10, d7 := 11 }
  let s := cpuWrite { blank with cycles := 100, v := 0x3f00, retention := r } 0x2007 0xff
  let (v, s) := cpuRead { s with cycles := 109, v := 0x3f00 } 0x2007
  v == 0xff && openBus (tick s) == 0xbf && openBus (tick (tick s)) == 0x3f &&
    openBus { s with cycles := 119 } == 0x0f

-- A later write of zero replaces a retained one. Reset preserves the selected lifetime.
#guard
  let s := cpuWrite { blank with retention.d4 := 10 } 0x2000 0x10
  let s := softReset { s with cycles := 9 }
  openBus s == 0x10 && openBus (tick s) == 0 && openBus (cpuWrite s 0x2000 0) == 0

-- Scroll ports and loopy carry rules.
#guard
  let s := cpuWrite (cpuWrite (cpuWrite blank 0x2000 3) 0x2005 0xff) 0x2005 0xed
  s.t == 0x5fbf && s.fineX == 7 && s.v == 0 && !s.w
#guard
  let s := cpuWrite (cpuWrite blank 0x2006 0xff) 0x2006 0xed
  s.t == 0x3fed && (tick s).v == 0 && (tick (tick s)).v == 0x3fed
#guard incX 31 == 0x0400 && incX 0x041f == 0
#guard incY 0x73a0 == 0x0800 && incY 0x73c0 == 0x03e0 && incY 0x73e0 == 0
#guard
  let s := (cpuRead { blank with mask := 8, ctrl := 4, v := 0x73bf } 0x2007).2
  let before := tick (tick (tick (tick s)))
  before.v == 0x73bf && (tick before).v == 0x0c00

-- Pattern/nametable reads delay by one byte. Palette bypass also refills from CIRAM.
#guard
  let s := cpuWrite { blank with v := 0x2000 } 0x2007 0x57
  let (value, s) := cpuRead { s with v := 0x3000, buffer := 0x65, ctrl := 4 } 0x3fff
  value == 0x65 && s.buffer == 0x57 && s.v == 0x3020 && (cpuRead s 0x2007).1 == 0x57
#guard
  let s := cpuWrite { blank with v := 0x2f10 } 0x2007 0x57
  let s := cpuWrite { s with v := 0x3f00 } 0x2007 0xef
  let (value, s) := cpuRead { s with v := 0x3f10, mask := 1, latch := 0x40 } 0x2007
  value == 0x60 && s.buffer == 0x57 && s.palette[0]! == 0x2f
#guard (cpuRead { blank with v := 0x7fff } 0x2007).2.v == 0

-- OAM reads do not advance. Attribute bits 2..4 are unimplemented.
#guard
  let s := cpuWrite { blank with oamAddr := 2 } 0x2004 0xff
  let (value, read) := cpuRead { s with oamAddr := 2 } 0x2004
  s.oamAddr == 3 && value == 0xe3 && read.oamAddr == 2
#guard
  let s := cpuWrite { blank with oamAddr := 254, mask := 0x10, oamData := 0x75 } 0x2004 1
  s.oamAddr == 0 && s.oam[254]! == 0 && (cpuRead s 0x2004).1 == 0x75

end Lemurs.NES.PPU.Tests
