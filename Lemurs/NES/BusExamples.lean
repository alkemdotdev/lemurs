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

-- One NMI pulse at each possible entry cycle, with distinguishable stack and vector bytes.
-- The discarded opcode for IRQ looks like a branch. It must not change the entry timing.
private def pulseEntry (irq : Bool) (cycle : Nat) : Machine TestBus :=
  let m := initial 0x8000 0xfd 1 [(0x8000, if irq then 0xd0 else 0),
    (0xfffe, 0x34), (0xffff, 0x12), (0xfffa, 0x78), (0xfffb, 0x56)]
  let i := { device with signals := fun b ↦ (b.events.length == cycle, false) }
  ((step i).run { m with poll := { irqPrevious := irq } }).2

#guard
  [false, true].all fun irq ↦
    (List.range 7).all fun k ↦
      let m := pulseEntry irq (k + 1)
      let hijacked := k < 4
      let vector := if hijacked then [Event.read 0xfffa 0x78, .read 0xfffb 0x56]
                    else [.read 0xfffe 0x34, .read 0xffff 0x12]
      let stack := [Event.write 0x1fd 0x80, .write 0x1fc (if irq then 0 else 2),
                    .write 0x1fb (if irq then 0x21 else 0x31)]
      m.bus.events.drop 2 == stack ++ vector &&
        m.cpu.pc == (if hijacked then 0x5678 else 0x1234) && m.cpu.p == 5 &&
        selected m.poll == none && m.poll.pendingNmi == (k == 6)

-- NMI on the preceding NOP's final cycle arrives too late for its poll but can hijack BRK.
#guard
  let i := { device with signals := fun b ↦ (b.events.length == 2, false) }
  let m := initial 0x7fff 0xfd 1 [(0x7fff, 0xea), (0xfffa, 0x78), (0xfffb, 0x56)]
  let ready := ((step i).run m).2
  let next := ((step i).run ready).2
  selected ready.poll == none && ready.poll.pendingNmi && next.cpu.pc == 0x5678 &&
    getCell next.bus 0x1fb == 0x31 && !next.poll.pendingNmi

-- A held NMI uses the selected vector once. Reset also leaves the line disarmed.
#guard
  let i := { device with signals := fun _ ↦ (true, false) }
  let m := initial 0x8000 0xfd 1 [(0xfffa, 0x78), (0xfffb, 0x56), (0x5678, 0xea)]
  let entry := ((step i).run m).2
  let first := ((step i).run entry).2
  let resetLine := ((reset i).run entry).2.poll
  entry.cpu.pc == 0x5678 && !entry.poll.pendingNmi && first.cpu.pc == 0x5679 &&
    selected first.poll == none && resetLine.previousLine && !resetLine.pendingNmi

-- Return from NMI with the line still asserted. A subsequent BRK must not rearm it.
#guard
  let i := { device with signals := fun _ ↦ (true, false) }
  let m := initial 0x8000 0xfd 0x26 [(0xfffa, 0x78), (0xfffb, 0x56), (0x5678, 0x40),
    (0xfffe, 0x34), (0xffff, 0x12), (0x1234, 0x38)]
  let ready := { m with poll := { previousLine := true, pendingNmi := true, previousNmi := true } }
  let enter := fun s ↦ ((step i).run s).2
  let returned := enter (enter ready)
  let brk := enter returned
  let sec := enter brk
  returned.cpu.pc == 0x8000 && brk.cpu.pc == 0x1234 && sec.cpu.pc == 0x1235 &&
    sec.cpu.p == 0x27 && !sec.poll.pendingNmi && selected sec.poll == none

-- Releasing a previously serviced line on T5 rearms it for a new held assertion.
#guard
  let i := { device with signals := fun b ↦ (b.events.length != 5, false) }
  let m := initial 0x8000 0xfd 0x26 [(0xfffe, 0x34), (0xffff, 0x12)]
  let brk := ((step i).run { m with poll := { previousLine := true } }).2
  brk.cpu.pc == 0x1234 && brk.poll.pendingNmi && selected brk.poll == none

-- A one-cycle NMI on cycle 5 or 6 is lost. Hold it through the high vector read to
-- check that the handler's first instruction runs before the next interrupt.
def lateNmi : Interface TestBus :=
  { device with signals := fun b ↦ (b.events.length == 6 || b.events.length == 7, false) }

def afterBrk := ((step lateNmi).run (initial 0x8000 0xfd 4
  [(0xfffe, 0x34), (0xffff, 0x12), (0x1234, 0xea), (0xfffa, 0x78), (0xfffb, 0x56)])).2
#guard afterBrk.cpu.pc == 0x1234 && afterBrk.cpu.sp == 0xfa
#guard afterBrk.poll.pendingNmi && afterBrk.poll.previousLine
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

-- RDY extends an active poll. A stall on the opcode fetch is too early for a transient
-- IRQ to register, but it still latches a short NMI pulse.
private def stalledNop (d : DmaSample) (cycle : Nat) : Machine TestBus :=
  let i := { device with dma := fun b ↦ if b.events.length == cycle then some d else none }
  ((step i).run (initial 0x8000 0xfd 0 [(0x8000, 0xea)])).2

