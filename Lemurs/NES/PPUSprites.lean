import Lemurs.NES.PPUTypes

/-!
Secondary OAM and the eight sprite fetch windows of the NTSC PPU.
See https://www.nesdev.org/wiki/PPU_sprite_evaluation and
https://www.nesdev.org/wiki/PPU_OAM.
-/
namespace Lemurs.NES.PPU

private def clearSlot (s : State) : State :=
  let p := s.pixels
  let p := if s.dot == 1 then
      { p with used := 0, evalDone := false, zeroSelected := false, overflowReads := 0 }
    else p
  let p := if s.dot &&& 1 == 0 then
      { p with secondary := p.secondary.set! ((s.dot - 1) >>> 1) 0xff }
    else p
  { s with pixels := p, oamData := 0xff }

/-- Evaluate the byte read on the preceding odd dot. The primary OAM address
is a six-bit sprite number followed by a two-bit byte number. Both can advance
independently after secondary OAM fills. -/
private def evaluate (s : State) : State :=
  let p := s.pixels
  let addr := s.oamAddr
  let next := (addr + 4) &&& 0xff
  let y := s.oamData.toNat
  let height := if s.ctrl &&& 0x20 == 0 then 8 else 16
  let inRange := y <= s.scanline && s.scanline < y + height
  if p.evalDone then
    { s with oamAddr := next &&& 0xfc, oamData := p.secondary[p.used &&& 31]! }
  else if p.used < 32 then
    -- An out-of-range Y stays in the first free slot until the next Y replaces it.
    let secondary := p.secondary.set! p.used s.oamData
    let copy := p.used &&& 3 != 0 || inRange
    let addr' := if copy then (addr + 1) &&& 0xff else next
    let p := { p with secondary, used := p.used + copy.toNat, evalDone := addr' < addr
                      zeroSelected := p.zeroSelected || (s.dot == 66 && copy) }
    { s with pixels := p, oamAddr := addr' }
  else
    -- Writes now read secondary OAM. On a match, complete the three trailing
    -- reads. On a miss, scan diagonally with no carry from m into n.
    let bus := p.secondary[(4 - p.overflowReads) &&& 3]!
    if p.overflowReads != 0 || inRange then
      let left := if p.overflowReads == 0 then 3 else p.overflowReads - 1
      let addr' := (addr + 1) &&& (if left == 0 then 0xfc else 0xff)
      { s with status := s.status ||| 0x20, oamAddr := addr', oamData := bus
               pixels := { p with overflowReads := left, evalDone := left == 0 } }
    else
      let addr' := (next &&& 0xfc) ||| ((addr + 1) &&& 3)
      { s with oamAddr := addr', oamData := bus
               pixels := { p with evalDone := next < addr } }

/-- Dots 1–256. Only visible scanlines evaluate sprites. On the pre-render line,
a nonzero OAM row address can refresh that row into the first eight bytes. -/
def evalSpriteTick (s : State) : State :=
  if s.scanline == 261 then
    if s.dot <= 8 && s.oamAddr >= 8 then
      let i := s.dot - 1
      { s with oam := s.oam.set! i s.oam[(s.oamAddr &&& 0xf8) + i]! }
    else s
  else if s.dot <= 64 then clearSlot s
  else if s.dot &&& 1 != 0 then { s with oamData := s.oam[s.oamAddr]! }
  else evaluate s

/-- In 8×16 mode bit 0 of the tile selects the bank even for an empty ($FF)
slot. Reflect the row before selecting the upper or lower half. -/
def spriteAddress (s : State) (base : Nat) : Nat :=
  let sec := s.pixels.secondary
  let y := sec[base]!.toNat
  let tile := sec[base + 1]!.toNat
  let row := ((if s.scanline == 261 then 255 else s.scanline) + 256 - y) &&& 15
  let row := if sec[base + 2]! &&& 0x80 != 0 then row ^^^ 15 else row
  let high := s.dot &&& 2 != 0
  let fine := (row &&& 7) ||| (if high then 8 else 0)
  if s.ctrl &&& 0x20 != 0 then
    ((tile &&& 1) <<< 12) ||| ((tile &&& 0xfe) <<< 4) ||| ((row &&& 8) <<< 1) ||| fine
  else
    ((s.ctrl.toNat &&& 8) <<< 9) ||| (tile <<< 4) ||| fine

/-- Assemble the eight output bits for this fetched sprite. Keep the first
opaque pixel in OAM order, including sprites behind the background. Bit 5 is
priority, bit 6 marks sprite zero. PPUMASK is applied later at the visible dot. -/
private def loadSprite (p : PixelState) (base : Nat) (high : UInt8) : PixelState := Id.run do
  let attr := p.secondary[base + 2]!
  let x := p.secondary[base + 3]!.toNat
  let zero : UInt8 := if base == 0 && p.zeroSelected then 0x40 else 0
  let palette : UInt8 := (attr &&& 3) <<< 2
  let priority : UInt8 := attr &&& 0x20
  let flags := zero ||| priority ||| palette ||| 0x10
  let mut row := p.sprites
  for i in [0:min 8 (256 - x)] do
    let bit := (if attr &&& 0x40 != 0 then i else 7 - i).toUInt8
    let lo : UInt8 := (p.spriteLo >>> bit) &&& 1
    let hi : UInt8 := (high >>> bit) &&& 1
    let color := lo ||| (hi <<< 1)
    if color != 0 && row[x + i]! == 0 then
      row := row.set! (x + i) (flags ||| color)
  return { p with sprites := row }

/-- Dots 257–320. The OAM bus reads Y, index, attributes, X, then holds X.
Each slot places two unused nametable addresses and both pattern bytes on the
external bus. The byte transfer follows address presentation by one dot. -/
def fetchSpriteTick (s : State) : State :=
  let phase := (s.dot - 1) &&& 7
  let base := ((s.dot - 257) >>> 3) <<< 2
  let p := if s.dot == 257 then
      { s.pixels with sprites := ByteArray.mk (Array.replicate 256 0), spriteX := 0 }
    else s.pixels
  -- Dot 257 latches the low byte before reloading horizontal scroll. The high
  -- address pins already reflect the new nametable when the byte is read.
  let v := if s.dot == 257 then (s.v &&& 0x7be0) ||| (s.t &&& 0x041f) else s.v
  let nt := 0x2000 ||| (v &&& 0xf00) ||| (s.v &&& 0xff)
  let s := { s with v, oamAddr := 0, oamData := p.secondary[base + min 3 phase]!, pixels := p }
  if phase &&& 1 == 0 then
    let addr := if phase < 4 then nt else spriteAddress s base
    observe { s with pixels := { p with fetchAddr := addr } } addr
  else if phase < 4 then s
  else
    let data := Cartridge.ppuRead s.cart p.fetchAddr
    let p := if phase == 5 then { p with spriteLo := data }
      else if base >= p.used || s.scanline == 261 then p
      else loadSprite p base data
    { s with pixels := p }

end Lemurs.NES.PPU
