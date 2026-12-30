import Lemurs.Hardware.MOS6502.Step

/-! Flat-memory compatibility view of the shared NES instruction executor. -/
namespace Lemurs.NES.CPU
open Lemurs.Hardware

abbrev Memory := Nat → Nat

structure State where
  pc : Nat
  a : Nat
  x : Nat
  y : Nat
  p : Nat
  sp : Nat
  mem : Memory

def byte (n : Nat) : Nat := n % 256
def word (n : Nat) : Nat := n % 65536
def read (s : State) (address : Nat) : Nat := byte (s.mem (word address))
def write (mem : Memory) (address value : Nat) : Memory :=
  fun a ↦ if a == word address then byte value else mem a

def withNZ (p value : Nat) : Nat :=
  (p &&& 125) ||| (if byte value == 0 then 2 else 0) |||
    (if byte value >= 128 then 128 else 0)

def operand (s : State) : Nat := read s (s.pc + 1)
def advance (s : State) (n : Nat) : State := { s with pc := word (s.pc + n) }

def loadA (s : State) (v length : Nat) : State :=
  { advance s length with a := byte v, p := withNZ s.p v }

def relativeTarget (s : State) : Nat :=
  let off := operand s
  word (s.pc + 2 + if off < 128 then off else 65536 - 256 + off)

def branch (s : State) (taken : Bool) : State :=
  { s with pc := if taken then relativeTarget s else word (s.pc + 2) }

/-- The old single-instruction API has no devices, side effects on reads, or halt state. -/
private def memoryBus : MOS6502.Bus Memory where
  read mem addr := ((mem addr.toNat).toUInt8, mem)
  write mem addr value := write mem addr.toNat value.toNat

/-- Preserve the documented-instruction subset of the original snapshot checker.
    Use NES.Bus.step for the whole decoder, device reads, interrupts and JAM. -/
def step (s : State) : Option State := do
  let regs : MOS6502.Registers :=
    ⟨s.pc.toUInt16, s.a.toUInt8, s.x.toUInt8, s.y.toUInt8, s.p.toUInt8, s.sp.toUInt8⟩
  let (opcode, fetched) := MOS6502.fetch memoryBus ⟨regs, s.mem, false⟩
  let (ok, next) := MOS6502.official .nes memoryBus opcode fetched
  guard ok
  let r := next.cpu
  -- The legacy TetaNES snapshot clears the two nonphysical bits on a pull.
  let p := if opcode == 0x28 || opcode == 0x40 then r.p &&& 0xcf else r.p
  return ⟨r.pc.toNat, r.a.toNat, r.x.toNat, r.y.toNat, p.toNat, r.sp.toNat, next.bus⟩

-- JSR pushes the return address before fetching the high byte of its target.
-- When code overlaps the stack, a prefetch of both operands would return $1234.
#guard
  let mem := fun a : Nat => if a == 0x01fd then 0x20 else if a == 0x01fe then 0x34 else 0x12
  (step ⟨0x01fd, 0, 0, 0, 0x20, 0xff, mem⟩).map State.pc == some 0x0134

theorem advance_pc_bound (s : State) (n : Nat) : (advance s n).pc < 65536 := by
  simp [advance, word, Nat.mod_lt]

theorem branch_pc_bound (s : State) (taken : Bool) : (branch s taken).pc < 65536 := by
  simp only [branch]
  split <;> simp [relativeTarget, word, Nat.mod_lt]

theorem write_same (mem : Memory) (address value : Nat) :
    write mem address value (word address) = byte value := by
  simp [write]

theorem write_other (mem : Memory) (address value other : Nat)
    (h : other ≠ word address) : write mem address value other = mem other := by
  simp [write, h]

theorem read_write_same (s : State) (address value : Nat) :
    read { s with mem := write s.mem address value } address = byte value := by
  simp [read, write, byte]

theorem branch_preserves_registers (s : State) (taken : Bool) :
    (branch s taken).a = s.a ∧ (branch s taken).x = s.x ∧
    (branch s taken).y = s.y ∧ (branch s taken).p = s.p ∧
    (branch s taken).sp = s.sp := by
  simp [branch]

theorem read_bound (s : State) (address : Nat) : read s address < 256 := by
  simp [read, byte, Nat.mod_lt]

theorem loadA_value_bound (s : State) (value length : Nat) :
    (loadA s value length).a < 256 := by
  simp [loadA, byte, Nat.mod_lt]

end Lemurs.NES.CPU
