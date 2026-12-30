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
  let s := clocks { testPPU with cart := { mapper := 4, latch := 7 }, ctrl := 0x20, oam } 261
  let t := clocks s 8
  let u := clocks t 8
  let v := clocks u 44
  s.pixels.fetchAddr == 0x37 && !s.cart.a12 &&
    t.pixels.fetchAddr == 0x1020 && t.cart.a12 && t.cart.counter == 7 &&
    u.pixels.fetchAddr &&& 0x1fe0 == 0x1fe0 && u.cart.counter == 7 &&
    v.pixels.fetchAddr == 0x2000 && !v.cart.a12

-- Opposite banks should clock once in each visible line. In the reversed
-- arrangement the idle dot keeps A12 from qualifying at the first tile.
#guard
  let s := clocks { testPPU with cart := { mapper := 4, latch := 5 }, ctrl := 8 } 260
  let t := tick s
  s.cart.counter == 0 && t.cart.counter == 5 && (clocks t 341).cart.counter == 4

#guard
  let s := clocks { testPPU with cart := { mapper := 4, latch := 5 }, ctrl := 16 } 325
  let t := clocks s 21
  s.cart.counter == 5 && t.cart.counter == 5 && (clocks s 341).cart.counter == 4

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

end Lemurs.NES.PPU.RenderTests
