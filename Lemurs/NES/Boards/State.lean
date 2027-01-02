import Lemurs.NES.Boards.Parts
import Lemurs.NES.ConsoleKind
import Lemurs.NES.VideoChip

/-!
# What a board description means

The state holds the chips, the registers and two maps. A map names the chip and
the offset behind each 2 KiB of CPU addresses or 1 KiB of PPU addresses. It
changes only when a register changes that a window depends on.
-/
namespace Lemurs.NES.Boards

/-- The chip, the offset and the write enable behind one step of a map, or zero
if nothing answers. Offsets are multiples of 1 KiB, which leaves the low bits. -/
abbrev Slot := UInt32

def Memory.code : Memory → UInt32
  | .prg => 1 | .work => 2 | .chr => 3 | .chrRam => 4 | .names => 5 | .inner => 6 | .disk => 7

private def Slot.make (code : UInt32) (offset : Nat) (writable : Bool) : Slot :=
  (offset.toUInt32 &&& (0xfffffc00 : UInt32)) ||| (code <<< 1) ||| (if writable then 1 else 0)

@[inline] def Slot.offset (s : Slot) : Nat := (s &&& 0xfffffc00).toNat
@[inline] def Slot.code (s : Slot) : UInt32 := (s >>> 1) &&& 7
@[inline] def Slot.writable (s : Slot) : Bool := s &&& 1 != 0

/-- The wires of one image. -/
structure Pins where
  vertical : Bool := false
  fourScreen : Bool := false
  battery : Bool := false
  trainer : Bool := false
  switches : UInt32 := 0
  /-- A Vs. System. Its own RAM backs four name tables whatever the board asks
  for, and its panel shares the controller ports. -/
  arcade : Bool := false
  /-- The first player holds the stick behind $4017. -/
  crossed : Bool := false
  deriving Inhabited, BEq, Repr

structure State where
  board : Board
  /-- One bit for each register that a window depends on. -/
  mapped : Nat := 0
  /-- What `powerOn` finds in the description. Most boards need none of it. -/
  counts : Bool := false
  presents : Bool := false
  fetches : Bool := false
  supplies : Bool := false
  ticks : Bool := false
  /-- The console that this image asks for. -/
  region : Region := .ntsc
  startup : Startup := .nes001
  pins : Pins := {}
  /-- The console's picture processor, which the image names. -/
  video : VideoChip := .composite
  console : ConsoleKind := .standard
  regs : Array UInt32 := #[]
  prg : ByteArray := .empty
  chrRom : ByteArray := .empty
  chrRam : ByteArray := .empty
  wram : ByteArray := .empty
  ciram : ByteArray := .empty
  inner : ByteArray := .empty
  disk : ByteArray := .empty
  /-- Every 2 KiB of CPU addresses from $4000. -/
  cpuMap : Array Slot := #[]
  /-- Every 1 KiB of PPU addresses. The last four stay zero unless a board answers
  there on its own. -/
  ppuMap : Array Slot := #[]
  before : UInt32 := 0
  parts : Parts := {}
  deriving Inhabited

/-- The access that an expression can refer to. -/
structure Access where
  addr : UInt32 := 0
  data : UInt32 := 0
  cycle : UInt32 := 0
  mapped : UInt32 := 0
  openBus : UInt32 := 0

namespace State

def chip (s : State) : Memory → ByteArray
  | .prg => s.prg
  | .work => s.wram
  | .chr => if s.chrRom.isEmpty then s.chrRam else s.chrRom
  | .chrRam => s.chrRam
  | .names => s.ciram
  | .inner => s.inner
  | .disk => s.disk

@[inline] private def at_ (chip : ByteArray) (i : Nat) : UInt8 :=
  if h : i < chip.size then chip[i] else if chip.isEmpty then 0 else chip[i % chip.size]!

def banks (size shift : Nat) : Nat := max 1 ((size + (1 <<< shift) - 1) >>> shift)

private def truth (b : Bool) : UInt32 := if b then 1 else 0

/-- What an operator does to two values. Lean and Rust wrap alike. -/
def _root_.Lemurs.NES.Boards.Op.apply : Op → UInt32 → UInt32 → UInt32
  | .and, a, b => a &&& b
  | .or, a, b => a ||| b
  | .xor, a, b => a ^^^ b
  | .add, a, b => a + b
  | .sub, a, b => a - b
  | .mul, a, b => a * b
  | .mod, a, b => a % b
  | .shl, a, b => a <<< b
  | .shr, a, b => a >>> b
  | .eq, a, b => truth (a == b)
  | .lt, a, b => truth (a < b)

