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
#guard (run (initial 0x8000 0xff 0 [(0x8000, 0x02)])).1 == false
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
end Lemurs.NES.BusExamples
