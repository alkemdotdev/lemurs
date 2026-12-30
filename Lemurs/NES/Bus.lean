import Lemurs.NES.CPU
import Lemurs.Hardware.MOS6502.Step

/-! NES devices and interrupt polling around the shared 2A03 instruction executor. -/
namespace Lemurs.NES.Bus
open Lemurs.NES.CPU Lemurs.Hardware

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
  jammed : Bool := false

abbrev Run (α : Type) := StateM (Machine α)

/-- Record the first byte without peeking at the device or repeating the fetch.
The cycle count distinguishes the two polls possible during a branch. -/
private structure Transfer (α : Type) where
  device : α
  poll : Poll
  cycles : Nat := 0
  first : UInt8 := 0

private def tick (i : Interface α) (s : Transfer α) (device : α) (data : UInt8) :
    Transfer α :=
  let (nmi, irq) := i.signals device
  let first := if s.cycles == 0 then data else s.first
  -- Collect raw IRQ levels. Only the mask in force at the poll matters (see finish).
  let p := sample s.poll nmi irq false
  let poll :=
    if first &&& 0x1f != 0x10 then p
    else match s.cycles + 1 with
      -- A taken branch keeps the poll before the operand read through cycle 3.
      | 3 => { p with previousNmi := s.poll.previousNmi, irqPrevious := s.poll.irqPrevious }
      -- A page crossing adds a poll before cycle 4. Keep an IRQ already accepted.
      | 4 => { p with irqPrevious := s.poll.irqPrevious || p.irqPrevious }
      | _ => p
  { device, poll, first, cycles := s.cycles + 1 }

private def adapter (i : Interface α) : MOS6502.Bus (Transfer α) where
  read s addr :=
    let (v, device) := i.read s.device addr.toNat
    (v.toUInt8, tick i s device v.toUInt8)
  write s addr data := tick i s (i.write s.device addr.toNat data.toNat) data

private def start (m : Machine α) (poll : Poll) : MOS6502.Machine (Transfer α) :=
  let r := m.cpu
  { cpu := ⟨r.pc.toUInt16, r.a.toUInt8, r.x.toUInt8, r.y.toUInt8, r.p.toUInt8, r.sp.toUInt8⟩
    bus := { device := m.bus, poll }
    jammed := m.jammed }

private def finish (old : State) (m : MOS6502.Machine (Transfer α)) (entry : Bool) :
    Machine α :=
  let r := m.cpu
  let s := m.bus
  let p := s.poll
  let poll :=
    if entry || s.first == 0 || m.jammed then
      -- BRK and hardware entry sample edges but never poll for a new interrupt.
      { p with previousNmi := false, irqPrevious := false, irqNow := false }
    else
      -- RTI restores I before the final two reads. CLI, SEI and PLP change it too late.
      let status := if s.first == 0x40 then r.p else old.p.toUInt8
      let enabled := status &&& 4 == 0
      { p with irqPrevious := p.irqPrevious && enabled, irqNow := p.irqNow && enabled }
  { cpu := ⟨r.pc.toNat, r.a.toNat, r.x.toNat, r.y.toNat, r.p.toNat, r.sp.toNat, old.mem⟩
    bus := s.device
    poll
    jammed := m.jammed }

/-- Service an accepted interrupt or execute one opcode. JAM returns false and blocks
further accesses, including interrupt entry, until reset. -/
def step (i : Interface α) : Run α Bool := do
  let m ← get
  if m.jammed then return false
  let cause := selected m.poll
  let b := adapter i
  let next := match cause with
    | some .nmi =>
      let poll := { m.poll with pendingNmi := false }
      (MOS6502.serviceInterrupt b .nmi (start m poll)).2
    | some .irq => (MOS6502.serviceInterrupt b .irq (start m m.poll)).2
    | _ => MOS6502.step .nes b (start m m.poll)
  set (finish m.cpu next cause.isSome)
  return !next.jammed

/-- Seven reset reads discard pending requests and release JAM. Retain the line level
so an NMI already held across reset does not create a second edge. -/
def reset (i : Interface α) : Run α Unit := do
  let m ← get
  let current := start m { previousLine := m.poll.previousLine }
  set (finish m.cpu (MOS6502.reset (adapter i) current).2 true)

theorem nmi_priority (p : Poll) (h : p.previousNmi = true) : selected p = some .nmi := by
  simp [selected, h]
theorem irq_masked (p : Poll) (nmi irq : Bool) : (sample p nmi irq true).irqNow = false := by
  simp [sample]
theorem nmi_edge (p : Poll) (irq masked : Bool) (h : p.previousLine = false) :
    (sample p true irq masked).pendingNmi = true := by simp [sample, h]
theorem held_nmi (p : Poll) (irq masked : Bool) (h : p.previousLine = true) :
    (sample p true irq masked).pendingNmi = p.pendingNmi := by simp [sample, h]
end Lemurs.NES.Bus
