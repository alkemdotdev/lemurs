/-! Executable NES CPU address decoding, NROM PRG mapping and standard pad serial reads. -/
namespace NES

abbrev Address := Fin 65536

inductive Target where
  | ram (offset : Fin 2048)
  | ppu (register : Fin 8)
  | io (address : Address)
  | test (address : Address)
  | cartridge (address : Address)
  deriving DecidableEq, Repr

/-- Conventional CPU map; test mode and cartridge electrical overlap are not resolved here. -/
def decode (a : Address) : Target :=
  if a.val < 0x2000 then .ram ⟨a.val % 2048, Nat.mod_lt _ (by decide)⟩
  else if a.val < 0x4000 then .ppu ⟨a.val % 8, Nat.mod_lt _ (by decide)⟩
  else if a.val < 0x4018 then .io a
  else if a.val < 0x4020 then .test a
  else .cartridge a

inductive NROM where
  | nrom128 | nrom256
  deriving DecidableEq, Repr

/-- Return a PRG byte offset only for the CPU's $8000–$FFFF window. -/
def prgOffset (board : NROM) (a : Address) : Option Nat :=
  if a.val < 0x8000 then none
  else some ((a.val - 0x8000) % (match board with | .nrom128 => 0x4000 | .nrom256 => 0x8000))

/-- The input mask uses A, B, Select, Start, Up, Down, Left, Right in bits 0–7. -/
abbrev Buttons := Fin 256

inductive Button where
  | a | b | select | start | up | down | left | right
  deriving DecidableEq, Repr

/-- The bit number is also the zero-based serial read index. -/
def Button.bit : Button → Fin 8
  | .a => 0
  | .b => 1
  | .select => 2
  | .start => 3
  | .up => 4
  | .down => 5
  | .left => 6
  | .right => 7

def Button.mask (button : Button) : Buttons := Fin.ofNat 256 (2 ^ button.bit.val)

/-- Compose the raw input without applying a game's restrictions on simultaneous presses. -/
def Buttons.ofList (buttons : List Button) : Buttons :=
  buttons.foldl (fun mask button ↦ mask ||| button.mask) 0

def Buttons.pressed (buttons : Buttons) (button : Button) : Bool :=
  buttons.val.testBit button.bit.val

structure Pad where
  strobe : Bool
  latched : Buttons
  index : Nat
  deriving DecidableEq, Repr

/-- A high strobe continuously loads buttons; its falling edge freezes the sample. -/
def writeStrobe (p : Pad) (high : Bool) (buttons : Buttons) : Pad :=
  if high || p.strobe then ⟨high, buttons, 0⟩ else p

/-- Return D0 and the next pad state; high strobe observes live A without shifting. -/
def readPad (p : Pad) (buttons : Buttons) : Bool × Pad :=
  if p.strobe then (buttons.pressed .a, p)
  else if p.index < 8 then
    (p.latched.val.testBit p.index, { p with index := p.index + 1 })
  else (true, p)

/-- CPU writes to $4016 apply the same strobe level to both ports. -/
def writePorts (p₁ p₂ : Pad) (high : Bool) (b₁ b₂ : Buttons) : Pad × Pad :=
  (writeStrobe p₁ high b₁, writeStrobe p₂ high b₂)

theorem ram_mirror (a b : Address) (ha : a.val < 0x2000) (hb : b.val < 0x2000)
    (h : a.val % 2048 = b.val % 2048) : decode a = decode b := by
  simp [decode, ha, hb, h]

theorem ppu_mirror (a b : Address) (ha : 0x2000 ≤ a.val) (hb : 0x2000 ≤ b.val)
    (ha' : a.val < 0x4000) (hb' : b.val < 0x4000)
    (h : a.val % 8 = b.val % 8) : decode a = decode b := by
  simp [decode, Nat.not_lt.mpr ha, Nat.not_lt.mpr hb, ha', hb', h]