def eval (s : State) (x : Access) : Expr → UInt32
  | .const n => n
  | .reg i => s.regs[i]!
  | .regAt base i count => s.regs[base + (eval s x i).toNat % count]!
  | .addr => x.addr
  | .data => x.data
  | .cycle => x.cycle
  | .before => s.before
  | .mapped => x.mapped
  | .openBus => x.openBus
  | .pin .vertical => truth s.pins.vertical
  | .pin .fourScreen => truth s.pins.fourScreen
  | .pin .battery => truth s.pins.battery
  | .pin .chrRom => truth !s.chrRom.isEmpty
  | .pin .trainer => truth s.pins.trainer
  | .pin .switches => s.pins.switches
  | .banks m shift => (banks (s.chip m).size shift).toUInt32
  | .peek m offset => (at_ (s.chip m) (eval s x offset).toNat).toUInt32
  | .ask p port => s.parts.ask p (eval s x port)
  | .bin op a b => op.apply (eval s x a) (eval s x b)
  | .pick c a b => if eval s x c != 0 then eval s x a else eval s x b

/-! ## Maps -/

/-- The slot `step` bytes into bank `n` of a chip. An absent chip answers with
nothing. Missing address lines make a small chip repeat. -/
private def bankSlot (s : State) (m : Memory) (shift n step : Nat) (writable : Bool) : Slot :=
  let m := if m == .chr && s.chrRom.isEmpty then .chrRam else m
  let size := (s.chip m).size
  let rom := (m == .prg || m == .chr) && !s.board.soft
  if size == 0 then 0 else Slot.make m.code (((n <<< shift) + step) % size) (writable && !rom)

private def slotOf (s : State) (shift step : Nat) : Source → Slot
  | .nothing => 0
  | .pick c a b => if eval s {} c != 0 then slotOf s shift step a else slotOf s shift step b
  | .bank m n writable =>
    bankSlot s m shift (eval s {} n).toNat step (eval s {} writable != 0)

/-- Fill the steps of `2 ^ unit` bytes that a window covers. -/
private def place (s : State) (unit origin : Nat) (map : Array Slot) (w : Window) : Array Slot :=
  (List.range (1 <<< (w.shift - unit))).foldl (init := map) fun map i ↦
    map.set! (((w.start - origin) >>> unit) + i) (slotOf s w.shift (i <<< unit) w.source)

def remap (s : State) : State :=
  let cpu := s.board.cpu.foldl (place s 11 0x4000) (Array.replicate 24 0)
  let ppu := s.board.ppu.foldl (place s 10 0) (Array.replicate 16 0)
  let names := if s.pins.arcade then Syntax.fourPages else s.board.names
  let ppu := (names ++ s.board.upper).zipIdx.foldl (init := ppu) fun map (source, i) ↦
    map.set! (8 + i) (slotOf s 10 0 source)
  { s with cpuMap := cpu, ppuMap := ppu }

/-! ## Actions -/

private def store (s : State) (i : Nat) (v : UInt32) : State × Bool :=
  let moved := s.mapped.testBit i && s.regs[i]! != v
  ({ s with regs := s.regs.set! i v }, moved)

private def pokeChip (s : State) (m : Memory) (offset : Nat) (v : UInt8) : State :=
  let put := fun (chip : ByteArray) ↦
    if chip.isEmpty then chip else chip.set! (offset % chip.size) v
  match m with
  | .prg => { s with prg := put s.prg }
  | .work => { s with wram := put s.wram }
  | .chr => if s.chrRom.isEmpty then { s with chrRam := put s.chrRam }
            else { s with chrRom := put s.chrRom }
  | .chrRam => { s with chrRam := put s.chrRam }
  | .names => { s with ciram := put s.ciram }
  | .inner => { s with inner := put s.inner }
  | .disk => { s with disk := put s.disk }

/-- Run actions in order. Say whether a register behind a window changed. -/
def run (x : Access) (s : State) : List Action → State × Bool
  | [] => (s, false)
  | .when c yes no :: rest =>
    let (s, a) := if eval s x c != 0 then run x s yes else run x s no
    let (s, b) := run x s rest
    (s, a || b)
  | .set i e :: rest =>
    let (s, a) := store s i (eval s x e)
    let (s, b) := run x s rest
    (s, a || b)
  | .setAt base i count e :: rest =>
    let (s, a) := store s (base + (eval s x i).toNat % count) (eval s x e)
    let (s, b) := run x s rest
    (s, a || b)
  | .poke m offset value :: rest =>
    run x (pokeChip s m (eval s x offset).toNat (eval s x value).toUInt8) rest
  | .fill m offset count value :: rest =>
    let first := eval s x offset
    let v := (eval s x value).toUInt8
    let put := fun s i ↦ pokeChip s m (first + i.toUInt32).toNat v
    run x ((List.range (eval s x count).toNat).foldl put s) rest
  | .send p port value :: rest =>
    run x { s with parts := s.parts.send p (eval s x port) (eval s x value) } rest

