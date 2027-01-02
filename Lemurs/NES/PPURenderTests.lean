import Lemurs.NES.PPU

/-! Synthetic pattern, nametable and OAM data for the NTSC PPU. -/
namespace Lemurs.NES.PPU.RenderTests

private def clocks (s : State) (n : Nat) : State := Id.run do
  let mut s := s
  for _ in [0:n] do s := tick s
  return s

private def testPPU : State :=
  { cart := {}, mask := 0x1e, oam := ⟨Array.replicate 256 0xff⟩
    palette := ⟨(Array.range 32).map Nat.toUInt8⟩ }

private def photo (s : State) (offset count : Nat) : List UInt8 :=
  (s.pixels.framebuffer.extract offset (offset + count)).data.toList

-- The two prefetch slots feed pixel 0 and pixel 8. The first visible fetch
-- supplies pixel 16. The first two quadrants choose different palettes.
private def tiles (fineX : Nat) : State :=
  let c := Cartridge.ppuWrite testPPU.cart 0 0x81
  let c := Cartridge.ppuWrite c 8 0x40
  let c := Cartridge.ppuWrite c 16 0xc0
  let c := Cartridge.ppuWrite c 0x2001 1
  let c := Cartridge.ppuWrite c 0x23c0 9
  clocks { testPPU with cart := c, fineX, scanline := 261, dot := 320 } (21 + 19)

#guard photo (tiles 0) 0 19 == [5,6,0,0,0,0,0,5,5,5,0,0,0,0,0,0,9,10,0]
#guard photo (tiles 7) 0 12 == [5,5,5,0,0,0,0,0,0,9,10,0]

-- When forced blanked, a palette address overrides the backdrop. Color-zero
-- aliases and greyscale still apply, and the three emphasis bits are separate.
#guard
  let s := tick { testPPU with mask := 0xa1, v := 0x3f15 }
  let b := tick { s with mask := 0, v := 0x3f14 }
  let c := tick { b with v := 0x3e15 }
  photo c 0 3 == [16,4,0] && c.pixels.emphasis[0]! == 5 && c.pixels.emphasis[1]! == 0

#guard
  let s := tick { testPPU with v := 0x73bf, dot := 255 }
  let t := tick { s with t := 0x0412 }
  let u := tick { t with t := 0x7be0, scanline := 261, dot := 279 }
  s.v == 0x0c00 && t.v == 0x0c12 && u.v == 0x7ff2

private def overlap (x attr mask : UInt8) : State :=
  let c := Cartridge.ppuWrite testPPU.cart 1 0xff
  let c := Cartridge.ppuWrite c 16 0x80
  let c := Cartridge.ppuWrite c 40 0xff
  let entries : ByteArray := ⟨#[0,1,attr,x,0,2,0,x]⟩
  let oam := entries.copySlice 0 testPPU.oam 0 8
  clocks { testPPU with cart := c, mask, oam } 341

-- A behind-background sprite still wins against the later sprite and can hit.
-- The second sprite shows through the first one's transparent pixels.
#guard
  let s := tick (overlap 0 0x20 0x1e)
  let t := tick s
  s.status == 0 && t.status == 0x40 && photo t 256 2 == [1,18] &&
    (clocks t 250).status == 0x40

#guard
  let s := clocks (overlap 0 0x41 0x1e) 9
  photo s 256 9 == [18,18,18,18,18,18,18,21,1] && s.status == 0x40

#guard
  let a := clocks (overlap 0 0 0x1a) 9
  let b := clocks (overlap 0 0 0x1c) 9
  let c := clocks (overlap 255 0 0x1e) 257
  a.status == 0 && b.status == 0 && c.status == 0 &&
    photo a 256 1 == [1] && photo b 256 1 == [17] && photo c 511 1 == [17]

-- Flipping sprite zero puts its only opaque bit at X+7. At X=255
-- it still wins priority over sprite one but cannot register a hit.
#guard
  let edge := clocks (overlap 248 0x40 0x1e) 257
  let left := clocks (overlap 247 0x40 0x1e) 257
  let pair := clocks (overlap 254 0 0x1e) 257
  photo edge 510 2 == [18,17] && edge.status == 0 &&
    photo left 510 2 == [17,1] && left.status == 0x40 &&
    photo pair 510 2 == [17,18] && pair.status == 0x40

