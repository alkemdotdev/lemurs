import Lemurs.Hardware.MOS6502.Types

/-! Documented opcodes of the NMOS 6502 and the Ricoh 2A03. One bus effect per CPU cycle. -/
namespace Lemurs.Hardware.MOS6502

def setFlag (p mask : UInt8) (on : Bool) : UInt8 :=
  if on then p ||| mask else p &&& ~~~mask

def withNZ (p d : UInt8) : UInt8 :=
  (p &&& 0x7d) ||| (d &&& 0x80) ||| (if d == 0 then 2 else 0)

def compareReg (r : Registers) (lhs rhs : UInt8) : Registers :=
  { r with p := withNZ (setFlag r.p 1 (lhs >= rhs)) (lhs - rhs) }

private def sumFlags (r : Registers) (rhs result : UInt8) (carry : Bool) : UInt8 :=
  let overflow := ((r.a ^^^ result) &&& (rhs ^^^ result) &&& 0x80) != 0
  withNZ (setFlag (setFlag r.p 1 carry) 0x40 overflow) result

/-- NMOS decimal ADC propagates one decimal carry between digits, even with invalid BCD.
Z samples the binary sum. N and V see the high digit before its decimal correction. -/
def adc (v : Variant) (r : Registers) (d : UInt8) : Registers :=
  let c := r.p &&& 1
  let sum := r.a.toUInt16 + d.toUInt16 + c.toUInt16
  if v == .nmos && r.p &&& 8 != 0 then
    let lo := (r.a &&& 15) + (d &&& 15) + c
    let hi := (r.a >>> 4) + (d >>> 4) + (if lo > 9 then 1 else 0)
    let lowDigit := (lo + (if lo > 9 then 6 else 0)) &&& 15
    let highDigit := hi + (if hi > 9 then 6 else 0)
    let flags := sumFlags r d (hi <<< 4) (hi > 9)
    { r with a := (highDigit <<< 4) ||| lowDigit, p := setFlag flags 2 (sum.toUInt8 == 0) }
  else
    { r with a := sum.toUInt8, p := sumFlags r d sum.toUInt8 (sum > 255) }

/-- SBC always samples the binary flags. Decimal subtraction corrects each borrowed digit
separately, leaving a borrow from the low digit's correction out of the high digit. -/
def sbc (v : Variant) (r : Registers) (d : UInt8) : Registers :=
  let c := r.p &&& 1
  let sum := r.a.toUInt16 + (~~~d).toUInt16 + c.toUInt16
  let p := sumFlags r (~~~d) sum.toUInt8 (sum > 255)
  if v == .nmos && r.p &&& 8 != 0 then
    let borrow := (r.a &&& 15) < (d &&& 15) + (1 - c)
    let lo := (sum.toUInt8 - (if borrow then 6 else 0)) &&& 15
    let hi := (sum.toUInt8 &&& 0xf0) - (if sum <= 255 then 0x60 else 0)
    { r with a := hi ||| lo, p }
  else
    { r with a := sum.toUInt8, p }

private def joinBytes (lo hi : UInt8) : UInt16 :=
  lo.toUInt16 ||| (hi.toUInt16 <<< 8)

def absolute (b : Bus α) : Run α UInt16 := do
  let lo ← fetch b
  let hi ← fetch b
  return joinBytes lo hi

def zeroPageWord (b : Bus α) (zp : UInt8) : Run α UInt16 := do
  let lo ← readCycle b zp.toUInt16
  let hi ← readCycle b (zp + 1).toUInt16
  return joinBytes lo hi

def wrongPage (base target : UInt16) : UInt16 :=
  (base &&& 0xff00) ||| (target &&& 0xff)

private def indexed (b : RdyBus α) (base : UInt16) (index : UInt8) (alwaysDummy : Bool) :
    Run α UInt16 := do
  let target := base + index.toUInt16
  let first := wrongPage base target
  if alwaysDummy || first != target then
    discard <| dummyRead b first target
  return target

