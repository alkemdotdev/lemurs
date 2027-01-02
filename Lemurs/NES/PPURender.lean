import Lemurs.NES.PPUSprites

/-!
Background fetches, scroll transfers and visible pixel selection.
See https://www.nesdev.org/wiki/PPU_signals,
https://www.nesdev.org/wiki/PPU_rendering and
https://www.nesdev.org/wiki/PPU_scrolling.
-/
namespace Lemurs.NES.PPU

private def backgroundAddress (s : State) (phase : Nat) : Nat :=
  let v := s.v
  if phase == 1 then 0x2000 ||| (v &&& 0xfff)
  else if phase == 3 then
    0x23c0 ||| (v &&& 0xc00) ||| ((v >>> 4) &&& 0x38) ||| ((v >>> 2) &&& 7)
  else
    ((s.ctrl.toNat &&& 16) * 256) ||| (s.pixels.tile.toNat * 16) |||
      (if phase == 7 then 8 else 0) ||| ((v >>> 12) &&& 7)

private def shift (p : PixelState) : PixelState :=
  { p with bgLo := p.bgLo <<< 1, bgHi := (p.bgHi <<< 1) ||| 1
           attrLo := p.attrLo <<< 1, attrHi := p.attrHi <<< 1 }

private def loadTile (p : PixelState) (high : UInt8) : PixelState :=
  let lo : UInt16 := if p.tileAttr &&& 1 != 0 then 255 else 0
  let hi : UInt16 := if p.tileAttr &&& 2 != 0 then 255 else 0
  { p with bgLo := (p.bgLo &&& 0xff00) ||| p.pattern.toUInt16
           bgHi := (p.bgHi &&& 0xff00) ||| high.toUInt16
           attrLo := (p.attrLo &&& 0xff00) ||| lo, attrHi := (p.attrHi &&& 0xff00) ||| hi }

/-- Dots 1–256 and 321–336. Present addresses on odd dots, sample on even dots.
Transfer the fetched tile after shifting out the last pixel of the current tile. -/
private def backgroundTick (s : State) (clock : Bool) : State :=
  let phase := s.dot &&& 7
  let p := if clock then shift s.pixels else s.pixels
  if phase &&& 1 != 0 then
    if !rendering s then { s with pixels := p } else
    let addr := backgroundAddress s phase
    observe { s with pixels := { p with fetchAddr := addr } } addr
  else if !clock then s
  else
    let (data, cart) := Cartridge.ppuFetch s.cart p.fetchAddr
    let s := { s with cart }
    if phase == 2 then { s with pixels := { p with tile := data } }
    else if phase == 4 then
      let quadrant := ((s.v >>> 4) &&& 4) ||| (s.v &&& 2)
      { s with pixels := { p with tileAttr := (data >>> quadrant.toUInt8) &&& 3 } }
    else if phase == 6 then { s with pixels := { p with pattern := data } }
    else
      let v := incX s.v
      { s with pixels := loadTile p data, v := if s.dot == 256 then incY v else v }

private def backgroundPixel (p : PixelState) (fineX : Nat) : Nat :=
  let bit : UInt16 := 0x8000 >>> fineX.toUInt16
  let color := (if p.bgLo &&& bit == 0 then 0 else 1) + (if p.bgHi &&& bit == 0 then 0 else 2)
  if color == 0 then 0
  else color + (if p.attrLo &&& bit == 0 then 0 else 4) + (if p.attrHi &&& bit == 0 then 0 else 8)

private def putPixel (p : PixelState) (i : Nat) (color emphasis : UInt8) : PixelState :=
  let framebuffer := if p.framebuffer[i]! == color then p.framebuffer
    else p.framebuffer.set! i color
  let emphasis := if p.emphasis[i]! == emphasis then p.emphasis else p.emphasis.set! i emphasis
  { p with framebuffer, emphasis }

private def keepPixel (s : State) (index : Nat) : State :=
  -- Pixel storage is write-only from the machine's perspective. Preserve
  -- all sprite shifting, collisions, fetches and vblank even without a sink.
  if s.scanline < s.pixels.firstRow then s else
  let color := s.palette[index]! &&& (if s.mask &&& 1 != 0 then 0x30 else 0x3f : UInt8)
  -- Nat.shiftLeft_eq: a fixed stride avoids allocating a big integer per pixel.
  let i := (s.scanline - s.pixels.firstRow) * 256 + (s.dot - 1)
  if i ≥ s.pixels.framebuffer.size then s else
  match s.region with
  | .ntsc => { s with pixels := putPixel s.pixels i color (s.mask >>> 5) }
  | region =>
    if region.isBorder (s.dot - 1) s.scanline then
      { s with pixels := putPixel s.pixels i Region.borderColor 0 }
    else { s with pixels := putPixel s.pixels i color (region.emphasis s.mask) }

