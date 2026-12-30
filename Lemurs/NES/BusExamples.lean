import Lemurs.NES.Bus

namespace Lemurs.NES.BusExamples
open Lemurs.NES.CPU Lemurs.NES.Bus

inductive Event where
  | read (addr value : Nat)
  | write (addr value : Nat)
  deriving Repr, BEq, DecidableEq

structure TestBus where
  cells : List (Nat × Nat) := []
  events : List Event := []
  nmi : Bool := false
  irq : Bool := false
  deriving Repr

def getCell (b : TestBus) (addr : Nat) : Nat :=
  (b.cells.find? fun p ↦ p.1 == addr).map Prod.snd |>.getD 0

def device : Interface TestBus where
  read b addr :=
    let v := getCell b addr
    -- A controller-like read changes the value returned by the next read.
    let cells := if addr == 0x4016 then (addr, byte (v + 1)) :: b.cells else b.cells
    (v, { b with cells := cells, events := b.events ++ [.read addr v] })
  write b addr value :=
    { b with cells := (addr, value) :: b.cells, events := b.events ++ [.write addr value] }
  signals b := (b.nmi, b.irq)

def initial (pc sp p : Nat) (cells : List (Nat × Nat)) : Machine TestBus :=
  { cpu := ⟨pc, 0, 0, 0, p, sp, fun _ ↦ 0⟩, bus := { cells := cells } }

def run (m : Machine TestBus) : Bool × Machine TestBus := (step device).run m

-- BRK pushes PC+2 and the software B bit, then reads the IRQ vector.
#guard (run (initial 0x8000 0xfd 0 [] )).2.bus.events ==
  [.read 0x8000 0, .read 0x8001 0, .write 0x1fd 0x80, .write 0x1fc 2,
   .write 0x1fb 0x30, .read 0xfffe 0, .read 0xffff 0]
-- RTI reads the current stack address, not the next PC twice; stack wraps.
#guard (run (initial 0x4015 0xfd 4 [(0x4015, 0x40), (0x4016, 7),
    (0x1fe, 0x20), (0x1ff, 0x34), (0x100, 0x90)])).2.bus.events ==
  [.read 0x4015 0x40, .read 0x4016 7, .read 0x1fd 0, .read 0x1fe 0x20,
   .read 0x1ff 0x34, .read 0x100 0x90]
#guard (run (initial 0x4015 0xfd 4 [(0x4015, 0x40), (0x4016, 7)])).2.bus.cells.head! == (0x4016, 8)
-- Absolute LDA consumes the value delivered by the bus, including its read effect.
def ldaDevice := run (initial 0x8000 0xfd 0 [(0x8000, 0xad), (0x8001, 0x16),
  (0x8002, 0x40), (0x4016, 0x80)])
#guard ldaDevice.2.cpu.a == 0x80
#guard ldaDevice.2.cpu.p == 0x80
#guard getCell ldaDevice.2.bus 0x4016 == 0x81
#guard ldaDevice.2.cpu.pc == 0x8003
-- The first write in a read-modify-write is observable even though overwritten.
#guard (run (initial 0x8000 0xff 0 [(0x8000, 0xe6), (0x8001, 0x42),
    (0x42, 0xff)])).2.bus.events ==
  [.read 0x8000 0xe6, .read 0x8001 0x42, .read 0x42 0xff,
   .write 0x42 0xff, .write 0x42 0]
-- SLO $4016,X with X=0 reads the same port twice. Only the second byte feeds ASL and ORA.
#guard
  let (ok, m) := run (initial 0x8000 0xff 0 [(0x8000, 0x1f), (0x8001, 0x16),
    (0x8002, 0x40), (0x4016, 0x3f)])
  ok && m.cpu.a == 0x80 && m.cpu.p == 0x80 && m.bus.events ==
    [.read 0x8000 0x1f, .read 0x8001 0x16, .read 0x8002 0x40,
     .read 0x4016 0x3f, .read 0x4016 0x40, .write 0x4016 0x40, .write 0x4016 0x80]

-- Wrap all registers and device bytes at the interface. ADC stays binary with D set.
#guard
  let m := initial 0x1ffff 0x1fd 0x108 [(0xffff, 0x169), (0, 0x101)]
  let (ok, next) := run { m with cpu := { m.cpu with a := 0x109, x := 0x101, y := 0x102 } }
  ok && next.cpu.pc == 1 && next.cpu.a == 10 && next.cpu.p == 8 &&
    next.cpu.sp == 0xfd && next.cpu.x == 1 && next.cpu.y == 2

-- Every opcode reaches the core. Only the twelve JAM bytes stop execution.
#guard
  (List.range 256).all fun op ↦
    let (ok, m) := run (initial 0x8000 0xff 0 [(0x8000, op)])
    let jam := [2, 0x12, 0x22, 0x32, 0x42, 0x52, 0x62, 0x72, 0x92, 0xb2, 0xd2, 0xf2].contains op
    ok != jam && m.jammed == jam && m.bus.events.head? == some (.read 0x8000 op)

-- JAM performs its finite read sequence once. Even a selected IRQ cannot restart it.
def jammed := (run (initial 0x4015 0 0 [(0x4015, 2), (0xfffc, 0x34), (0xfffd, 0x12)])).2
#guard jammed.bus.events.length == 11 && getCell jammed.bus 0x4016 == 1
#guard
  let (ok, m) := run { jammed with poll := { irqPrevious := true } }
  !ok && m.jammed && m.bus.events == jammed.bus.events && m.cpu.pc == 0x4016
