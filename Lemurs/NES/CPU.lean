import Std

/-! Architectural, instruction-boundary subset of the NES 2A03. Memory reads/writes here
are pure byte-array effects; bus cycles, MMIO side effects, interrupts and decimal arithmetic
are outside the model. -/
namespace Lemurs.NES.CPU

/-- Binary arithmetic; the decimal flag does not change arithmetic on the 2A03. -/
structure ADCResult where
  value : Nat
  carry : Bool
  zero : Bool
  negative : Bool
  overflow : Bool

def adc (a b : Nat) (carryIn : Bool) : ADCResult :=
  let x := a % 256
  let y := b % 256
  let sum := x + y + if carryIn then 1 else 0
  let value := sum % 256
  { value := value, carry := sum >= 256, zero := value == 0,
    negative := value >= 128,
    overflow := (x < 128 && y < 128 && value >= 128) ||
      (x >= 128 && y >= 128 && value < 128) }

def adcFlags (r : ADCResult) : Nat :=
  (if r.carry then 1 else 0) + (if r.zero then 2 else 0) +
    (if r.overflow then 64 else 0) + (if r.negative then 128 else 0)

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
def absolute (s : State) : Nat := operand s + 256 * read s (s.pc + 2)
def zeroPageWord (s : State) (address : Nat) : Nat :=
  read s (byte address) + 256 * read s (byte (address + 1))

def indexedIndirect (s : State) : Nat := zeroPageWord s (operand s + s.x)
def indirectIndexed (s : State) : Nat := word (zeroPageWord s (operand s) + s.y)

def advance (s : State) (n : Nat) : State := { s with pc := word (s.pc + n) }

def loadA (s : State) (v length : Nat) : State :=
  { advance s length with a := byte v, p := withNZ s.p v }

def relativeTarget (s : State) : Nat :=
  let off := operand s
  word (s.pc + 2 + if off < 128 then off else 65536 - 256 + off)

def branch (s : State) (taken : Bool) : State :=
  { s with pc := if taken then relativeTarget s else word (s.pc + 2) }

def compare (s : State) (lhs rhs length : Nat) : State :=
  let v := byte (lhs + 256 - rhs)
  { advance s length with p := withNZ ((s.p &&& 254) ||| (if lhs >= rhs then 1 else 0)) v }

def arithmetic (s : State) (rhs length : Nat) : State :=
  let r := adc s.a rhs (s.p &&& 1 != 0)
  { advance s length with a := r.value, p := (s.p &&& 60) ||| adcFlags r }

def shift (s : State) (v : Nat) (left rotate : Bool) : Nat × Nat :=
  let carryIn := if rotate && (s.p &&& 1 != 0) then 1 else 0
  let carryOut := if left then v >= 128 else v % 2 == 1
  let result := if left then byte (2 * v + carryIn) else v / 2 + 128 * carryIn
  (result, withNZ ((s.p &&& 254) ||| (if carryOut then 1 else 0)) result)

def shiftMemory (s : State) (address length : Nat) (left rotate : Bool) : State :=
  let (v, p) := shift s (read s address) left rotate
  { advance s length with mem := write s.mem address v, p := p }

def changeMemory (s : State) (address length amount : Nat) : State :=
  let v := byte (read s address + amount)
  { advance s length with mem := write s.mem address v, p := withNZ s.p v }

def bitTest (s : State) (v length : Nat) : State :=
  { advance s length with p := (s.p &&& 61) ||| (v &&& 192) |||
      (if s.a &&& v == 0 then 2 else 0) }

def jumpSubroutine (s : State) : State :=
  let ret := word (s.pc + 2)
  let high := ret / 256
  let low := byte ret
  let mem := write s.mem (256 + s.sp) high
  let mem := write mem (256 + byte (s.sp + 255)) low
  { s with pc := absolute s, sp := byte (s.sp + 254), mem := mem }

def returnSubroutine (s : State) : State :=
  let low := read s (256 + byte (s.sp + 1))
  let high := read s (256 + byte (s.sp + 2))
  { s with pc := word (low + 256 * high + 1), sp := byte (s.sp + 2) }

def push (s : State) (value : Nat) : State :=
  { s with sp := byte (s.sp + 255), mem := write s.mem (256 + s.sp) value }

def popValue (s : State) : Nat := read s (256 + byte (s.sp + 1))
/-- The six physical flags, with non-physical B and U bits cleared in the debug representation. -/
def statusFromStack (v : Nat) : Nat := v &&& 207

def jumpIndirect (s : State) : Nat :=
  let pointer := absolute s
  let highAddress := pointer / 256 * 256 + byte (pointer + 1)
  read s pointer + 256 * read s highAddress

