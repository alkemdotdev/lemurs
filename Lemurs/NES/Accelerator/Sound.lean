import Lemurs.NES.Boards.Parts
import Lemurs.NES.APU

/-!
# Tables and random programs for the sound chips on cartridges

Print the tables of the Lean models as Rust. `vectors` plays random registers on
every chip and records each level at 48 kHz, and a Rust test repeats them.
-/
namespace Lemurs.NES.Accelerator.Sound
open Lemurs.NES.Boards

private def table (name ty : String) (values : Array Nat) : String :=
  s!"pub(super) static {name}: [{ty}; {values.size}] = {values.toList};\n"

private def constant (name : String) (value : Int) : String :=
  s!"pub(super) const {name}: i32 = {value};\n"

def soundRust : String :=
  table "VRC7_LOG_SINE" "u16" (VRC7Sound.logSine.map (·.toNat)) ++
  table "VRC7_POWER" "u16" (VRC7Sound.power.map (·.toNat)) ++
  table "VRC7_INSTRUMENTS" "u8" (VRC7Sound.instruments.map (·.toNat)) ++
  table "VRC7_MULTIPLES" "u32" (VRC7Sound.multiples.map (·.toNat)) ++
  table "VRC7_KEY_LEVELS" "u32" (VRC7Sound.keyLevels.map (·.toNat)) ++
  constant "VRC7_GAIN" VRC7Sound.gain ++
  table "SUNSOFT5B_DAC" "u16" (Sunsoft5BSound.dac.map (·.toNat)) ++
  table "NAMCO163_GAINS" "i32"
    ((Array.range 6).map fun i ↦ (Namco163Sound.gainOf i.toUInt32).toNat) ++
  table "FDS_WEIGHTS" "i32" ((Array.range 4).map fun i ↦ (FDSSound.weight i.toUInt8).toNat) ++
  constant "VRC6_STEP" VRC6Sound.unit ++
  constant "MMC5_SAMPLE_STEP" MMC5Sound.unit ++
  s!"pub(super) const MMC5_FRAME: u32 = {MMC5Sound.frameCycles};\n"

/-! ## Random programs -/

private structure Dice where
  seed : UInt64

private def Dice.roll (d : Dice) : UInt32 × Dice :=
  let seed := d.seed * 6364136223846793005 + 1442695040888963407
  ((seed >>> 33).toUInt32, ⟨seed⟩)

/-- How to play random music on one chip. -/
private structure Chip where
  part : Part
  /-- Waveforms and levels to begin with, so that the first notes sound. -/
  setup : List (UInt32 × UInt32) := []
  /-- The registers that the program writes, and the port behind a select register. -/
  registers : Array UInt32
  selected : Bool := false
  /-- A value that lets this register sound. One in four values stays fully random. -/
  tame : UInt32 → UInt32 → UInt32 := fun _ v ↦ v
  asks : Array UInt32 := #[]

private def range (first last : Nat) : Array UInt32 :=
  (Array.range (last + 1 - first)).map fun i ↦ (first + i).toUInt32

/-- Uneven bytes for a waveform. -/
private def noise (count : Nat) : List UInt32 :=
  (List.range count).map fun i ↦ ((i * i * 37 + i * 11) >>> 3).toUInt32 &&& 0xff

