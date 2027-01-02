/-!
# Picture processors with RGB outputs

Consoles for the home carry a 2C02. The Vs. System and the PlayChoice-10 carry
chips with three color outputs and a palette of their own. They run the same
program with these differences.

| | 2C03 | 2C04 | 2C05 |
| --- | --- | --- | --- |
| Palette | close to the 2C02 | four scrambled ones | as 2C03 |
| $2000 and $2001 | as 2C02 | as 2C02 | swapped |
| Low bits of $2002 | open bus | open bus | a signature |

None of them skips a dot in odd pictures. A picture stores the 6-bit code from
palette memory for every chip. `rgb` tells which color the chip makes of it.

* https://www.nesdev.org/wiki/PPU_palettes
* https://www.nesdev.org/wiki/Vs._System
* https://www.nesdev.org/wiki/NES_2.0#Vs._System_Type
-/
namespace Lemurs.NES

/-- `type2C04` and `type2C05` count their versions from 1. -/
inductive VideoChip where
  | composite
  | type2C03
  | type2C04 (version : Nat)
  | type2C05 (version : Nat)
  deriving Inhabited, BEq, DecidableEq, Repr

namespace VideoChip

/-- The chip behind the low half of byte 13 in the header of a Vs. System image. -/
def ofVs : Nat → Option VideoChip
  | 0 => some .type2C03
  | 2 => some (.type2C04 1) | 3 => some (.type2C04 2)
  | 4 => some (.type2C04 3) | 5 => some (.type2C04 4)
  | 8 => some (.type2C05 1) | 9 => some (.type2C05 2)
  | 10 => some (.type2C05 3) | 11 => some (.type2C05 4)
  | _ => none

/-- The number that the Rust engines use. Zero is the 2C02. -/
def code : VideoChip → Nat
  | .composite => 0 | .type2C03 => 1 | .type2C04 n => 1 + n | .type2C05 n => 5 + n

def all : List VideoChip :=
  [.composite, .type2C03, .type2C04 1, .type2C04 2, .type2C04 3, .type2C04 4,
   .type2C05 1, .type2C05 2, .type2C05 3, .type2C05 4]

/-- An odd rendered picture is one dot shorter. -/
@[inline] def skipsDot : VideoChip → Bool
  | .composite => true
  | _ => false

@[inline] def swapsControl : VideoChip → Bool
  | .type2C05 _ => true
  | _ => false

/-- Bits that always read as one in $2002, which drives D0 to D4 with them. Zero
stands for none. Nobody has read the signature of the first version. -/
@[inline] def signature : VideoChip → UInt8
  | .type2C05 2 => 0x3d
  | .type2C05 3 => 0x1c
  | .type2C05 4 => 0x1b
  | _ => 0

/-- The register that a write reaches. -/
@[inline] def register (c : VideoChip) (addr : Nat) : Nat :=
  if c.swapsControl && addr &&& 6 == 0 then addr ^^^ 1 else addr

/-! ## Colors

One octal digit for the level of red, green and blue each, from 0 to 7. -/

private def digits (rows : List String) : Array UInt16 :=
  (rows.flatMap (·.splitOn ",")).toArray.map fun color ↦
    color.foldl (fun n c ↦ n * 8 + (c.toNat - 48).toUInt16) 0

private def palette2C03 : Array UInt16 := digits [
  "333,014,006,326,403,503,510,420,320,120,031,040,022,000,000,000",
  "555,036,027,407,507,704,700,630,430,140,040,053,044,000,000,000",
  "777,357,447,637,707,737,740,750,660,360,070,276,077,000,000,000",
  "777,567,657,757,747,755,764,772,773,572,473,276,467,000,000,000"]

private def palettes2C04 : Array (Array UInt16) := #[
  digits [
    "755,637,700,447,044,120,222,704,777,333,750,503,403,660,320,777",
    "357,653,310,360,467,657,764,027,760,276,000,200,666,444,707,014",
    "003,567,757,070,077,022,053,507,000,420,747,510,407,006,740,000",
    "000,140,555,031,572,326,770,630,020,036,040,111,773,737,430,473"],
  digits [
    "000,750,430,572,473,737,044,567,700,407,773,747,777,637,467,040",
    "020,357,510,666,053,360,200,447,222,707,003,276,657,320,000,326",
    "403,764,740,757,036,310,555,006,507,760,333,120,027,000,660,777",
    "653,111,070,630,022,014,704,140,000,077,420,770,755,503,031,444"],
  digits [
    "507,737,473,555,040,777,567,120,014,000,764,320,704,666,653,467",
    "447,044,503,027,140,430,630,053,333,326,000,006,700,510,747,755",
    "637,020,003,770,111,750,740,777,360,403,357,707,036,444,000,310",
    "077,200,572,757,420,070,660,222,031,000,657,773,407,276,760,022"],
  digits [
    "430,326,044,660,000,755,014,630,555,310,070,003,764,770,040,572",
    "737,200,027,747,000,222,510,740,653,053,447,140,403,000,473,357",
    "503,031,420,006,407,507,333,704,022,666,036,020,111,773,444,707",
    "757,777,320,700,760,276,777,467,000,750,637,567,360,657,077,120"]]

/-- The 64 colors of an RGB chip. A 2C02 makes a television signal instead, and
the television decides on its colors. -/
def colors : VideoChip → Option (Array UInt16)
  | .composite => none
  | .type2C04 n => palettes2C04[n - 1]?
  | _ => some palette2C03

/-- Red, green and blue from 0 to 255 for a color code and the emphasis bits of a
picture. On these chips emphasis turns its own output fully on. -/
def rgb (chip : VideoChip) (code emphasis : UInt8) : Option (UInt8 × UInt8 × UInt8) := do
  let color := (← chip.colors)[(code &&& 63).toNat]!
  let level := fun (shift : UInt16) (bit : UInt8) ↦
    if emphasis &&& bit != 0 then 255 else (255 * ((color >>> shift) &&& 7).toNat / 7).toUInt8
  return (level 6 1, level 3 2, level 0 4)

-- The documented tables have 64 entries, and the 2C04 versions share one set of colors.
#guard all.all fun c ↦ (c.colors.map (·.size)).getD 64 == 64
#guard all.zipIdx.all fun (c, i) ↦ c.code == i
#guard (palettes2C04.map fun p ↦ p.toList.mergeSort.eraseDups).toList.eraseDups.length == 1
-- Code $16 is red on a 2C03 and $27 in the lookup table of the 2C04-0001 page.
#guard rgb .type2C03 0x16 0 == some (255, 0, 0)
#guard rgb (.type2C04 1) 0x02 0 == rgb .type2C03 0x16 0
#guard rgb (.type2C04 4) 0x04 0 == some (0, 0, 0)
#guard rgb .type2C03 0x0f 2 == some (0, 255, 0)
#guard rgb .composite 0x16 0 == none
#guard register (.type2C05 2) 0x3ff8 == 0x3ff9 && register (.type2C05 2) 0x2002 == 0x2002
#guard register (.type2C04 1) 0x2000 == 0x2000

end VideoChip
end Lemurs.NES
