import Lemurs.NES.PPURender

/-! Compile small, bounded parts of the dot-level reference to data. The
    accelerator still steps through every dot and performs each fetch. -/
namespace Lemurs.NES.Accelerator
open PPU

private def table (name ty : String) (size : Nat) (f : Nat → Nat) : String :=
  let rows := (List.range ((size + 15) / 16)).map fun row ↦
    String.intercalate ", " (((List.range 16).map (· + row * 16)).filter (· < size)
      |>.map (fun i ↦ toString (f i)))
  s!"static {name}: [{ty}; {size}] = [\n    " ++ String.intercalate ",\n    " rows ++ ",\n];\n"

/-- An identity palette recovers the address selected by renderTick. Bit
    seven records a pending sprite-zero collision. The rightmost pixel
    suppresses only the hit, handled separately by the consumer. -/
private def mixColor (n : Nat) : Nat :=
  let bg := n &&& 15
  let sp := n >>> 4
  let plane := fun bit ↦ if bg &&& bit == 0 then (0 : UInt16) else 0x8000
  let lane := fun bit ↦ if sp &&& bit == 0 then (0 : UInt64) else 0x80
  let pixels : PixelState := {
    bgLo := plane 1, bgHi := plane 2, attrLo := plane 4, attrHi := plane 8
    spriteLo := lane 1, spriteHi := lane 2, spriteFlags := (sp &&& 0x7c).toUInt64
  }
  let s : State := { cart := {}, scanline := 1, dot := 1, mask := 0x1e, pixels
                     palette := ⟨(Array.range 32).map Nat.toUInt8⟩ }
  let p := (renderTick s true).pixels
  p.framebuffer[256]!.toNat ||| (if p.hitPending then 0x80 else 0)

-- incX changes the column and sometimes toggles the horizontal nametable.
-- The Y delta depends on just the five coarse and three fine row bits.
private def xDelta (v : Nat) : Nat := v ^^^ incX v
private def yDelta (key : Nat) : Nat :=
  let v := ((key &&& 31) <<< 5) ||| ((key >>> 5) <<< 12)
  v ^^^ incY v

def ppuRust : String :=
  s!"const DECAY_DOTS: u64 = {decayDots};\n" ++
  table "PALETTE_INDEX" "u8" 32 paletteIndex ++
  table "X_DELTA" "u16" 32 xDelta ++ table "Y_DELTA" "u16" 256 yDelta ++
  table "MIX" "u8" 2048 mixColor

#guard mixColor (0x51 * 16 + 2) == 0x91
#guard mixColor (0x71 * 16 + 2) == 0x82
#guard mixColor (0x71 * 16 + 0) == 0x11
#guard mixColor (0x50 * 16 + 4) == 0
#guard xDelta 31 == 0x41f
#guard yDelta (7*32+29) == 0x7ba0

-- Check every 15-bit scroll register, including both nametable bits that
-- the accelerator omits from the keys.
#guard Id.run do
  for v in [:32768] do
    let key := ((v >>> 5) &&& 31) ||| ((v >>> 7) &&& 224)
    if (v ^^^ xDelta (v &&& 31)) != incX v then return false
    if (v ^^^ yDelta key) != incY v then return false
  return true

end Lemurs.NES.Accelerator