/-- The top line follows a picture that lost a dot, if anything had been rendered. -/
@[inline] private def afterShort (s : State) : Bool :=
  s.scanline == 0 && !s.odd && s.skipsDot

/-- A light gun sees every pixel that the beam draws, kept or not. -/
@[noinline] private def sense (s : State) (index : Nat) : State :=
  let color := s.palette[index]! &&& (if s.mask &&& 1 != 0 then 0x30 else 0x3f : UInt8)
  { s with sensors := s.sensors.map fun gun ↦ gun.see (s.dot - 1) s.scanline color s.cycles }

private def outputPixel (s : State) (index : Nat) : State :=
  if s.sensors.isEmpty then keepPixel s index else keepPixel (sense s index) index

private def visiblePixel (s : State) : State :=
  let p := s.pixels
  let left := s.dot <= 8
  let bg := if s.mask &&& 8 == 0 || (left && s.mask &&& 2 == 0) then 0
    else backgroundPixel p s.fineX
  let early := s.dot == 1 && afterShort s
  let sp := if s.mask &&& 16 == 0 || (left && s.mask &&& 4 == 0) then 0
    else spritePixel p early
  let hit := sp &&& 0x40 != 0 && bg != 0 && s.dot != 256
  let index := if sp != 0 && (bg == 0 || sp &&& 0x20 == 0) then sp &&& 31 else bg
  outputPixel { s with pixels := { shiftSprites p early with hitPending := hit } } index

/-- Called on dots 0–340 of visible and pre-render lines. Pixel x is selected
at dot x+1, the collision flag reaches PPUSTATUS at x+2. The output records
the digital color code, without the subsequent composite video delay. -/
def renderTick (s : State) (bgClock : Bool := rendering s) : State :=
  let s := if s.pixels.hitPending then
      { s with status := s.status ||| 0x40, pixels := { s.pixels with hitPending := false } }
    else s
  if !rendering s then
    -- F_TB and the shift clock trail the mask by one dot. The final enabled
    -- address can still load its data, but blanking blocks a new fetch.
    let s := if bgClock && ((s.dot >= 1 && s.dot <= 256) || (s.dot >= 321 && s.dot <= 336))
             then backgroundTick s true else s
    let s := if s.pixels.oam2Inc then { s with pixels := stepSecondary s.pixels } else s
    if s.scanline < 240 && s.dot != 0 && s.dot <= 256 then
      let s := if s.pixels.spriteCounting then { s with pixels := blankSprites s.pixels } else s
      outputPixel s (if s.v &&& 0x3f00 == 0x3f00 then paletteIndex s.v else 0)
    else s
  else if s.dot == 0 then
    let s := spriteIdle s
    if s.scanline == s.region.preRenderLine then s
    -- On short frames the final dummy nametable read replaces the idle dot.
    else if afterShort s then { s with cart := (Cartridge.ppuFetch s.cart s.pixels.fetchAddr).2 }
    else observe s (backgroundAddress s 5)
  else if s.dot <= 256 then
    let s := if s.scanline < 240 then visiblePixel s else s
    backgroundTick (evalSpriteTick s) bgClock
  else if s.dot <= 320 then
    let s := if s.scanline == s.region.preRenderLine && s.dot >= 280 && s.dot <= 304 then
        { s with v := (s.v &&& 0x041f) ||| (s.t &&& 0x7be0) }
      else s
    -- bgClock samples rendering before the mask change on this dot.
    fetchSpriteTick s bgClock
  else
    let s := spriteIdle s
    if s.dot <= 336 then backgroundTick s bgClock
    else if s.dot &&& 1 != 0 then
      let addr := backgroundAddress s 1
      observe { s with pixels := { s.pixels with fetchAddr := addr } } addr
    else
      -- Nobody uses this byte, but an MMC5 finds the end of the line by it.
      let (tile, cart) := Cartridge.ppuFetch s.cart s.pixels.fetchAddr
      { s with cart, pixels := { s.pixels with tile } }

end Lemurs.NES.PPU