def breakInstruction (s : State) : State :=
  let ret := word (s.pc + 2)
  let pushedHigh := push s (ret / 256)
  let pushedLow := push pushedHigh (byte ret)
  let pushedStatus := push pushedLow (s.p ||| 48)
  { pushedStatus with pc := read s 65534 + 256 * read s 65535, p := s.p ||| 4 }

def returnInterrupt (s : State) : State :=
  let p := statusFromStack (read s (256 + byte (s.sp + 1)))
  let low := read s (256 + byte (s.sp + 2))
  let high := read s (256 + byte (s.sp + 3))
  { s with p := p, sp := byte (s.sp + 3), pc := low + 256 * high }

/-- One supported instruction; unsupported opcodes return none. -/
def step (s : State) : Option State :=
  match read s s.pc with
  | 0x0A =>
      let (v, p) := shift s s.a true false
      some { advance s 1 with a := v, p := p }
  | 0x4A =>
      let (v, p) := shift s s.a false false
      some { advance s 1 with a := v, p := p }
  | 0x2A =>
      let (v, p) := shift s s.a true true
      some { advance s 1 with a := v, p := p }
  | 0x6A =>
      let (v, p) := shift s s.a false true
      some { advance s 1 with a := v, p := p }
  | 0x06 | 0x46 | 0x26 | 0x66 =>
      let opcode := read s s.pc
      let address := operand s
      let (v, p) := shift s (read s address) (opcode == 0x06 || opcode == 0x26)
        (opcode == 0x26 || opcode == 0x66)
      some { advance s 2 with mem := write s.mem address v, p := p }
  | 0x24 => some (bitTest s (read s (operand s)) 2)
  | 0x2C => some (bitTest s (read s (absolute s)) 3)
  | 0x4C => some { s with pc := absolute s }
  | 0x20 => some (jumpSubroutine s)
  | 0x60 => some (returnSubroutine s)
  | 0x01 => some (loadA s (s.a ||| read s (indexedIndirect s)) 2)
  | 0x11 => some (loadA s (s.a ||| read s (indirectIndexed s)) 2)
  | 0x15 => some (loadA s (s.a ||| read s (byte (operand s + s.x))) 2)
  | 0x19 => some (loadA s (s.a ||| read s (word (absolute s + s.y))) 3)
  | 0x1D => some (loadA s (s.a ||| read s (word (absolute s + s.x))) 3)
  | 0x21 => some (loadA s (s.a &&& read s (indexedIndirect s)) 2)
  | 0x31 => some (loadA s (s.a &&& read s (indirectIndexed s)) 2)
  | 0x35 => some (loadA s (s.a &&& read s (byte (operand s + s.x))) 2)
  | 0x39 => some (loadA s (s.a &&& read s (word (absolute s + s.y))) 3)
  | 0x3D => some (loadA s (s.a &&& read s (word (absolute s + s.x))) 3)
  | 0x41 => some (loadA s (s.a ^^^ read s (indexedIndirect s)) 2)
  | 0x51 => some (loadA s (s.a ^^^ read s (indirectIndexed s)) 2)
  | 0x55 => some (loadA s (s.a ^^^ read s (byte (operand s + s.x))) 2)
  | 0x59 => some (loadA s (s.a ^^^ read s (word (absolute s + s.y))) 3)
  | 0x5D => some (loadA s (s.a ^^^ read s (word (absolute s + s.x))) 3)
  | 0x61 => some (arithmetic s (read s (indexedIndirect s)) 2)
  | 0x71 => some (arithmetic s (read s (indirectIndexed s)) 2)
  | 0x75 => some (arithmetic s (read s (byte (operand s + s.x))) 2)
  | 0x79 => some (arithmetic s (read s (word (absolute s + s.y))) 3)
  | 0x7D => some (arithmetic s (read s (word (absolute s + s.x))) 3)
  | 0xC1 => some (compare s s.a (read s (indexedIndirect s)) 2)
  | 0xD1 => some (compare s s.a (read s (indirectIndexed s)) 2)
  | 0xD5 => some (compare s s.a (read s (byte (operand s + s.x))) 2)
  | 0xD9 => some (compare s s.a (read s (word (absolute s + s.y))) 3)
  | 0xDD => some (compare s s.a (read s (word (absolute s + s.x))) 3)
  | 0xE1 => some (arithmetic s (255 - read s (indexedIndirect s)) 2)
  | 0xF1 => some (arithmetic s (255 - read s (indirectIndexed s)) 2)
  | 0xF5 => some (arithmetic s (255 - read s (byte (operand s + s.x))) 2)
  | 0xF9 => some (arithmetic s (255 - read s (word (absolute s + s.y))) 3)
  | 0xFD => some (arithmetic s (255 - read s (word (absolute s + s.x))) 3)
  | 0xA1 => some (loadA s (read s (indexedIndirect s)) 2)
  | 0xB1 => some (loadA s (read s (indirectIndexed s)) 2)
  | 0x81 => some { advance s 2 with mem := write s.mem (indexedIndirect s) s.a }
  | 0x91 => some { advance s 2 with mem := write s.mem (indirectIndexed s) s.a }
  | 0x16 => some (shiftMemory s (byte (operand s + s.x)) 2 true false)
  | 0x0E => some (shiftMemory s (absolute s) 3 true false)
  | 0x1E => some (shiftMemory s (word (absolute s + s.x)) 3 true false)
  | 0x36 => some (shiftMemory s (byte (operand s + s.x)) 2 true true)
  | 0x2E => some (shiftMemory s (absolute s) 3 true true)
  | 0x3E => some (shiftMemory s (word (absolute s + s.x)) 3 true true)
  | 0x56 => some (shiftMemory s (byte (operand s + s.x)) 2 false false)
  | 0x4E => some (shiftMemory s (absolute s) 3 false false)
  | 0x5E => some (shiftMemory s (word (absolute s + s.x)) 3 false false)
  | 0x76 => some (shiftMemory s (byte (operand s + s.x)) 2 false true)
  | 0x6E => some (shiftMemory s (absolute s) 3 false true)
  | 0x7E => some (shiftMemory s (word (absolute s + s.x)) 3 false true)
  | 0xD6 => some (changeMemory s (byte (operand s + s.x)) 2 255)
  | 0xCE => some (changeMemory s (absolute s) 3 255)
  | 0xDE => some (changeMemory s (word (absolute s + s.x)) 3 255)
  | 0xF6 => some (changeMemory s (byte (operand s + s.x)) 2 1)
  | 0xEE => some (changeMemory s (absolute s) 3 1)
  | 0xFE => some (changeMemory s (word (absolute s + s.x)) 3 1)
  | 0xB6 => let v := read s (byte (operand s + s.y)); some { advance s 2 with x := v, p := withNZ s.p v }
  | 0xBE => let v := read s (absolute s + s.y); some { advance s 3 with x := v, p := withNZ s.p v }
  | 0xB4 => let v := read s (byte (operand s + s.x)); some { advance s 2 with y := v, p := withNZ s.p v }
  | 0xBC => let v := read s (absolute s + s.x); some { advance s 3 with y := v, p := withNZ s.p v }
  | 0x96 => some { advance s 2 with mem := write s.mem (byte (operand s + s.y)) s.x }
  | 0x94 => some { advance s 2 with mem := write s.mem (byte (operand s + s.x)) s.y }
  | 0xE4 => some (compare s s.x (read s (operand s)) 2)
  | 0xEC => some (compare s s.x (read s (absolute s)) 3)
  | 0xC4 => some (compare s s.y (read s (operand s)) 2)
  | 0xCC => some (compare s s.y (read s (absolute s)) 3)
  | 0x48 => some (advance (push s s.a) 1)
  | 0x08 => some (advance (push s (s.p ||| 48)) 1)
  | 0x68 =>
      let v := popValue s
      some { advance s 1 with sp := byte (s.sp + 1), a := v, p := withNZ s.p v }
  | 0x28 =>
      some { advance s 1 with sp := byte (s.sp + 1), p := statusFromStack (popValue s) }
  | 0x6C => some { s with pc := jumpIndirect s }
  | 0x00 => some (breakInstruction s)
  | 0x40 => some (returnInterrupt s)
  | 0xA9 => some (loadA s (operand s) 2)             -- LDA immediate
  | 0xA5 => some (loadA s (read s (operand s)) 2)    -- LDA zero page
  | 0xAD => some (loadA s (read s (absolute s)) 3)   -- LDA absolute
  | 0xB5 => some (loadA s (read s (byte (operand s + s.x))) 2)
  | 0xBD => some (loadA s (read s (absolute s + s.x)) 3)
  | 0xB9 => some (loadA s (read s (absolute s + s.y)) 3)
  | 0xA6 =>
      let v := read s (operand s)
      some { advance s 2 with x := v, p := withNZ s.p v }
  | 0xAE =>
      let v := read s (absolute s)
      some { advance s 3 with x := v, p := withNZ s.p v }
  | 0xA4 =>
      let v := read s (operand s)
      some { advance s 2 with y := v, p := withNZ s.p v }
  | 0xAC =>
      let v := read s (absolute s)
      some { advance s 3 with y := v, p := withNZ s.p v }
  | 0xA2 =>
      let v := operand s
      some { advance s 2 with x := v, p := withNZ s.p v }
  | 0xA0 =>
      let v := operand s
      some { advance s 2 with y := v, p := withNZ s.p v }
  | 0x86 => some { advance s 2 with mem := write s.mem (operand s) s.x }
  | 0x8E => some { advance s 3 with mem := write s.mem (absolute s) s.x }
  | 0x84 => some { advance s 2 with mem := write s.mem (operand s) s.y }
  | 0x8C => some { advance s 3 with mem := write s.mem (absolute s) s.y }
  | 0x85 => some { advance s 2 with mem := write s.mem (operand s) s.a }
  | 0x8D => some { advance s 3 with mem := write s.mem (absolute s) s.a }
  | 0x95 => some { advance s 2 with mem := write s.mem (byte (operand s + s.x)) s.a }
  | 0x9D => some { advance s 3 with mem := write s.mem (absolute s + s.x) s.a }
  | 0x99 => some { advance s 3 with mem := write s.mem (absolute s + s.y) s.a }
  | 0xAA => some { advance s 1 with x := byte s.a, p := withNZ s.p s.a }
  | 0xA8 => some { advance s 1 with y := byte s.a, p := withNZ s.p s.a }
  | 0x8A => some (loadA s s.x 1)
  | 0x98 => some (loadA s s.y 1)
  | 0xBA => some { advance s 1 with x := byte s.sp, p := withNZ s.p s.sp }
  | 0x9A => some { advance s 1 with sp := byte s.x }
  | 0xC8 =>
      let v := byte (s.y + 1)
      some { advance s 1 with y := v, p := withNZ s.p v }
  | 0xCA =>
      let v := byte (s.x + 255)
      some { advance s 1 with x := v, p := withNZ s.p v }
  | 0x88 =>
      let v := byte (s.y + 255)
      some { advance s 1 with y := v, p := withNZ s.p v }
  | 0xE8 =>
      let v := byte (s.x + 1)
      some { advance s 1 with x := v, p := withNZ s.p v }
  | 0xE6 =>
      let address := operand s
      let v := byte (read s address + 1)
      some { advance s 2 with mem := write s.mem address v, p := withNZ s.p v }
  | 0xC6 =>
      let address := operand s
      let v := byte (read s address + 255)
      some { advance s 2 with mem := write s.mem address v, p := withNZ s.p v }
  | 0x69 => some (arithmetic s (operand s) 2)
  | 0x65 => some (arithmetic s (read s (operand s)) 2)
  | 0x6D => some (arithmetic s (read s (absolute s)) 3)
  | 0xE9 => some (arithmetic s (255 - operand s) 2)
  | 0xE5 => some (arithmetic s (255 - read s (operand s)) 2)
  | 0xED => some (arithmetic s (255 - read s (absolute s)) 3)
  | 0xC9 => some (compare s s.a (operand s) 2)
  | 0xC5 => some (compare s s.a (read s (operand s)) 2)
  | 0xCD => some (compare s s.a (read s (absolute s)) 3)
  | 0xE0 => some (compare s s.x (operand s) 2)
  | 0xC0 => some (compare s s.y (operand s) 2)
  | 0x29 => some (loadA s (s.a &&& operand s) 2)
  | 0x25 => some (loadA s (s.a &&& read s (operand s)) 2)
  | 0x2D => some (loadA s (s.a &&& read s (absolute s)) 3)
  | 0x09 => some (loadA s (s.a ||| operand s) 2)
  | 0x05 => some (loadA s (s.a ||| read s (operand s)) 2)
  | 0x0D => some (loadA s (s.a ||| read s (absolute s)) 3)
  | 0x49 => some (loadA s (s.a ^^^ operand s) 2)
  | 0x45 => some (loadA s (s.a ^^^ read s (operand s)) 2)
  | 0x4D => some (loadA s (s.a ^^^ read s (absolute s)) 3)
  | 0x18 => some { advance s 1 with p := s.p &&& 254 }
  | 0x38 => some { advance s 1 with p := s.p ||| 1 }
  | 0x58 => some { advance s 1 with p := s.p &&& 251 }
  | 0x78 => some { advance s 1 with p := s.p ||| 4 }
  | 0xB8 => some { advance s 1 with p := s.p &&& 191 }
  | 0xD8 => some { advance s 1 with p := s.p &&& 247 }
  | 0xF8 => some { advance s 1 with p := s.p ||| 8 }
  | 0x10 => some (branch s (s.p &&& 128 == 0))
  | 0x30 => some (branch s (s.p &&& 128 != 0))
  | 0x50 => some (branch s (s.p &&& 64 == 0))
  | 0x70 => some (branch s (s.p &&& 64 != 0))
  | 0x90 => some (branch s (s.p &&& 1 == 0))
  | 0xB0 => some (branch s (s.p &&& 1 != 0))
  | 0xD0 => some (branch s (s.p &&& 2 == 0))
  | 0xF0 => some (branch s (s.p &&& 2 != 0))
  | 0xEA => some (advance s 1)
  | _ => none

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