/-- Run actions, then move the windows if they have to. -/
@[inline] def act (s : State) (x : Access) (actions : List Action) : State :=
  if actions.isEmpty then s else
  let (s, moved) := run x s actions
  if moved then remap s else s

/-! ## What the CPU sees -/

/-- The chip behind a CPU address, or the open bus. -/
@[inline] def windowRead (s : State) (addr : Nat) (openBus : UInt8) : UInt8 :=
  if addr < 0x4020 then openBus else
  let slot := s.cpuMap[(addr - 0x4000) >>> 11]!
  let i := Slot.offset slot + (addr &&& 0x7ff)
  match (Slot.code slot).toNat with
  | 0 => openBus
  | 1 => at_ s.prg i
  | 2 => at_ s.wram i
  | 3 => at_ s.chrRom i
  | 4 => at_ s.chrRam i
  | 5 => at_ s.ciram i
  | 6 => at_ s.inner i
  | _ => at_ s.disk i

private def writeSlot (s : State) (slot : Slot) (low : Nat) (v : UInt8) : State :=
  if !Slot.writable slot then s else
  let i := Slot.offset slot + low
  match (Slot.code slot).toNat with
  | 1 => { s with prg := s.prg.set! (if i < s.prg.size then i else i % s.prg.size) v }
  | 2 => { s with wram := s.wram.set! (if i < s.wram.size then i else i % s.wram.size) v }
  | 3 => { s with chrRom := s.chrRom.set! (if i < s.chrRom.size then i else i % s.chrRom.size) v }
  | 4 => { s with chrRam := s.chrRam.set! (if i < s.chrRam.size then i else i % s.chrRam.size) v }
  | 5 => { s with ciram := s.ciram.set! (if i < s.ciram.size then i else i % s.ciram.size) v }
  | 6 => { s with inner := s.inner.set! (if i < s.inner.size then i else i % s.inner.size) v }
  | _ => s

private def reply (s : State) (x : Access) : List Reply → Option (UInt8 × List Action)
  | [] => none
  | a :: rest =>
    if eval s x a.condition != 0 then some ((eval s x a.value).toUInt8, a.actions)
    else reply s x rest

/-- A CPU read from $4020 up, and what it does to the mapper chip. -/
def cpuFetch (s : State) (addr : Nat) (openBus : UInt8) (cycle : UInt32 := 0) :
    UInt8 × State :=
  let mapped := windowRead s addr openBus
  if s.board.read.isEmpty || addr < 0x4020 then (mapped, s) else
  let x := { addr := addr.toUInt32, cycle, mapped := mapped.toUInt32, openBus := openBus.toUInt32 }
  match reply s x s.board.read with
  | none => (mapped, s)
  | some (value, actions) => (value, act s x actions)

/-- A CPU write. The chips and the mapper see the same byte. -/
def cpuWrite (s : State) (addr : Nat) (value : UInt8) (cycle : UInt32 := 0) : State :=
  if addr < s.board.writesFrom && addr < 0x4020 || addr > 0xffff then s else
  let value := if s.board.conflicts && addr >= 0x8000 then value &&& windowRead s addr 0xff
    else value
  let slot : Slot := if addr < 0x4020 then 0 else s.cpuMap[(addr - 0x4000) >>> 11]!
  let s := writeSlot s slot (addr &&& 0x7ff) value
  if addr < s.board.writesFrom then s else
  act s { addr := addr.toUInt32, data := value.toUInt32, cycle } s.board.write

/-! ## What the PPU sees -/

@[inline] private def ppuSlot (s : State) (a : Nat) : Slot :=
  s.ppuMap[if a < 0x3000 || !s.board.upper.isEmpty then a >>> 10 else (a >>> 10) - 4]!

private def ppuWindow (s : State) (a : Nat) : UInt8 :=
  let slot := ppuSlot s a
  let i := Slot.offset slot + (a &&& 0x3ff)
  match (Slot.code slot).toNat with
  -- The low address byte stays on the multiplexed bus.
  | 0 => a.toUInt8
  | 1 => at_ s.prg i
  | 2 => at_ s.wram i
  | 3 => at_ s.chrRom i
  | 4 => at_ s.chrRam i
  | 5 => at_ s.ciram i
  | 6 => at_ s.inner i
  | _ => at_ s.disk i

/-- Inspect the current mapping without asserting the read strobe. -/
def ppuRead (s : State) (addr : Nat) : UInt8 :=
  let a := addr &&& 0x3fff
  if a >= 0x3f00 then 0 else
  let byte := ppuWindow s a
  if !s.supplies then byte else
  match reply s { addr := a.toUInt32, mapped := byte.toUInt32 } s.board.supply with
  | none => byte
  | some (value, _) => value