/-- NROM-128 maps addresses separated by 16 KiB to the same PRG byte. -/
theorem nrom128_alias (a b : Address) (ha : 0x8000 ≤ a.val) (hb : 0x8000 ≤ b.val)
    (h : (a.val - 0x8000) % 0x4000 = (b.val - 0x8000) % 0x4000) :
    prgOffset .nrom128 a = prgOffset .nrom128 b := by
  simp [prgOffset, Nat.not_lt.mpr ha, Nat.not_lt.mpr hb, h]

/-- Corresponding addresses in the two NROM-128 windows alias. -/
theorem nrom128_window_alias (a b : Address) (ha : 0x8000 ≤ a.val)
    (hb : b.val = a.val + 0x4000) : prgOffset .nrom128 a = prgOffset .nrom128 b := by
  have hb' : 0x8000 ≤ b.val := by omega
  apply nrom128_alias a b ha hb'
  omega

theorem high_reads_live (p : Pad) (b : Buttons) (h : p.strobe = true) :
    readPad p b = (b.val % 2 == 1, p) := by
  simp [readPad, h, Buttons.pressed, Button.bit, Nat.testBit_zero]
  exact Bool.eq_iff_iff.mpr (by simp)

/-- With strobe low, each button's read observes the frozen mask and advances one bit. -/
theorem read_latched_button (p : Pad) (live : Buttons) (button : Button)
    (h : p.strobe = false) (i : p.index = button.bit.val) :
    readPad p live = (p.latched.pressed button, { p with index := p.index + 1 }) := by
  simp [readPad, h, i, button.bit.isLt, Buttons.pressed]

theorem after_eight (p : Pad) (b : Buttons) (h : p.strobe = false) (n : 8 ≤ p.index) :
    readPad p b = (true, p) := by simp [readPad, h, Nat.not_lt.mpr n]

example : decode ⟨0x1fff, by decide⟩ = .ram ⟨0x7ff, by decide⟩ := by decide
example : decode ⟨0x3fff, by decide⟩ = .ppu ⟨7, by decide⟩ := by decide
example : decode ⟨0x4017, by decide⟩ = .io ⟨0x4017, by decide⟩ := by decide
example : decode ⟨0x4018, by decide⟩ = .test ⟨0x4018, by decide⟩ := by decide
example : decode ⟨0x4020, by decide⟩ = .cartridge ⟨0x4020, by decide⟩ := by decide
example : prgOffset .nrom128 ⟨0xc123, by decide⟩ = some 0x123 := by decide
example : prgOffset .nrom256 ⟨0xc123, by decide⟩ = some 0x4123 := by decide
example : prgOffset .nrom128 ⟨0x7fff, by decide⟩ = none := by decide
private def rightA := Buttons.ofList [.right, .a]

example : rightA = 0x81 := by decide
example : (readPad ⟨false, rightA, 7⟩ 0).1 = true := by decide
example : (readPad ⟨false, rightA, 8⟩ 0).1 = true := by decide
example : writeStrobe ⟨true, 0, 3⟩ false rightA = ⟨false, rightA, 0⟩ := by decide
example : (List.range 8).map (fun i ↦ (readPad ⟨false, rightA, i⟩ 0).1) =
    [true, false, false, false, false, false, false, true] := by decide
example : writeStrobe ⟨false, rightA, 4⟩ false 0 = ⟨false, rightA, 4⟩ := by decide

-- Independent expected bit order. Check every mask against the original serial calculation.
#guard
  let order : List Button := [.a, .b, .select, .start, .up, .down, .left, .right]
  order.map Button.bit == List.finRange 8 &&
    (List.finRange 256).all fun mask ↦
      Buttons.ofList (order.filter (Buttons.pressed mask)) == mask &&
      (List.range 8).all fun i ↦
        (readPad ⟨false, mask, i⟩ 0).1 == (mask.val / 2 ^ i % 2 == 1)

#guard Buttons.ofList [.right, .right] == Button.right.mask
#guard Buttons.ofList [.left, .right] == 0xc0

end NES