/-- Stores and memory modifications always read the uncorrected indexed address.
A load needs the extra read only if the addition crosses a page. -/
def address (b : RdyBus α) (mode : Mode) (alwaysDummy : Bool) : Run α UInt16 := do
  let r := (← get).cpu
  match mode with
  | .imm =>
    modifyCPU fun s ↦ { s with pc := s.pc + 1 }
    return r.pc
  | .zp => return (← fetch b).toUInt16
  | .zpX | .zpY | .indX =>
    let zp ← fetch b
    discard <| readCycle b zp.toUInt16
    let offset := zp + (if mode == .zpY then r.y else r.x)
    if mode == .indX then zeroPageWord b offset else return offset.toUInt16
  | .abs => absolute b
  | .absX => indexed b (← absolute b) r.x alwaysDummy
  | .absY => indexed b (← absolute b) r.y alwaysDummy
  | .indY =>
    let base ← zeroPageWord b (← fetch b)
    indexed b base r.y alwaysDummy

def operand (b : RdyBus α) (mode : Mode) : Run α UInt8 := do
  readCycle b (← address b mode false)

private def transform (kind : Rmw) (p data : UInt8) : UInt8 × UInt8 :=
  let carry := p &&& 1
  let (d, flags) := match kind with
    | .asl => (data <<< 1, setFlag p 1 (data >= 128))
    | .rol => ((data <<< 1) ||| carry, setFlag p 1 (data >= 128))
    | .lsr => (data >>> 1, setFlag p 1 (data &&& 1 != 0))
    | .ror => ((data >>> 1) ||| (carry <<< 7), setFlag p 1 (data &&& 1 != 0))
    | .inc => (data + 1, p)
    | .dec => (data - 1, p)
  (d, withNZ flags d)

/-- NMOS writes the original data during the modify cycle. Both writes reach the device. -/
def rmw (b : RdyBus α) (mode : Mode) (kind : Rmw) : Run α UInt8 := do
  let addr ← address b mode true
  let old ← readCycle b addr
  writeCycle b addr old
  let (d, p) := transform kind (← get).cpu.p old
  writeCycle b addr d
  modifyCPU fun r ↦ { r with p }
  return d

private def setPC (target : UInt16) : Run α Unit :=
  modifyCPU fun r ↦ { r with pc := target }

private def branch (b : RdyBus α) (taken : Bool) : Run α Unit := do
  let offset ← fetch b
  if taken then
    let pc := (← get).cpu.pc
    let target := pc + (if offset < 128 then offset.toUInt16 else offset.toUInt16 ||| 0xff00)
    discard <| readCycle b pc
    let first := wrongPage pc target
    if first != target then
      -- The address carry takes effect even when RDY delays the CPU.
      -- A backward crossing keeps the old page until the next opcode.
      discard <| dummyRead b first (if offset < 128 then target else first)
    setPC target

private def indirectJump (b : Bus α) : Run α Unit := do
  let ptr ← absolute b
  let lo ← readCycle b ptr
  -- NMOS JMP ($xxFF) reads its high byte at $xx00.
  let hi ← readCycle b (wrongPage ptr (ptr + 1))
  setPC (joinBytes lo hi)

private def stack (sp : UInt8) : UInt16 := 0x100 + sp.toUInt16

private def push (b : Bus α) (d : UInt8) : Run α Unit := do
  writeCycle b (stack (← get).cpu.sp) d
  modifyCPU fun r ↦ { r with sp := r.sp - 1 }

private def pushPC (b : Bus α) : Run α Unit := do
  let pc := (← get).cpu.pc
  push b (pc >>> 8).toUInt8
  push b pc.toUInt8

private def beginPull (b : Bus α) : Run α Unit := do
  implied b
  discard <| readCycle b (stack (← get).cpu.sp)

private def pull (b : Bus α) : Run α UInt8 := do
  modifyCPU fun r ↦ { r with sp := r.sp + 1 }
  readCycle b (stack (← get).cpu.sp)

private def pullStatus (b : Bus α) : Run α Unit := do
  let d ← pull b
  modifyCPU fun r ↦ { r with p := (d &&& 0xcf) ||| 0x20 }

private def jsr (b : Bus α) : Run α Unit := do
  let lo ← fetch b
  discard <| readCycle b (stack (← get).cpu.sp)
  pushPC b
  -- The stack writes may have changed the high operand byte.
  let hi ← readCycle b (← get).cpu.pc
  setPC (joinBytes lo hi)

