import Lemurs.NES.PPUTypes

/-!
Secondary OAM and the eight sprite fetch windows of the PPU.
See https://www.nesdev.org/wiki/PPU_sprite_evaluation and
https://www.nesdev.org/wiki/PPU_OAM.
-/
namespace Lemurs.NES.PPU

private def clearSlot (s : State) : State :=
  let p := s.pixels
  let p := if s.dot == 1 then
      { p with used := 0, evalDone := false, zeroSelected := false, overflowReads := 0 }
    else p
  let p := if s.dot == 63 then { p with oam2Full := false } else p
  let p := if s.dot &&& 1 == 0 then
      { p with secondary := p.secondary.set! p.oam2Addr 0xff
               oam2Addr := if s.dot == 64 then 0 else (p.oam2Addr + 1) &&& 31 }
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
    -- Both a rejected Y and a copied out-of-range X reset the byte counter.
    -- X still advances one byte before the reset, so a misaligned sprite can overlap.
    let addr' := if !copy then next &&& 0xfc
      else if p.used &&& 3 == 3 && !inRange then (addr + 1) &&& 0xfc
      else (addr + 1) &&& 0xff
    let used := p.used + copy.toNat
    let p := { p with secondary, used, evalDone := if copy then addr == 255 else next < addr
                      oam2Addr := used &&& 31, oam2Full := used == 32
                      zeroSelected := p.zeroSelected || (s.dot == 66 && copy) }
    { s with pixels := p, oamAddr := addr' }
  else
    -- Writes now read secondary OAM. On a match, complete the three trailing
    -- reads. On a miss, scan diagonally with no carry from m into n.
    -- With writes disabled, the secondary address remains at zero even
    -- while a ninth in-range candidate advances the primary counter.
    let bus := p.secondary[0]!
    if p.overflowReads != 0 || inRange then
      let left := if p.overflowReads == 0 then 3 else p.overflowReads - 1
      let addr' := (addr + 1) &&& (if left == 0 then 0xfc else 0xff)
      { s with status := s.status ||| 0x20, oamAddr := addr', oamData := bus
               pixels := { p with overflowReads := left, evalDone := left == 0 } }
    else
      let addr' := (next &&& 0xfc) ||| ((addr + 1) &&& 3)
      { s with oamAddr := addr', oamData := bus
               pixels := { p with evalDone := next < addr } }

/-- Each OAM row has eight primary bytes and one secondary byte. When the
pre-render line switches row selects after the bit lines are driven, the source
row overwrites the selected destination. The address of primary OAM selects the
source and the one of secondary OAM the destination. That one is zero unless the
program stopped drawing in the middle of a line and did not resume in this picture.
On some alignments of the clocks a row also changes at the moment when drawing stops
or resumes. This model leaves that out.

* https://www.nesdev.org/wiki/Errata describes all three cases under "Sprites".
* https://www.nesdev.org/wiki/PPU_signals tells how the address moves. Its step on dot 321
  opens the window in which a program can stop "without setting up the conditions for OAM
  corruption later on".
* https://www.nesdev.org/wiki/User:Fiskbit tested when a program stops. At about dots 0 to 125
  and 254 to 318 it loses one row at the next start, and dots 319 to 340 are safe. -/
private def refreshRow (s : State) : State :=
  let src := s.oamAddr >>> 3
  let dst := s.pixels.oam2Addr
  if src == dst || !s.region.corruptsSprites then s
  else
    let oam := s.oam.copySlice (src * 8) s.oam (dst * 8) 8
    let sec := s.pixels.secondary
    let secondary := sec.set! dst sec[src]!
    { s with oam, pixels := { s.pixels with secondary } }

/-- The secondary address counter holds after wrapping. Three strobes per
rendered line reset it. Missing a strobe can leave the fetches reading one byte. -/
private def advanceSecondary (p : PixelState) : PixelState :=
  if p.oam2Full then p
  else { p with oam2Addr := (p.oam2Addr + 1) &&& 31, oam2Full := p.oam2Addr == 31 }

/-- A fetch issues its increment for the following dot. The last request
before blanking completes, even when blanking interrupts the fetch window. -/
def stepSecondary (p : PixelState) : PixelState :=
  if p.oam2Inc then { advanceSecondary p with oam2Inc := false } else p

private def resetSecondary (p : PixelState) : PixelState :=
  { p with oam2Addr := 0, oam2Full := false }

/-- Dots 1–256. Only visible scanlines evaluate sprites. -/
def evalSpriteTick (s : State) : State :=
  let s := if s.dot == 255 then { s with pixels := resetSecondary s.pixels } else s
  if s.scanline == s.region.preRenderLine then
    if s.dot == 1 then refreshRow s else s
  else if s.dot <= 64 then clearSlot s
  else if s.dot &&& 1 != 0 then { s with oamData := s.oam[s.oamAddr]! }
  else evaluate s

private def spriteInRange (s : State) : Bool :=
  let y := s.pixels.spriteY.toNat
  let line := s.scanline &&& 255
  let height := if s.ctrl &&& 0x20 != 0 then 16 else 8
  y <= line && line < y + height

/-- The pre-render line uses the low eight bits of its number, so stale secondary
OAM can supply a row for scanline zero. Tile bit 0 selects the 8×16 bank
even for an empty ($FF) slot. Reflect before selecting the upper/lower half. -/
private def spriteAddress (s : State) : Nat :=
  let tile := s.pixels.spriteTile.toNat
  let row := (s.scanline + 256 - s.pixels.spriteY.toNat) &&& 15
  let row := if s.pixels.spriteAttr &&& 0x80 != 0 then row ^^^ 15 else row
  let fine := (row &&& 7) ||| (if s.dot &&& 2 != 0 then 8 else 0)
  if s.ctrl &&& 0x20 != 0 then
    ((tile &&& 1) * 4096) ||| ((tile &&& 0xfe) * 16) ||| ((row &&& 8) * 2) ||| fine
  else
    ((s.ctrl.toNat &&& 8) * 512) ||| (tile * 16) ||| fine

private def putLane (word offset : UInt64) (value : UInt8) : UInt64 :=
  (word &&& ~~~(0xff <<< offset)) ||| (value.toUInt64 <<< offset)

private def reflect (b : UInt8) : UInt8 :=
  let b : UInt8 := (b <<< 4) ||| (b >>> 4)
  let b : UInt8 := ((b &&& 0x33) <<< 2) ||| ((b >>> 2) &&& 0x33)
  ((b &&& 0x55) <<< 1) ||| ((b >>> 1) &&& 0x55)

private def latchSprite (p : PixelState) (phase : Nat) (offset : UInt64) (b : UInt8) :
    PixelState :=
  match phase with
  | 0 => { p with spriteY := b }
  | 1 => { p with spriteTile := b }
  | 2 =>
    let zero : UInt8 := if offset == 0 && p.zeroSelected then 0x40 else 0
    let priority : UInt8 := b &&& 0x20
    let palette : UInt8 := (b &&& 3) <<< 2
    let flags := zero ||| priority ||| palette ||| 0x10
    { p with spriteAttr := b, spriteFlags := putLane p.spriteFlags offset flags }
  | 3 => { p with spriteX := putLane p.spriteX offset b }
  | _ => p

/-- Each slot reads Y, tile, attributes and X, then holds X. Blanking can
interrupt any of these reads or either pattern load independently. The
previous dot must have presented a pattern address to complete a read. -/
def fetchSpriteTick (s : State) (wasRendering : Bool) : State :=
  let phase := (s.dot - 1) &&& 7
  let offset := ((s.dot - 257) &&& 56).toUInt64
  let p := stepSecondary s.pixels
  let data := p.secondary[p.oam2Addr]!
  let p := { latchSprite p phase offset data with oam2Inc := phase < 3 || phase == 7 }
  -- Dot 257 latches the low byte before reloading horizontal scroll. The high
  -- address pins already reflect the new nametable when the byte is read.
  let v := if s.dot == 257 then (s.v &&& 0x7be0) ||| (s.t &&& 0x041f) else s.v
  let nt := 0x2000 ||| (v &&& 0xf00) ||| (s.v &&& 0xff)
  let s := { s with v, oamAddr := 0, oamData := data, pixels := p }
  if phase &&& 1 == 0 then
    let addr := if phase < 4 then nt else spriteAddress s
    observe { s with pixels := { p with fetchAddr := addr } } addr
  else if !wasRendering then s
  -- The PPU reads the name table twice here and drops both bytes.
  else if phase < 4 then
    if s.cart.fetches then { s with cart := (Cartridge.ppuFetch s.cart p.fetchAddr).2 } else s
  else
    -- Even empty slots read pattern bytes and can switch an MMC2 bank.
    let (bits, cart) := Cartridge.ppuFetch s.cart p.fetchAddr
    let bits := if spriteInRange s then bits else 0
    let bits := if p.spriteAttr &&& 0x40 != 0 then reflect bits else bits
    let p := if phase == 5 then { p with spriteLo := putLane p.spriteLo offset bits }
      else { p with spriteHi := putLane p.spriteHi offset bits }
    { s with pixels := p, cart }

/-- The final X address advances on dot 321. Only a rendered dot 339 arms
the counters for the next line. Otherwise the shifters stay active at X=0. -/
def spriteIdle (s : State) : State :=
  let p := if s.dot == 321 then stepSecondary s.pixels
    else if s.dot == 339 then { resetSecondary s.pixels with spriteCounting := true }
    else s.pixels
  { s with pixels := p, oamData := p.secondary[p.oam2Addr]! }

private def laneHigh : UInt64 := 0x8080808080808080

/-- Return one bit per nonzero counter. Adding 127 to the low seven bits
cannot carry into another byte and sets bit 7 exactly for nonzero low bits. -/
private def counting (p : PixelState) : UInt64 :=
  if !p.spriteCounting then 0 else
    let low := ~~~laneHigh
    (((p.spriteX &&& low) + low) ||| p.spriteX) &&& laneHigh

/-- Counters keep running during forced blank, but no pattern bits shift. -/
def blankSprites (p : PixelState) : PixelState :=
  if !p.spriteCounting then p else
    let active := counting p
    { p with spriteX := p.spriteX - (active >>> 7), spriteCounting := active != 0 }

private def shiftPlane (plane hold : UInt64) : UInt64 :=
  (plane &&& hold) ||| (((plane <<< 1) &&& 0xfefefefefefefefe) &&& ~~~hold)

/-- Select the first opaque sprite before applying background priority. The
missing cycle on a short frame lets the first bit out before the X gate closes. -/
def spritePixel (p : PixelState) (early : Bool) : Nat :=
  let waiting := if early then 0 else counting p
  let shown := (p.spriteLo ||| p.spriteHi) &&& laneHigh &&& ~~~waiting
  if shown == 0 then 0 else
    let first := shown &&& (0 - shown)
    let offset : UInt64 := (if first &&& 0xffffffff00000000 == 0 then 0 else 32) +
      (if first &&& 0xffff0000ffff0000 == 0 then 0 else 16) +
      (if first &&& 0xff00ff00ff00ff00 == 0 then 0 else 8)
    let flags := (p.spriteFlags >>> offset).toUInt8.toNat
    flags + (if p.spriteLo &&& first == 0 then 0 else 1) +
      (if p.spriteHi &&& first == 0 then 0 else 2)

def shiftSprites (p : PixelState) (early : Bool) : PixelState :=
  let active := counting p
  let hold : UInt64 := if early then 0 else (active >>> 7) * 255
  { p with spriteLo := shiftPlane p.spriteLo hold, spriteHi := shiftPlane p.spriteHi hold
           spriteX := p.spriteX - (active >>> 7), spriteCounting := active != 0 }

end Lemurs.NES.PPU