/-- The order is the same as in the Rust test. -/
private def chips : Array Chip := #[
  { part := .vrc6Sound
    registers := range 0x9000 0x9003 ++ range 0xa000 0xa002 ++ range 0xb000 0xb002
    tame := fun reg v ↦
      if reg == 0x9003 then 0 else if reg &&& 3 == 2 then v &&& 1 ||| 0x80 else v },
  { part := .mmc5Sound, setup := [(0x5015, 3)]
    registers := range 0x5000 0x5007 ++ #[0x5011, 0x5015], asks := #[0x5015]
    tame := fun reg v ↦ if reg == 0x5015 then 3 else if reg &&& 3 == 3 then v &&& 0xf9 else v },
  { part := .namco163Sound
    setup := (0, 0x80) :: (noise 128).map ((1, ·))
    -- Ports 2, 3 and 4 appear as registers above $7F.
    registers := range 0x40 0x7f ++ range 0x70 0x7f ++ #[0x10, 0x82, 0x83, 0x84], selected := true
    tame := fun reg v ↦
      if reg == 0x83 then 0 else if reg == 0x84 then v % 6 else if reg == 0x7f then v &&& 0x3f ||| 8
      else if reg &&& 7 == 4 then v ||| 0xc0 else v
    asks := #[1] },
  { part := .sunsoft5BSound
    setup := [(0, 7), (1, 0x30), (0, 8), (1, 15), (0, 9), (1, 12), (0, 10), (1, 16), (0, 0), (1, 90),
      (0, 2), (1, 7), (0, 11), (1, 40), (0, 13), (1, 14)]
    registers := range 0 13 ++ range 6 10, selected := true
    tame := fun reg v ↦ match reg with
      | 1 | 3 | 5 | 12 => v &&& 1 | 8 | 9 | 10 => v ||| 8 | 13 => v ||| 8 | _ => v },
  { part := .fdsSound
    setup := (0x4089, 0x80) :: (noise 64).mapIdx (fun i v ↦ (0x4040 + i.toUInt32, v)) ++
      [(0x4087, 0x80)] ++ (noise 32).map ((0x4088, ·)) ++ [(0x4089, 0), (0x408a, 1), (0x4080, 0xa0),
        (0x4084, 0x90), (0x4082, 0x40), (0x4083, 4), (0x4086, 0x90), (0x4087, 1)]
    registers := #[0x4023, 0x4041, 0x4060] ++ range 0x4080 0x408a ++ range 0x4082 0x4087
    tame := fun reg v ↦ match reg with
      | 0x4023 => 2 | 0x4083 => v &&& 15 | 0x4087 => v &&& 0x4f | 0x4089 => v &&& 3
      | 0x408a => v &&& 7 | 0x4080 | 0x4084 => v &&& 0xc7 ||| 0x10 | _ => v
    asks := range 0x4040 0x4043 ++ range 0x4090 0x4097 },
  { part := .vrc7Sound
    setup := [(0, 0), (1, 0x62), (0, 1), (1, 0xe1), (0, 2), (1, 8), (0, 3), (1, 0x0d), (0, 4), (1, 0xa4),
      (0, 5), (1, 0xc3), (0, 6), (1, 0x25), (0, 7), (1, 0x14), (0, 0x10), (1, 0x90), (0, 0x20), (1, 0x18)]
    registers := range 0 7 ++ range 0x10 0x15 ++ range 0x20 0x25 ++ range 0x20 0x25 ++
      range 0x30 0x35 ++ #[0x0f, 0x82], selected := true
    tame := fun reg v ↦ match reg >>> 4 with
      | 2 => if v &&& 0xc0 == 0 then v &&& 0xf else v ||| 0x10
      | 3 => v &&& 0xf3 | 8 => 0 | _ => if reg == 15 then 0 else v }]

/-- The writes that set one register. -/
private def Chip.write (c : Chip) (reg v : UInt32) : List (UInt32 × UInt32) :=
  if !c.selected then [(reg, v)]
  else if reg &&& 0x80 != 0 then [(reg &&& 15, v)]
  else [(0, reg), (1, v)]

private def word (out : ByteArray) (n : UInt32) : ByteArray :=
  (((out.push n.toUInt8).push (n >>> 8).toUInt8).push (n >>> 16).toUInt8).push (n >>> 24).toUInt8

/-- Play one program. Record each access as its cycle, port, value and answer. Bit 31
of the port marks a read. Then record the level at each 48 kHz sample. -/
private def play (chip : Chip) (seed : Nat) (spread : UInt32) (cycles : Nat) :
    ByteArray × ByteArray := Id.run do
  let mut dice : Dice := ⟨seed.toUInt64⟩
  let mut parts : Parts := {}
  let mut accesses := ByteArray.empty
  let mut levels := ByteArray.empty
  let named := [chip.part]
  for cycle in [:cycles] do
    let (chance, d) := dice.roll
    dice := d
    let mut writes := if cycle == 0 then chip.setup else []
    if chance % spread == 0 then
      let (place, d) := dice.roll
      let (v, d) := d.roll
      dice := d
      if chip.asks.size != 0 && place % 4 == 0 then
        let port := chip.asks[(place >>> 8).toNat % chip.asks.size]!
        let answer := parts.ask chip.part port
        accesses := word (word (word (word accesses cycle.toUInt32) (port ||| 0x80000000)) 0) answer
      else
        let reg := chip.registers[(place >>> 8).toNat % chip.registers.size]!
        let v := (v >>> 5) &&& 0xff
        writes := writes ++ chip.write reg (if (place >>> 2) % 4 == 0 then v else chip.tame reg v)
    for (port, v) in writes do
      parts := parts.send chip.part port v
      accesses := word (word (word (word accesses cycle.toUInt32) port) v) 0
    parts := parts.tick named
    if (cycle + 1) * 352 / 13125 > cycle * 352 / 13125 then
      levels := word levels (Int32.ofInt (parts.level named)).toUInt32
  return (accesses, levels)

/-- Dense and sparse programs for every chip, each after its chip, its length in
cycles, its number of accesses and its number of samples. -/
def vectors : ByteArray := Id.run do
  let mut out := ByteArray.empty
  for h : i in [:chips.size] do
    for (seed, spread, intervals) in [(1, 40, 3), (2, 400, 12), (3, 4000, 40)] do
      let cycles := intervals * 13125
      let (accesses, levels) := play chips[i] (100 * i + seed) spread cycles
      out := [i, cycles, accesses.size / 16, levels.size / 4].foldl (word · ·.toUInt32) out
        ++ accesses ++ levels
  return out

end Lemurs.NES.Accelerator.Sound