private def returnFrom (b : Bus α) (interrupt : Bool) : Run α Unit := do
  beginPull b
  if interrupt then pullStatus b
  let lo ← pull b
  let hi ← pull b
  setPC (joinBytes lo hi)
  if !interrupt then discard <| fetch b

inductive Interrupt where
  | irq | nmi
  deriving BEq, DecidableEq, Repr

private def loadVector (b : Bus α) (vector : UInt16) : Run α Unit := do
  modifyCPU fun r ↦ { r with p := r.p ||| 4 }
  let lo ← readCycle b vector
  let hi ← readCycle b (vector + 1)
  setPC (joinBytes lo hi)

private def enter (b : Bus α) (nmi : α → Bool) (software : Bool) : Run α Unit := do
  pushPC b
  -- T4 has just completed. Select both vector bytes before pushing P on T5.
  let vector : UInt16 := if nmi (← get).bus then 0xfffa else 0xfffe
  let p := (← get).cpu.p
  push b (setFlag (p ||| 0x20) 0x10 software)
  loadVector b vector

/-- Hardware entry with a late NMI decision. The caller reports whether NMI is latched
after the PCL write, including an NMI already accepted at the instruction boundary. -/
def serviceInterruptWithNmi (b : Bus α) (nmi : α → Bool) : Run α Unit := do
  unless (← get).jammed do
    implied b
    implied b
    enter b nmi false

/-- Service a previously accepted interrupt at an instruction boundary. The caller owns
line sampling, arbitration and masking. This sequence assumes a stable vector selection. -/
def serviceInterrupt (b : Bus α) (cause : Interrupt) : Run α Unit :=
  serviceInterruptWithNmi b (fun _ ↦ cause == .nmi)

/-- Seven cycles of reset entry at an instruction boundary, including release from JAM.
The caller supplies initial registers. Power-up values and time under RESET are external.
See Michael Steil's Visual6502 trace at https://www.pagetable.com/94. -/
def reset (b : Bus α) : Run α Unit := do
  modify fun m ↦ { m with jammed := false }
  implied b
  implied b
  for _ in [:3] do
    discard <| readCycle b (stack (← get).cpu.sp)
    modifyCPU fun r ↦ { r with sp := r.sp - 1 }
  loadVector b 0xfffc

private def loadA (r : Registers) (d : UInt8) : Registers :=
  { r with a := d, p := withNZ r.p d }

private def loadX (r : Registers) (d : UInt8) : Registers :=
  { r with x := d, p := withNZ r.p d }

private def loadY (r : Registers) (d : UInt8) : Registers :=
  { r with y := d, p := withNZ r.p d }

private def bitTest (r : Registers) (d : UInt8) : Registers :=
  { r with p := setFlag ((r.p &&& 0x3f) ||| (d &&& 0xc0)) 2 (r.a &&& d == 0) }

private def store (b : RdyBus α) (mode : Mode) (d : UInt8) : Run α Unit := do
  writeCycle b (← address b mode true) d

-- In aaabbb01 opcodes, aaa selects the accumulator operation and bbb the addressing mode.
-- $89 (STA immediate) is the one undocumented slot in this group.
private def accumulatorGroup (v : Variant) (b : RdyBus α) (op : UInt8) : Run α Unit := do
  let mode : Mode := match (op >>> 2) &&& 7 with
    | 0 => .indX
    | 1 => .zp
    | 2 => .imm
    | 3 => .abs
    | 4 => .indY
    | 5 => .zpX
    | 6 => .absY
    | _ => .absX
  let operation := op >>> 5
  if operation == 4 then
    store b mode (← get).cpu.a
  else
    let d ← operand b mode
    modifyCPU fun r ↦ match operation with
      | 0 => loadA r (r.a ||| d)
      | 1 => loadA r (r.a &&& d)
      | 2 => loadA r (r.a ^^^ d)
      | 3 => adc v r d
      | 5 => loadA r d
      | 6 => compareReg r r.a d
      | _ => sbc v r d

private def shiftA (b : Bus α) (kind : Rmw) : Run α Unit := do
  implied b
  modifyCPU fun r ↦
    let (a, p) := transform kind r.p r.a
    { r with a, p }