#guard selected (stalledNop ⟨true, false, false, false⟩ 1).poll == some .nmi
#guard selected (stalledNop ⟨true, false, true, false⟩ 2).poll == some .nmi
#guard selected (stalledNop ⟨false, false, true, false⟩ 2).poll == some .irq
#guard selected (stalledNop ⟨false, false, true, false⟩ 1).poll == none
#guard
  let i := { device with
    signals := fun b ↦ (false, b.events.length == 1)
    dma := fun b ↦ if b.events.length == 2 then some ⟨false, false, false, false⟩ else none }
  selected ((step i).run (initial 0x8000 0xfd 0 [(0x8000, 0xea)])).2.poll == some .irq

-- A stall on the high vector byte lets a new NMI mature before the handler opcode.
-- A pulse on the low byte is still lost, and an edge on completion waits one instruction.
private def stalledVector (cycle : Nat) (d : DmaSample) (first last : Nat) :
    Machine TestBus :=
  let i := { device with
    signals := fun b ↦ (first ≤ b.events.length && b.events.length ≤ last, false)
    dma := fun b ↦ if b.events.length == cycle then some d else none }
  ((step i).run (initial 0x8000 0xfd 0 [(0xfffe, 0x34), (0xffff, 0x12)])).2

#guard
  let pulse : DmaSample := ⟨true, false, false, false⟩
  let low := stalledVector 6 pulse 8 8
  let high := stalledVector 7 pulse 8 8
  let held := stalledVector 7 ⟨false, false, false, true⟩ 6 6
  let late := stalledVector 7 ⟨false, false, false, false⟩ 7 7
  selected low.poll == none && !low.poll.pendingNmi &&
    selected high.poll == some .nmi && high.cpu.pc == 0x1234 &&
    selected held.poll == some .nmi && selected late.poll == none && late.poll.pendingNmi &&
    (run high).2.bus.events.drop 7 == [.read 0x1234 0, .read 0x1234 0, .write 0x1fa 0x12,
      .write 0x1f9 0x34, .write 0x1f8 0x24, .read 0xfffa 0, .read 0xfffb 0]
-- Simulate one stalled read in cycle 4. Downward crossings keep their old page.
private def crossingReads (pc offset : Nat) : List Event :=
  let i := { device with
    read := fun (b : TestBus) a ↦
      let b := if b.events.length == 3 then (device.read b a).2 else b
      device.read b a
    readHeld := some fun b a next ↦ device.read (device.read b a).2 next }
  let m := initial pc 0xfd 0 [(pc, 0xd0), (pc + 1, offset)]
  ((step i).run m).2.bus.events.drop 3

#guard crossingReads 0x80fc 5 == [.read 0x8003 0, .read 0x8103 0]
#guard crossingReads 0x8103 0xf9 == [.read 0x81fe 0, .read 0x81fe 0]
#guard crossingReads 0xfffc 5 == [.read 0xff03 0, .read 3 0]
#guard crossingReads 0x8100 5 == []

-- The provisional $8002 read takes place before the page carry. Hold RDY for one
-- cycle, then inspect the address used for the repeat and the final access.
private def stalledIndexed (op : Nat) (indirect : Bool := false) : List Event :=
  let i := { device with
    dma := fun (b : TestBus) ↦
      if b.events.length == (if indirect then 6 else 5) then some ⟨false, false, false, false⟩
      else none
    readHeld := some fun b a next ↦ device.read (device.read b a).2 next }
  let m := initial 0x90fc 0xfd 0 [(0x90fc, op), (0x90fd, 0xff), (0x90fe, 0x80),
    (0xff, 0xff), (0, 0x80), (0x8002, 3), (0x8102, 5)]
  let s := { m with cpu.a := 3, cpu.x := 3, cpu.y := 3 }
  ((step i).run s).2.bus.events.drop (if indirect then 4 else 3)

#guard
  let pair := [Event.read 0x8002 3, .read 0x8102 5]
  stalledIndexed 0xbd == pair ++ [.read 0x8102 5] && -- LDA absolute,X
    stalledIndexed 0xb1 true == pair ++ [.read 0x8102 5] && -- LDA (zp),Y
    stalledIndexed 0x91 true == pair ++ [.write 0x8102 3] && -- STA (zp),Y
    stalledIndexed 0x1e == pair ++ [.read 0x8102 5, .write 0x8102 5, .write 0x8102 10] &&
    stalledIndexed 0x1c == pair ++ [.read 0x8102 5] -- NOP absolute,X

-- AHX, TAS, SHY and SHX keep the masked page, but RDY removes the mask from the data.
#guard
  let expected := [Event.read 0x8002 3, .read 0x0102 0, .write 0x0102 3]
  let m := initial 0x90fc 0xfd 0 [(0x90fc, 0x9e), (0x90fd, 0xff), (0x90fe, 0x80)]
  let normal := (run { m with cpu.x := 3, cpu.y := 3 }).2
  normal.bus.events.drop 3 == [.read 0x8002 0, .write 0x0102 1] &&
    stalledIndexed 0x93 true == expected &&
    [0x9b, 0x9c, 0x9e, 0x9f].all fun op ↦ stalledIndexed op == expected

end Lemurs.NES.BusExamples
