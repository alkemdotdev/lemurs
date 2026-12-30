import Lemurs.NES.PPU

/-! NTSC sprite counters, pattern shifts and secondary OAM across rendering transitions. -/
namespace Lemurs.NES.PPU.SpritePipelineTests

private def clocks (s : State) (n : Nat) : State := Id.run do
  let mut s := s
  for _ in [0:n] do s := tick s
  return s

private def base : State :=
  { cart := {}, mask := 0x1e, palette := ⟨(Array.range 32).map Nat.toUInt8⟩ }

-- Every byte counts down independently. A borrow must never reach a neighbor.
#guard
  (List.range 256).all fun x ↦
    let word := x.toUInt64 * 0x0100010001000100 + 0x00ff008000010000
    let p := blankSprites { spriteX := word, spriteCounting := true }
    p.spriteX == (x - 1).toUInt64 * 0x0100010001000100 + 0x00fe007f00000000

-- The first opaque unit wins, even when all eight overlap. A shifted-out
-- bit cannot enter the adjoining unit.
#guard
  (List.range 8).all fun i ↦
    let shift := (i * 8).toUInt64
    let p : PixelState := { spriteLo := 0x8080808080808080 <<< shift,
                             spriteFlags := 0x1716151413121110 }
    spritePixel p false == 17 + i && (shiftSprites p false).spriteLo == 0

-- X counts through forced blank. The pattern waits until rendering resumes.
#guard
  let p : PixelState := { spriteLo := 0x80, spriteX := 7, spriteCounting := true
                          spriteFlags := 0x50 }
  let s := clocks { base with mask := 0, pixels := p, scanline := 1 } 12
  let t := tick { s with mask := 0x1e }
  s.pixels.spriteX == 0 && s.pixels.spriteLo == 0x80 &&
    t.pixels.framebuffer[268]! == 17 && t.pixels.spriteLo == 0

-- Dot 339 arms the counter. Missing it leaves a newly fetched pattern ready
-- for immediate output, regardless of the X latch.
#guard
  let p : PixelState := { spriteLo := 0x80, spriteX := 31, spriteFlags := 0x50 }
  let s := { base with dot := 338, pixels := p }
  let a := clocks s 4
  let b := tick { clocks { s with mask := 0 } 3 with mask := 0x1e }
  a.pixels.framebuffer[256]! == 0 && b.pixels.framebuffer[256]! == 17

-- Skip reloading after the last visible dot. The next line still has the
-- unused second pattern bit, and the first pixel at X=255 cannot collide.
#guard
  let p : PixelState := { spriteLo := 0xc0, spriteFlags := 0x50, bgLo := 0x8000 }
  let s := tick { base with dot := 255, pixels := p }
  let t := clocks { s with mask := 0 } 80
  let u := clocks { t with mask := 0x1e } 6
  !s.pixels.hitPending && t.pixels.spriteLo == 0x80 &&
    u.pixels.framebuffer[256]! == 17

-- The low eight bits of the pre-render line select row 5 of a stale
-- sprite at Y=0. On the short frame its first bit escapes at X=0.
private def firstLine (odd : Bool) (y : UInt8) : State :=
  let sec := (ByteArray.mk #[y, 3, 0, 13]).copySlice 0 base.pixels.secondary 0 4
  let cart := Cartridge.ppuWrite base.cart 0x35 0x80
  let s := { base with cart, scanline := 261, dot := 254, odd
                       pixels := { secondary := sec, zeroSelected := true } }
  clocks s (if odd then 100 else 101)

#guard
  let normal := (firstLine false 0).pixels.framebuffer
  let short := (firstLine true 0).pixels.framebuffer
  let outside := (firstLine false 8).pixels.framebuffer
  normal[13]! == 17 && normal[0]! == 0 && short[13]! == 0 && short[0]! == 17 &&
    outside[13]! == 0

private def fetch : State :=
  { base with dot := 254, scanline := 12
              pixels := { secondary := ⟨(Array.range 32).map Nat.toUInt8⟩, oam2Full := true,
                          used := 32, evalDone := true } }

-- Missing the reset at 255 freezes all reads at the wrapped index. With
-- normal rendering the next wrap happens at 321, then 339 clears the flag.
#guard
  let normal := clocks fetch 66
  let wrap := tick normal
  let frozen := clocks { tick { fetch with mask := 0 } with mask := 0x1e } 65
  normal.pixels.oam2Addr == 31 && !normal.pixels.oam2Full &&
    wrap.pixels.oam2Addr == 0 && wrap.pixels.oam2Full &&
    !(clocks wrap 18).pixels.oam2Full &&
    frozen.pixels.oam2Full && frozen.pixels.spriteX == 0 && frozen.pixels.spriteTile == 0

-- The last increment request completes during blanking. Only the subsequent
-- requests are suppressed, so OAMDATA shows secondary byte 24 after fetch.
#guard
  let a := clocks fetch 13
  let b := clocks { a with mask := 0 } 18
  let c := clocks { b with mask := 0x1e } 48
  a.dot == 267 && b.pixels.oam2Addr == 7 && c.pixels.oam2Addr == 24 &&
    (cpuRead c 0x2004).1 == 24

end Lemurs.NES.PPU.SpritePipelineTests