private def memoryChange (b : RdyBus α) (op : UInt8) (kind : Rmw) : Run α Unit := do
  let mode : Mode := match op &&& 0x1f with
    | 0x06 => .zp
    | 0x0e => .abs
    | 0x16 => .zpX
    | _ => .absX
  discard <| rmw b mode kind

private def readOp (b : RdyBus α) (mode : Mode) (f : Registers → UInt8 → Registers) :
    Run α Unit := do
  let data ← operand b mode
  modifyCPU fun r ↦ f r data

private def internal (b : Bus α) (f : Registers → Registers) : Run α Unit := do
  implied b
  modifyCPU f

private def flagOp (b : Bus α) (mask : UInt8) (on : Bool) : Run α Unit :=
  internal b fun r ↦ { r with p := setFlag r.p mask on }

/-- Like `official`, with the NMI latch checked after BRK pushes PCL. -/
def officialWithNmi (v : Variant) (b : RdyBus α) (op : UInt8) (nmi : α → Bool) : Run α Bool := do
  if op &&& 3 == 1 && op != 0x89 then
    accumulatorGroup v b op
    return true
  let r := (← get).cpu
  match op with
  | 0x00 =>
    discard <| fetch b
    enter b nmi true
  | 0x20 => jsr b
  | 0x40 => returnFrom b true
  | 0x60 => returnFrom b false
  | 0x4c => setPC (← absolute b)
  | 0x6c => indirectJump b
  | 0x08 => implied b; push b (r.p ||| 0x30)
  | 0x48 => implied b; push b r.a
  | 0x28 => beginPull b; pullStatus b
  | 0x68 =>
    beginPull b
    let d ← pull b
    modifyCPU fun s ↦ loadA s d
  | 0x10 => branch b (r.p &&& 0x80 == 0)
  | 0x30 => branch b (r.p &&& 0x80 != 0)
  | 0x50 => branch b (r.p &&& 0x40 == 0)
  | 0x70 => branch b (r.p &&& 0x40 != 0)
  | 0x90 => branch b (r.p &&& 1 == 0)
  | 0xb0 => branch b (r.p &&& 1 != 0)
  | 0xd0 => branch b (r.p &&& 2 == 0)
  | 0xf0 => branch b (r.p &&& 2 != 0)
  | 0x0a => shiftA b .asl
  | 0x2a => shiftA b .rol
  | 0x4a => shiftA b .lsr
  | 0x6a => shiftA b .ror
  | 0x06 | 0x0e | 0x16 | 0x1e => memoryChange b op .asl
  | 0x26 | 0x2e | 0x36 | 0x3e => memoryChange b op .rol
  | 0x46 | 0x4e | 0x56 | 0x5e => memoryChange b op .lsr
  | 0x66 | 0x6e | 0x76 | 0x7e => memoryChange b op .ror
  | 0xc6 | 0xce | 0xd6 | 0xde => memoryChange b op .dec
  | 0xe6 | 0xee | 0xf6 | 0xfe => memoryChange b op .inc
  | 0x24 => readOp b .zp bitTest
  | 0x2c => readOp b .abs bitTest
  | 0x84 => store b .zp r.y
  | 0x94 => store b .zpX r.y
  | 0x8c => store b .abs r.y
  | 0x86 => store b .zp r.x
  | 0x96 => store b .zpY r.x
  | 0x8e => store b .abs r.x
  | 0xa0 => readOp b .imm loadY
  | 0xa4 => readOp b .zp loadY
  | 0xb4 => readOp b .zpX loadY
  | 0xac => readOp b .abs loadY
  | 0xbc => readOp b .absX loadY
  | 0xa2 => readOp b .imm loadX
  | 0xa6 => readOp b .zp loadX
  | 0xb6 => readOp b .zpY loadX
  | 0xae => readOp b .abs loadX
  | 0xbe => readOp b .absY loadX
  | 0xc0 => readOp b .imm fun s ↦ compareReg s s.y
  | 0xc4 => readOp b .zp fun s ↦ compareReg s s.y
  | 0xcc => readOp b .abs fun s ↦ compareReg s s.y
  | 0xe0 => readOp b .imm fun s ↦ compareReg s s.x
  | 0xe4 => readOp b .zp fun s ↦ compareReg s s.x
  | 0xec => readOp b .abs fun s ↦ compareReg s s.x
  | 0x88 => internal b fun s ↦ loadY s (s.y - 1)
  | 0xc8 => internal b fun s ↦ loadY s (s.y + 1)
  | 0xca => internal b fun s ↦ loadX s (s.x - 1)
  | 0xe8 => internal b fun s ↦ loadX s (s.x + 1)
  | 0x8a => internal b fun s ↦ loadA s s.x
  | 0x98 => internal b fun s ↦ loadA s s.y
  | 0xaa => internal b fun s ↦ loadX s s.a
  | 0xa8 => internal b fun s ↦ loadY s s.a
  | 0xba => internal b fun s ↦ loadX s s.sp
  | 0x9a => internal b fun s ↦ { s with sp := s.x }
  | 0x18 => flagOp b 1 false
  | 0x38 => flagOp b 1 true
  | 0x58 => flagOp b 4 false
  | 0x78 => flagOp b 4 true
  | 0xb8 => flagOp b 0x40 false
  | 0xd8 => flagOp b 8 false
  | 0xf8 => flagOp b 8 true
  | 0xea => implied b
  | _ => return false
  return true

