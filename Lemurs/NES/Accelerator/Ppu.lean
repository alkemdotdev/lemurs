import Lemurs.NES.PPURender

/-! Compile small, bounded parts of the dot-level reference to data. The
    native engine still steps through every dot and performs each fetch.
    The event-driven engine draws eight pixels at a time with `spread`. -/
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

/-- Eight pixels of one bit plane, leftmost in the lowest byte. A byte is
    $ff where the plane has a one, so it can select a color by masking. -/
private def spread (plane : Nat) : Nat :=
  (List.range 8).foldl (fun word x ↦
    if plane.testBit (7 - x) then word ||| (0xff <<< (8 * x)) else word) 0

/-- Choose one of four colors from two masks without a lookup. The first
    color and three differences are constant across a tile. -/
private def choose (c0 c1 c2 c3 lo hi : Bool) : Bool :=
  c0 ^^ (lo && (c0 ^^ c1)) ^^ (hi && (c0 ^^ c2)) ^^ (lo && hi && (c0 ^^ c1 ^^ c2 ^^ c3))

-- The formula works on each bit alone, so Booleans cover every color.
private theorem choose_eq : ∀ c0 c1 c2 c3 lo hi : Bool, choose c0 c1 c2 c3 lo hi =
    if hi then (if lo then c3 else c2) else (if lo then c1 else c0) := by decide

-- The event-driven engine counts MMC3 clocks a line at a time. Each tile fetch
-- holds A12 low for four dots, then at its pattern table for four dots.

/-- Between two fetches from the high table A12 is low for four dots. That
    never clocks an MMC3 in any region, whatever the phase of M2. -/
private theorem short_low (c : Boards.A12Counter) (dot : Nat) (high : c.a12 = true)
    (chip : c.chip ≠ .mcAcc) :
    (c.observe 0x2000 dot).observe 0x1000 (dot + 4) =
      { c with lowSince := dot } := by
  have : c.region.cyclesIn (dot + 4 - c.m2Phase) < c.region.cyclesIn (dot - c.m2Phase) + 3 := by
    cases c.region <;> simp only [Region.cyclesIn] <;> omega
  simp [Boards.A12Counter.observe, high, this, chip]

/-- The same two edges on an MC-ACC clock the counter if no fall came before
    them in the group of eight, whatever the time between them. -/
private theorem mc_acc_low (c : Boards.A12Counter) (dot later : Nat) (high : c.a12 = true)
    (chip : c.chip = .mcAcc) :
    (c.observe 0x2000 dot).observe 0x1000 later =
      let counted := { c with lowSince := dot, falls := (c.falls + 1) &&& 7 }
      if c.falls = 0 then counted.clock else counted := by
  by_cases first : c.falls = 0 <;>
    simp [Boards.A12Counter.observe, Boards.A12Counter.clock, high, chip, first]

/-- After a fetch from the low table A12 has been low for at least twelve
    dots. The next fetch from the high table then always passes the filter. -/
private theorem long_low (r : Region) (since dot phase : Nat) (low : since + 12 ≤ dot)
    (m2 : phase < 3) : ¬ r.cyclesIn (dot - phase) < r.cyclesIn (since - phase) + 3 := by
  cases r <;> simp only [Region.cyclesIn] <;> omega

/-- What one region's beam does differently. Lines and dots count from zero. -/
private def beam (region : Region) : String :=
  let refreshed := (List.range region.lines).filter region.refreshes
  let emphasis := (List.range 8).map fun bits ↦ region.emphasis (32 * bits).toUInt8
  s!"    Beam \{ vblank_line: {region.vblankLine}, pre_render_line: {region.preRenderLine}, " ++
  s!"refreshed_lines: {refreshed.headD 0}..{refreshed.getLast?.elim 0 (· + 1)}, " ++
  s!"skips_dot: {region.skipsDot}, has_border: {region.isBorder 0 0}, " ++
  s!"corrupts_sprites: {region.corruptsSprites}, emphasis: {emphasis} },\n"

def ppuRust : String :=
  s!"static BEAMS: [Beam; {Region.all.length}] = [\n{String.join (Region.all.map beam)}];\n" ++
  s!"const DECAY_DOTS: u64 = {decayDots};\n" ++
  table "PALETTE_INDEX" "u8" 32 paletteIndex ++
  table "X_DELTA" "u16" 32 xDelta ++ table "Y_DELTA" "u16" 256 yDelta ++
  table "MIX" "u8" 2048 mixColor ++ table "SPREAD" "u64" 256 spread

#guard spread 0x80 == 0xff
#guard spread 0x05 == 0xff00ff0000000000
-- Pixel x of a tile is bit 7 - x of both planes, as in the shift registers.
#guard (List.range 256).all fun plane ↦ (List.range 8).all fun x ↦
  (spread plane >>> (8 * x)) &&& 0xff == if plane.testBit (7 - x) then 0xff else 0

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