-- Scanline 239 selects this sprite again, leaving it in secondary OAM.
-- Pre-render must reject it because the low byte of 261 is 5.
#guard
  let cart := Cartridge.ppuWrite testPPU.cart 0 255
  let oam := (ByteArray.mk #[238,0,0,64]).copySlice 0 testPPU.oam 0 4
  let s := clocks { testPPU with cart, oam, scanline := 238 } (24 * 341 + 72)
  photo s (239 * 256 + 64) 8 == List.replicate 8 17 &&
    photo s 64 8 == List.replicate 8 1 && s.status &&& 0x40 == 0

-- Eight Y matches, then a real ninth, a false positive from a tile byte,
-- or a valid tenth sprite skipped by the diagonal overflow scan.
private def eight : State := Id.run do
  let mut oam := testPPU.oam
  for i in [0:8] do oam := oam.set! (4 * i) 0
  return { testPPU with oam, mask := 8 }

#guard
  let s := clocks { eight with oam := eight.oam.set! 32 0 } 129
  let t := tick s
  s.pixels.used == 32 && s.status == 0 && t.status == 0x20 &&
    (clocks t 6).pixels.evalDone

#guard
  let s := clocks { eight with oam := eight.oam.set! 37 0 } 131
  let t := clocks { eight with oam := eight.oam.set! 36 0 } 256
  s.status == 0 && (tick s).status == 0x20 && t.status == 0

-- In 8×16 mode, the first real sprite uses the lower bank, the second an
-- odd tile in the upper bank, and all unused slots still fetch tile $FF.
#guard
  let oam := (ByteArray.mk #[0,2,0x80,7,0,3,0,9]).copySlice 0 testPPU.oam 0 8
  let s := clocks { testPPU with cart := Cartridge.cpuWrite (Cartridge.blank 4) 0xc000 7, ctrl := 0x20, oam } 261
  let t := clocks s 8
  let u := clocks t 8
  let v := clocks u 44
  s.pixels.fetchAddr == 0x37 && !s.cart.parts.a12.a12 &&
    t.pixels.fetchAddr == 0x1020 && t.cart.parts.a12.a12 && t.cart.parts.a12.counter == 7 &&
    u.pixels.fetchAddr &&& 0x1fe0 == 0x1fe0 && u.cart.parts.a12.counter == 7 &&
    v.pixels.fetchAddr == 0x2000 && !v.cart.parts.a12.a12

-- Opposite banks should clock once in each visible line. In the reversed
-- arrangement the idle dot keeps A12 from qualifying at the first tile.
#guard
  let s := clocks { testPPU with cart := Cartridge.cpuWrite (Cartridge.blank 4) 0xc000 5, ctrl := 8 } 260
  let t := tick s
  s.cart.parts.a12.counter == 0 && t.cart.parts.a12.counter == 5 && (clocks t 341).cart.parts.a12.counter == 4

#guard
  let s := clocks { testPPU with cart := Cartridge.cpuWrite (Cartridge.blank 4) 0xc000 5, ctrl := 16 } 325
  let t := clocks s 21
  s.cart.parts.a12.counter == 5 && t.cart.parts.a12.counter == 5 && (clocks s 341).cart.parts.a12.counter == 4

-- Check both unused nametable addresses and the four OAM bus phases.
#guard
  let oam := (ByteArray.mk #[0, 0x21, 0x42, 0x93]).copySlice 0 testPPU.oam 0 4
  let s := clocks { testPPU with oam, t := 0x0405 } 256
  let a := tick s
  let b := tick a
  let c := tick b
  let d := tick c
  s.v == 0x1400 && a.v == 0x1405 && a.pixels.fetchAddr == 0x2400 &&
    c.pixels.fetchAddr == 0x2405 && a.oamData == 0 && b.oamData == 0x21 &&
    c.oamData == 0x42 && d.oamData == 0x93 && (clocks d 4).oamData == 0x93

-- Refresh the selected OAM row before the pre-render sprite fetches.
#guard
  let oam := (ByteArray.mk #[3, 4, 5, 6, 7, 8, 9, 10]).copySlice 0 testPPU.oam 24 8
  let s := clocks { testPPU with scanline := 261, oamAddr := 29, oam } 8
  s.oam.extract 0 8 == oam.extract 24 32 && s.pixels.used == 0

-- During a refill on an address dot the renderer still drives MMC3 A12.
#guard
  let cart := Cartridge.cpuWrite (Cartridge.blank 4) 0xc000 5
  let s := tick { testPPU with cart, ctrl := 16, dot := 4, cycles := 10, refillAt := 11 }
  s.cart.parts.a12.a12 && s.cart.parts.a12.counter == 5

-- The first tile has one high-plane pixel in bank 0. Bank 1 has a
-- low-plane pixel for tile 0 and no high-plane pixel for tile $FE.
private def pxrom : Cartridge.State :=
  let chr := (((testPPU.cart.chip .chr).set! 0xfe8 0x80).set! 0x1000 0x80).set! 0xfef 0xff
  let c := Cartridge.cpuWrite (Cartridge.blank 9 (chrRom := chr)) 0xc000 1
  Cartridge.cpuWrite c 0xe000 1

-- The address dot alone cannot move the latch. A simultaneous PPUDATA
-- refill and the shifter both get the old byte. The next tile uses bank 1.
#guard
  let cart := Cartridge.ppuWrite pxrom 0x2000 0xfe
  let s := clocks { testPPU with cart, ctrl := 16, scanline := 261, dot := 320 } 7
  let t := tick { s with refillAt := s.cycles + 1 }
  let u := clocks (tick s) (13 + 9)
  s.pixels.fetchAddr == 0x1fe8 && s.cart.regs[6]! == 0 &&
    t.cart.regs[6]! == 1 && t.buffer == 0x80 && t.pixels.bgHi &&& 255 == 0x80 &&
    photo u 0 9 == [2,0,0,0,0,0,0,0,1]

-- The first sprite's high plane switches the low table for the second sprite.
#guard
  let oam := (ByteArray.mk #[0,0xfe,0,0,0,0,0,8]).copySlice 0 testPPU.oam 0 8
  let s := clocks { testPPU with cart := pxrom, oam } 263
  let t := tick s
  s.pixels.fetchAddr == 0x0fe8 && s.cart.regs[5]! == 0 &&
    t.cart.regs[5]! == 1 && photo (clocks t (77 + 9)) 256 9 == [18,0,0,0,0,0,0,0,17]

-- Blank on the data dot of the first sprite. Point the CPU port elsewhere,
-- then resume on a data dot whose address dot was blank. Only the next
-- complete fetch may select FE or load the high plane.
#guard
  let oam := (ByteArray.mk #[1,0xfe,0,0,1,0xfe,0,8]).copySlice 0 testPPU.oam 0 8
  let start := { testPPU with cart := pxrom, mask := 0x18, oam, scanline := 1, cycles := 89683 }
  let off := cpuWrite (clocks start 262) 0x2001 0
  let addr := cpuWrite (clocks off 12) 0x2006 0
  let addr := cpuWrite (clocks addr 12) 0x2006 0
  let on := cpuWrite (clocks addr 24) 0x2001 0x18
  let resumed := clocks on 2
  let next := clocks resumed 8
  (tick off).pixels.fetchAddr == 0x0fe8 && (clocks off 2).cart.regs[5]! == 0 &&
    on.v == 0 && !rendering (tick on) && resumed.dot == 312 && rendering resumed &&
    resumed.cart.regs[5]! == 0 && resumed.pixels.spriteHi == 0 &&
    next.cart.regs[5]! == 1 && next.pixels.spriteHi == 0x8000000000000000

-- The first unused 8×16 slot reads tile $FF with both flip bits set.
-- Scanline 7 reaches $1FEF, even though no bits reach the sprite shifters.
#guard
  let render := fun line => clocks { testPPU with cart := pxrom, ctrl := 0x20, scanline := line } 264
  let s := render 7
  (render 6).cart.regs[6]! == 0 && s.pixels.fetchAddr == 0x1fef &&
    s.cart.regs[6]! == 1 && s.pixels.spriteHi == 0

-- $2006 presents a trigger address. Only the $2007 read moves the latch,
-- and the CPU receives that trigger's old-bank byte one read later.
#guard
  let s := cpuWrite (cpuWrite { testPPU with cart := pxrom, mask := 0 } 0x2006 0x0f) 0x2006 0xe8
  let a := clocks s 2
  let (before, b) := cpuRead a 0x2007
  let (trigger, _) := cpuRead b 0x2007
  a.cart.regs[5]! == 0 && before == 0 && trigger == 0x80 &&
    b.cart.regs[5]! == 1 && Cartridge.ppuRead b.cart 0 == 0x80

end Lemurs.NES.PPU.RenderTests