/-- Complete a PPU read. The triggering byte comes from the old bank.
Only the next transfer sees a new selection. -/
@[inline] def ppuFetch (s : State) (addr : Nat) : UInt8 × State :=
  let byte := ppuRead s addr
  (byte, if !s.fetches then s else
    act s { addr := (addr &&& 0x3fff).toUInt32, data := byte.toUInt32 } s.board.fetched)

def ppuWrite (s : State) (addr : Nat) (v : UInt8) : State :=
  let a := addr &&& 0x3fff
  if a >= 0x3f00 then s else
  let s := writeSlot s (ppuSlot s a) (a &&& 0x3ff) v
  act s { addr := a.toUInt32, data := v.toUInt32 } s.board.stored

private def observeWatched (s : State) (addr : Nat) (dot : Nat) : State :=
  let s := if s.counts then
      { s with parts := { s.parts with a12 := s.parts.a12.observe addr dot } } else s
  if !s.presents then s else
  let addr := (addr &&& 0x3fff).toUInt32
  if addr == s.before then s else
  { act s { addr, cycle := dot.toUInt32 } s.board.presented with before := addr }

/-- Present an address on the PPU bus at a dot, whether or not a transfer follows. -/
@[inline] def observe (s : State) (addr : Nat) (dot : Nat) : State :=
  if !s.counts && !s.presents then s else observeWatched s addr dot

/-! ## Time -/

private def tickWatched (s : State) (addr : Nat) : State :=
  let s := act s { addr := addr.toUInt32 } s.board.addressed
  let s := act s {} s.board.tick
  { s with parts := s.parts.tick s.board.parts }

/-- Advance the mapper chip by one CPU cycle, which has this address on the bus. -/
@[inline] def tick (s : State) (addr : Nat := 0) : State :=
  if s.ticks then tickWatched s addr else s

def irq (s : State) : Bool :=
  s.parts.a12.pending || (match s.board.irq with
    | .const n => n != 0
    | e => eval s {} e != 0)

def softReset (s : State) : State := act s {} s.board.reset

/-- Put a side of the disk in the drive, counted from 1, or none. -/
def insertSide (s : State) (side : Nat) : State := act s { data := side.toUInt32 } s.board.insert

/-- Send one byte from a keyboard on the cartridge. -/
def typeKey (s : State) (code : UInt8) : State := act s { data := code.toUInt32 } s.board.typed

/-! ## Registers behind windows -/

/-- The registers that an expression reads. -/
def exprRegs : Expr → Nat
  | .reg i => 1 <<< i
  | .regAt base i count => (((1 <<< count) - 1) <<< base) ||| exprRegs i
  | .peek _ e | .ask _ e => exprRegs e
  | .bin _ a b => exprRegs a ||| exprRegs b
  | .pick c a b => exprRegs c ||| exprRegs a ||| exprRegs b
  | _ => 0

private def sourceRegs : Source → Nat
  | .bank _ n writable => exprRegs n ||| exprRegs writable
  | .nothing => 0
  | .pick c a b => exprRegs c ||| sourceRegs a ||| sourceRegs b

/-- The registers that the PPU's map depends on. -/
def videoRegs (b : Board) : Nat :=
  let sources := b.ppu.map (·.source) ++ b.names ++ b.upper
  sources.foldl (fun bits source ↦ bits ||| sourceRegs source) 0

/-- The registers that the CPU's map depends on. -/
def cpuRegs (b : Board) : Nat :=
  b.cpu.foldl (fun bits w ↦ bits ||| sourceRegs w.source) 0

/-- The registers that either map depends on. -/
def windowRegs (b : Board) : Nat := cpuRegs b ||| videoRegs b

private def shows (m : Memory) : Source → Bool
  | .bank n .. => n == m
  | .nothing => false
  | .pick _ a b => shows m a || shows m b

/-- Some window can only show pattern memory. A few boards use the console's name tables as
patterns, and a OneBus cartridge keeps its patterns in the program ROM. -/
def needsPatterns (b : Board) : Bool :=
  b.ppu.any fun w ↦ (shows .chr w.source || shows .chrRam w.source) && !shows .prg w.source

/-- No board uses more registers. -/
def registerCount : Nat := 64

/-- Plug a board into the console. Registers start at zero and the board's own
power-on actions follow. -/
def powerOn (s : State) : State :=
  let b := s.board
  let s := { s with
    regs := Array.replicate registerCount 0, mapped := windowRegs b
    counts := b.parts.contains .a12Counter, presents := !b.presented.isEmpty
    fetches := !b.fetched.isEmpty, supplies := !b.supply.isEmpty
    ticks := !b.tick.isEmpty || !b.addressed.isEmpty || b.parts.any (· != .a12Counter)
    parts := s.parts.install b.parts s.disk }
  remap (run {} s s.board.power).1

end State
end Lemurs.NES.Boards