/-- Execute a documented opcode after its fetch. False leaves the post-fetch state untouched
so a chip-specific decoder can handle an undocumented slot without another read. -/
def official (v : Variant) (b : Bus α) (op : UInt8) : Run α Bool :=
  officialWithNmi v { toBus := b } op (fun _ ↦ false)

-- INC $4000,X with X=0 reads the same device twice. Its second response feeds both writes.
#guard
  let b : Bus (Array (UInt16 × Option UInt8)) := {
    read := fun log addr ↦
      let d : UInt8 := match log.size with
        | 0 => 0
        | 1 => 0x40
        | 2 => 0
        | _ => 0x7f
      (d, log.push (addr, none))
    write := fun log addr d ↦ log.push (addr, some d) }
  let m : Machine _ := ⟨⟨0xffff, 0, 0, 0, 0x22, 0⟩, #[], false⟩
  let (ok, next) := official .nes b 0xfe m
  ok && next.cpu.pc == 1 && next.cpu.p == 0xa0 &&
    next.bus == #[(0xffff, none), (0, none), (0x4000, none), (0x4000, none),
      (0x4000, some 0x7f), (0x4000, some 0x80)]

-- Interrupt entry repeats the PC read and wraps SP. Push P before masking interrupts.
#guard
  let b : Bus (Array (UInt16 × Option UInt8)) := {
    read := fun log addr ↦ (addr.toUInt8, log.push (addr, none))
    write := fun log addr d ↦ log.push (addr, some d) }
  let m : Machine _ := ⟨⟨0x1234, 0, 0, 0, 0x29, 0⟩, #[], false⟩
  [Interrupt.irq, Interrupt.nmi].all fun cause ↦
    let vector : UInt16 := if cause == .nmi then 0xfffa else 0xfffe
    let pc : UInt16 := if cause == .nmi then 0xfbfa else 0xfffe
    let next := (serviceInterrupt b cause m).2
    next.cpu == { m.cpu with pc, sp := 0xfd, p := 0x2d } &&
      next.bus == #[(0x1234, none), (0x1234, none), (0x100, some 0x12), (0x1ff, some 0x34),
        (0x1fe, some 0x29), (vector, none), (vector + 1, none)]

-- RESET exits a jam. The three suppressed writes are still externally visible reads.
#guard
  let b : Bus (Array (UInt16 × Bool)) := {
    read := fun log addr ↦ (addr.toUInt8, log.push (addr, false))
    write := fun log addr _ ↦ log.push (addr, true) }
  let m : Machine _ := ⟨⟨0x1234, 0x56, 0x78, 0x9a, 0x29, 0⟩, #[], true⟩
  let next := (reset b m).2
  !next.jammed && next.cpu == { m.cpu with pc := 0xfdfc, sp := 0xfd, p := 0x2d } &&
    next.bus == #[0x1234, 0x1234, 0x100, 0x1ff, 0x1fe, 0xfffc, 0xfffd].map (·, false)

end Lemurs.Hardware.MOS6502
