import Lemurs.NES.CPU
import Lemurs.Hardware.MOS6502.Step

/-! NES devices and interrupt polling around the shared 2A03 instruction executor. -/
namespace Lemurs.NES.Bus
open Lemurs.NES.CPU Lemurs.Hardware

/-- A stalled access can see a new NMI edge or an IRQ on any stall cycle. The last
stall's NMI level allows edge detection to resume on the completing CPU access.
`Interface.signals` supplies that access's own sample. -/
structure DmaSample where
  nmiEdge : Bool
  nmi : Bool
  irq : Bool
  firstNmi : Bool := false
  deriving Repr, BEq, DecidableEq

/-- Signals are asserted when true. The bus owns all read and write side effects. -/
structure Interface (α : Type) where
  read : α → Nat → Nat × α
  write : α → Nat → Nat → α
  signals : α → Bool × Bool
  dma : α → Option DmaSample := fun _ ↦ none
  /-- Silicon-dependent OR mask for the unstable immediate LXA opcode ($AB). -/
  lxaMask : UInt8 := 0xee
  /-- Page correction. Use the first address on the halt or unstalled read,
  then the second on every repeat of a stalled access, including completion. -/
  readHeld : Option (α → Nat → Nat → Nat × α) := none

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

private def tick (i : Interface α) (s : Transfer α) (data : UInt8) : Transfer α :=
  let (nmi, irq) := i.signals s.device
  let first := if s.cycles == 0 then data else s.first
  -- Collect raw IRQ levels. Only the mask in force at the poll matters (see finish).
  let before := match i.dma s.device with
    | none => s.poll
    | some d =>
      -- RDY extends a poll in progress. Keep requests seen before or during the stall.
      -- A line high at the first stall can count even without a physical edge
      -- if the NMI detector just rearmed on the low vector read.
      let asserted := d.nmiEdge || (d.firstNmi && !s.poll.previousLine)
      { s.poll with previousLine := d.nmi, irqNow := s.poll.irqNow || d.irq,
                    pendingNmi := s.poll.pendingNmi || asserted }
  let p := sample before nmi irq false
  let poll :=
    if first == 0 then
      -- T5 and T6 inhibit new NMI recognition. At T0 the latch clears, and the
      -- detector rearms unless an already serviced edge is still held (Visual6502).
      match s.cycles + 1 with
      | 5 => { s.poll with previousLine := nmi && s.poll.previousLine }
      | 6 =>
        let disarmed := s.poll.previousLine || s.poll.pendingNmi
        { p with pendingNmi := false, previousLine := nmi && disarmed }
      | _ => p
    else if first &&& 0x1f != 0x10 then p
    else match s.cycles + 1 with
      -- A taken branch keeps the poll before the operand read through cycle 3.
      | 3 => { p with previousNmi := s.poll.previousNmi, irqPrevious := s.poll.irqPrevious }
      -- A page crossing adds a poll before cycle 4. Keep an IRQ already accepted.
      | 4 => { p with irqPrevious := s.poll.irqPrevious || p.irqPrevious }
      | _ => p
  { s with poll, first, cycles := s.cycles + 1 }

private def adapter (i : Interface α) (entry : Bool) : MOS6502.Bus (Transfer α) where
  read s addr :=
    let (v, device) := i.read s.device addr.toNat
    -- Interrupt entry substitutes BRK internally, no matter which opcode was on the bus.
    (v.toUInt8, tick i { s with device } (if entry then 0 else v.toUInt8))
  write s addr data :=
    let device := i.write s.device addr.toNat data.toNat
    tick i { s with device } data

private def withRdy (i : Interface α) : MOS6502.RdyBus (Transfer α) where
  toBus := adapter i false
  readHeld := i.readHeld.map fun handle s first corrected ↦
    let (v, device) := handle s.device first.toNat corrected.toNat
    ((i.dma device).isSome, tick i { s with device } v.toUInt8)

private def start (m : Machine α) (poll : Poll) : MOS6502.Machine (Transfer α) :=
  let r := m.cpu
  { cpu := ⟨r.pc.toUInt16, r.a.toUInt8, r.x.toUInt8, r.y.toUInt8, r.p.toUInt8, r.sp.toUInt8⟩
    bus := { device := m.bus, poll }
    jammed := m.jammed }

private def finish (old : State) (m : MOS6502.Machine (Transfer α)) : Machine α :=
  let r := m.cpu
  let s := m.bus
  let p := s.poll
  let poll :=
    if s.first == 0 || m.jammed then
      -- Entry clears the latch on cycle 6. If cycle 7 stalls, a new NMI can
      -- already be pending by the time the high vector byte arrives.
      { p with previousNmi := !m.jammed && p.previousNmi, irqPrevious := false, irqNow := false }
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
  let next := match selected m.poll with
    | some cause =>
      let poll := { m.poll with pendingNmi := cause == .nmi || m.poll.pendingNmi }
      (MOS6502.serviceInterruptWithNmi (adapter i true) (·.poll.pendingNmi) (start m poll)).2
    | none => MOS6502.stepWithNmi .nes (withRdy i) (·.poll.pendingNmi) (start m m.poll) i.lxaMask
  set (finish m.cpu next)
  return !next.jammed

/-- Seven reset reads discard pending requests and release JAM. Retain the line level
so an NMI already held across reset does not create a second edge. -/
def reset (i : Interface α) : Run α Unit := do
  let m ← get
  let current := start m { previousLine := m.poll.previousLine }
  set (finish m.cpu (MOS6502.reset (adapter i true) current).2)

theorem nmi_priority (p : Poll) (h : p.previousNmi = true) : selected p = some .nmi := by
  simp [selected, h]
theorem irq_masked (p : Poll) (nmi irq : Bool) : (sample p nmi irq true).irqNow = false := by
  simp [sample]
theorem nmi_edge (p : Poll) (irq masked : Bool) (h : p.previousLine = false) :
    (sample p true irq masked).pendingNmi = true := by simp [sample, h]
theorem held_nmi (p : Poll) (irq masked : Bool) (h : p.previousLine = true) :
    (sample p true irq masked).pendingNmi = p.pendingNmi := by simp [sample, h]
end Lemurs.NES.Bus
