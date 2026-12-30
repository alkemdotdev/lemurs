import Std

/-! Instruction-boundary state and cycle-by-cycle bus effects shared by the NMOS 6502 and 2A03. -/
namespace Lemurs.Hardware.MOS6502

/-- Both chips store D. Only the NMOS 6502 uses it for arithmetic. -/
inductive Variant where
  | nmos | nes
  deriving BEq, DecidableEq, Repr

/-- P is the caller's byte. Stack transfers synthesize the B and unused bits. -/
structure Registers where
  pc : UInt16
  a : UInt8
  x : UInt8
  y : UInt8
  p : UInt8
  sp : UInt8
  deriving BEq, DecidableEq, Repr

/-- Each callback performs one cycle. Even a discarded read can change the bus state. -/
structure Bus (α : Type) where
  read : α → UInt16 → UInt8 × α
  write : α → UInt16 → UInt8 → α

/-- During an address correction, RDY can extend a discarded read across two
addresses. A simple bus still performs just the initial read. -/
structure RdyBus (α : Type) extends Bus α where
  /-- Return true only if RDY actually stalled this access. The byte is discarded. -/
  readHeld : Option (α → UInt16 → UInt16 → Bool × α) := none

instance : Coe (RdyBus α) (Bus α) := ⟨RdyBus.toBus⟩

structure Machine (α : Type) where
  cpu : Registers
  bus : α
  jammed : Bool := false
  deriving BEq, DecidableEq, Repr

abbrev Run (α : Type) := StateM (Machine α)

def readCycle (b : Bus α) (addr : UInt16) : Run α UInt8 := do
  let m ← get
  let (data, bus) := b.read m.bus addr
  set { m with bus }
  return data

/-- Use the corrected address only for repeats after a stall. -/
def dummyRead (b : RdyBus α) (first corrected : UInt16) : Run α Bool := do
  if let some held := b.readHeld then
    let m ← get
    let (stalled, bus) := held m.bus first corrected
    set { m with bus }
    return stalled
  discard <| readCycle b first
  return false

def writeCycle (b : Bus α) (addr : UInt16) (data : UInt8) : Run α Unit :=
  modify fun m ↦ { m with bus := b.write m.bus addr data }

def modifyCPU (f : Registers → Registers) : Run α Unit :=
  modify fun m ↦ { m with cpu := f m.cpu }

def fetch (b : Bus α) : Run α UInt8 := do
  let pc := (← get).cpu.pc
  let data ← readCycle b pc
  modifyCPU fun r ↦ { r with pc := pc + 1 }
  return data

def implied (b : Bus α) : Run α Unit := do
  discard <| readCycle b (← get).cpu.pc

inductive Mode where
  | imm | zp | zpX | zpY | abs | absX | absY | indX | indY
  deriving BEq, DecidableEq, Repr

inductive Rmw where
  | asl | lsr | rol | ror | inc | dec
  deriving BEq, DecidableEq, Repr

end Lemurs.Hardware.MOS6502
