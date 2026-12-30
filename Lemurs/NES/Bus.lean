import Lemurs.NES.CPU

/-! Ordered, effectful 2A03 bus accesses for a deliberately limited instruction subset. -/
namespace Lemurs.NES.Bus
open Lemurs.NES.CPU

/-- Signals are asserted when true. The bus owns all read and write side effects. -/
structure Interface (α : Type) where
  read : α → Nat → Nat × α
  write : α → Nat → Nat → α
  signals : α → Bool × Bool

/-- Flat memory is an adapter, not an NES bus: it has no device side effects or signals. -/
def flat : Interface Memory where
  read mem addr := (mem addr, mem)
  write mem addr value := Lemurs.NES.CPU.write mem addr value
  signals _ := (false, false)

structure Poll where
  previousLine : Bool := false
  pendingNmi : Bool := false
  previousNmi : Bool := false
  irqNow : Bool := false
  irqPrevious : Bool := false
  deriving Repr, BEq, DecidableEq

def sample (s : Poll) (nmi irq masked : Bool) : Poll :=
  ⟨nmi, s.pendingNmi || (!s.previousLine && nmi), s.pendingNmi,
    irq && !masked, s.irqNow⟩

inductive Cause where
  | irq | nmi | brk
  deriving Repr, BEq, DecidableEq

def selected (s : Poll) : Option Cause :=
  if s.previousNmi then some .nmi else if s.irqPrevious then some .irq else none

structure Machine (α : Type) where
  cpu : State
  bus : α
  poll : Poll := {}

abbrev Run (α : Type) := StateM (Machine α)

def tick (i : Interface α) : Run α Unit := do
  let m ← get
  let (nmi, irq) := i.signals m.bus
  modify fun s ↦ { s with poll := sample s.poll nmi irq (s.cpu.p &&& 4 != 0) }

def readCycle (i : Interface α) (addr : Nat) : Run α Nat := do
  let m ← get
  let (v, b) := i.read m.bus (word addr)
  modify fun s ↦ { s with bus := b }
  tick i
  return byte v

def writeCycle (i : Interface α) (addr value : Nat) : Run α Unit := do
  let m ← get
  modify fun s ↦ { s with bus := i.write m.bus (word addr) (byte value) }
  tick i

def stack (sp : Nat) : Nat := 256 + byte sp

def pushCycle (i : Interface α) (v : Nat) : Run α Unit := do
  let m ← get
  writeCycle i (stack m.cpu.sp) v
  modify fun s ↦ { s with cpu := { s.cpu with sp := byte (s.cpu.sp + 255) } }

def pullCycle (i : Interface α) : Run α Nat := do
  modify fun s ↦ { s with cpu := { s.cpu with sp := byte (s.cpu.sp + 1) } }
  let m ← get
  readCycle i (stack m.cpu.sp)

def vector (c : Cause) : Nat := if c == .nmi then 0xfffa else 0xfffe

def pushedStatus (c : Cause) (p : Nat) : Nat :=
  (byte p &&& 207) ||| 32 ||| (if c == .brk then 16 else 0)

/-- Entry after its first read. BRK has already fetched its opcode. -/
def entryRest (i : Interface α) (c : Cause) : Run α Unit := do
  let m ← get
  let pc := m.cpu.pc
  let ret := word (pc + if c == .brk then 2 else 0)
  let _ ← readCycle i (if c == .brk then pc + 1 else pc)
  pushCycle i (ret / 256)
  pushCycle i (byte ret)
  pushCycle i (pushedStatus c m.cpu.p)
  modify fun s ↦ { s with cpu := { s.cpu with p := s.cpu.p ||| 4 } }
  let lo ← readCycle i (vector c)
  let hi ← readCycle i (vector c + 1)
  -- Entry samples the lines but does not poll. Keep a late NMI for the handler's first poll.
  modify fun s ↦ { s with
    cpu := { s.cpu with pc := lo + 256 * hi }
    poll := { s.poll with previousNmi := false, irqPrevious := false } }

def enter (i : Interface α) (c : Cause) : Run α Unit := do
  if c == .nmi then
    modify fun s ↦ { s with poll := { s.poll with pendingNmi := false } }
  let m ← get
  let _ ← readCycle i m.cpu.pc
  entryRest i c

def rtiRest (i : Interface α) : Run α Unit := do
  let m ← get
  let _ ← readCycle i (m.cpu.pc + 1)
  let _ ← readCycle i (stack m.cpu.sp)
  let p ← pullCycle i
  modify fun s ↦ { s with cpu := { s.cpu with p := statusFromStack p } }
  let lo ← pullCycle i
  let hi ← pullCycle i
  modify fun s ↦ { s with cpu := { s.cpu with pc := lo + 256 * hi } }

/-- Execute IRQ/NMI, BRK, RTI, NOP, CLI, SEI, LDA immediate/absolute, STA absolute or INC zero page. Unsupported opcodes return false after
    their opcode read; the caller must not treat that result as a completed instruction. -/
def step (i : Interface α) : Run α Bool := do
  let m ← get
  match selected m.poll with
  | some c => enter i c; return true
  | none =>
    let op ← readCycle i m.cpu.pc
    match op with
    | 0x00 => entryRest i .brk; return true
    | 0x40 => rtiRest i; return true
    | 0xa9 =>
      let v ← readCycle i (m.cpu.pc + 1)
      modify fun s ↦ { s with cpu := loadA s.cpu v 2 }
      return true
    | 0xad | 0x8d =>
      let lo ← readCycle i (m.cpu.pc + 1)
      let hi ← readCycle i (m.cpu.pc + 2)
      let addr := lo + 256 * hi
      if op == 0xad then
        let v ← readCycle i addr
        modify fun s ↦ { s with cpu := loadA s.cpu v 3 }
      else
        writeCycle i addr m.cpu.a
        modify fun s ↦ { s with cpu := advance s.cpu 3 }
      return true
    | 0xe6 =>
      let addr ← readCycle i (m.cpu.pc + 1)
      let v ← readCycle i addr
      writeCycle i addr v
      let result := byte (v + 1)
      writeCycle i addr result
      modify fun s ↦ { s with cpu := { advance s.cpu 2 with p := withNZ s.cpu.p result } }
      return true
    | 0xea | 0x58 | 0x78 =>
      let _ ← readCycle i (m.cpu.pc + 1)
      modify fun s ↦
        let p := if op == 0x58 then s.cpu.p &&& 251 else if op == 0x78 then s.cpu.p ||| 4 else s.cpu.p
        { s with cpu := { s.cpu with pc := word (s.cpu.pc + 1), p := p } }
      return true
    | _ => return false

theorem nmi_priority (p : Poll) (h : p.previousNmi = true) : selected p = some .nmi := by
  simp [selected, h]
theorem irq_masked (p : Poll) (nmi irq : Bool) : (sample p nmi irq true).irqNow = false := by
  simp [sample]
theorem nmi_edge (p : Poll) (irq masked : Bool) (h : p.previousLine = false) :
    (sample p true irq masked).pendingNmi = true := by simp [sample, h]
theorem held_nmi (p : Poll) (irq masked : Bool) (h : p.previousLine = true) :
    (sample p true irq masked).pendingNmi = p.pendingNmi := by simp [sample, h]
end Lemurs.NES.Bus