#guard
  let m := ((reset device).run jammed).2
  !m.jammed && m.cpu.pc == 0x1234 && m.cpu.sp == 0xfd && m.cpu.p == 4 &&
    m.bus.events.drop 11 == [.read 0x4016 1, .read 0x4016 2, .read 0x100 0,
      .read 0x1ff 0, .read 0x1fe 0, .read 0xfffc 0x34, .read 0xfffd 0x12]

#guard selected { previousNmi := true, irqPrevious := true } == some .nmi
#guard (sample {} true true true).irqNow == false
#guard (sample {} true true true).pendingNmi == true
def irqMachine : Machine TestBus :=
  { (initial 0x8000 0xfd 0 [(0xfffe, 0x34), (0xffff, 0x12)]) with
    poll := { irqPrevious := true } }
#guard (run irqMachine).2.bus.events ==
  [.read 0x8000 0, .read 0x8000 0, .write 0x1fd 0x80, .write 0x1fc 0,
   .write 0x1fb 0x20, .read 0xfffe 0x34, .read 0xffff 0x12]
#guard (run irqMachine).2.cpu.pc == 0x1234
#guard (run irqMachine).2.cpu.p == 4
def nmiMachine : Machine TestBus :=
  { irqMachine with
    poll := { previousNmi := true, irqPrevious := true }
    bus := { cells := [(0xfffa, 0x78), (0xfffb, 0x56)] } }
#guard (run nmiMachine).2.cpu.pc == 0x5678
#guard (run nmiMachine).2.bus.events.drop 5 == [.read 0xfffa 0x78, .read 0xfffb 0x56]
-- Pulse NMI only on the low vector read. Entry latches it but does not poll.
def lateNmi : Interface TestBus :=
  { device with signals := fun b ↦ (b.events.length == 6, false) }

def afterBrk := ((step lateNmi).run (initial 0x8000 0xfd 4
  [(0xfffe, 0x34), (0xffff, 0x12), (0x1234, 0xea), (0xfffa, 0x78), (0xfffb, 0x56)])).2
#guard afterBrk.cpu.pc == 0x1234 && afterBrk.cpu.sp == 0xfa
#guard afterBrk.poll.pendingNmi && !afterBrk.poll.previousLine
#guard selected afterBrk.poll == none

def afterNop := ((step lateNmi).run afterBrk).2
#guard afterNop.bus.events.drop 7 == [.read 0x1234 0xea, .read 0x1235 0]
#guard afterNop.cpu.pc == 0x1235 && afterNop.cpu.sp == 0xfa
#guard selected afterNop.poll == some .nmi

def afterNmi := ((step lateNmi).run afterNop).2
#guard afterNmi.cpu.pc == 0x5678 && afterNmi.cpu.sp == 0xf7
#guard !afterNmi.poll.pendingNmi && selected afterNmi.poll == none
-- SEI cannot cancel an IRQ already sampled on its first cycle.
def seiMachine : Machine TestBus :=
  { (initial 0x8000 0xfd 0 [(0x8000, 0x78)]) with bus :=
    { cells := [(0x8000, 0x78)], irq := true } }
#guard (run seiMachine).2.cpu.p == 4
#guard selected (run seiMachine).2.poll == some .irq
-- CLI does not make a masked sample eligible retroactively.
def cliMachine : Machine TestBus :=
  { (initial 0x8000 0xfd 4 [(0x8000, 0x58)]) with bus :=
    { cells := [(0x8000, 0x58)], irq := true } }
#guard (run cliMachine).2.cpu.p == 0
#guard selected (run cliMachine).2.poll == none
-- RTI restores I before the IRQ poll. PLP restores it afterwards.
def pullWithIrq (op beforeP stacked cycle : Nat) : Machine TestBus :=
  let i := { device with signals := fun b ↦ (false, b.events.length == cycle) }
  ((step i).run (initial 0x8000 0xfd beforeP [(0x8000, op), (0x1fe, stacked)])).2

#guard (pullWithIrq 0x40 4 0x10 5).cpu.p == 0x20
#guard selected (pullWithIrq 0x40 4 0 5).poll == some .irq
#guard selected (pullWithIrq 0x40 4 0 6).poll == none
#guard selected (pullWithIrq 0x40 0 4 5).poll == none
#guard selected (pullWithIrq 0x28 0 4 3).poll == some .irq
#guard selected (pullWithIrq 0x28 4 0 3).poll == none

-- BNE polls before the offset read, then again only on a page crossing.
def branchPulse (pc p cycle : Nat) (nmi : Bool := false) : Machine TestBus :=
  let i := { device with signals := fun b ↦
    let pulse := b.events.length == cycle
    (pulse && nmi, pulse && !nmi) }
  ((step i).run (initial pc 0xfd p [(pc, 0xd0), (pc + 1, 2)])).2

#guard selected (branchPulse 0x8000 2 1).poll == some .irq -- not taken
#guard selected (branchPulse 0x8000 0 1).poll == some .irq
#guard selected (branchPulse 0x8000 0 2).poll == none
#guard selected (branchPulse 0x80fc 0 1).poll == some .irq
#guard selected (branchPulse 0x80fc 0 2).poll == none
#guard selected (branchPulse 0x80fc 0 3).poll == some .irq
#guard (branchPulse 0x80fc 0 3).bus.events ==
  [.read 0x80fc 0xd0, .read 0x80fd 2, .read 0x80fe 0, .read 0x8000 0]
#guard
  let m := branchPulse 0x8000 0 2 true
  m.poll.pendingNmi && selected m.poll == none
#guard selected (branchPulse 0x80fc 0 2 true).poll == some .nmi
end Lemurs.NES.BusExamples
