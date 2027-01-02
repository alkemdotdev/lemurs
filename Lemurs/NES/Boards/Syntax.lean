import Lemurs.NES.Startup

/-!
# How to describe a cartridge board

A board answers the CPU and the picture processor (PPU). Describe it once with
the types below. Lean runs the description, and `nes-codegen` turns the same
description into Rust. The reference for each board is its page on
https://www.nesdev.org/wiki/Mapper.

A board has numbered registers of 32 bits. An access runs a list of actions that
set them. Windows say which bank of which chip answers at each address, as a
function of the registers. Parts such as the MMC3 interrupt counter, a serial
EEPROM or a sound chip have their own models in `Parts/`.
-/
namespace Lemurs.NES.Boards

/-- The memory chips that a board can map. -/
inductive Memory where
  | prg
  /-- RAM for the CPU, volatile and battery-backed chips together. -/
  | work
  /-- The pattern ROM, or the pattern RAM of a board without one. -/
  | chr
  /-- The pattern RAM of a board that may also have a ROM. -/
  | chrRam
  /-- The console's 2 KiB of name tables. Four-screen boards add 2 KiB. -/
  | names
  /-- RAM inside the mapper chip. -/
  | inner
  /-- The sides of a Famicom Disk System disk, one after another, or the extra
  ROM of an NES 2.0 image. -/
  | disk
  deriving BEq, DecidableEq, Repr, Inhabited

/-- A device with its own model. `send` writes one of its ports, `ask` reads one. -/
inductive Part where
  | a12Counter | eeprom | mmc5Sound | vrc6Sound | vrc7Sound | namco163Sound | sunsoft5BSound
  | fdsSound | pic16c54
  deriving BEq, DecidableEq, Repr, Inhabited

/-- Wires that the image header fixes. -/
inductive Pin where
  /-- Header bit 0, which places the name tables side by side. -/
  | vertical
  | fourScreen | battery
  /-- The board has a pattern ROM. -/
  | chrRom
  /-- The image has 512 bytes of code next to its chips. -/
  | trainer
  /-- Switches or solder pads, zero by default. -/
  | switches
  deriving BEq, DecidableEq, Repr, Inhabited

inductive Op where
  | and | or | xor | add | sub | mul | mod | shl | shr | eq | lt
  deriving BEq, DecidableEq, Repr, Inhabited

/-- A 32-bit value. Arithmetic wraps. A comparison gives 0 or 1. -/
inductive Expr where
  | const (n : UInt32)
  | reg (i : Nat)
  /-- Register `base + i % count`. -/
  | regAt (base : Nat) (i : Expr) (count : Nat)
  /-- The address of the current access. -/
  | addr
  /-- The byte that the CPU writes, after a bus conflict. -/
  | data
  /-- The CPU cycle of the current access, modulo 2³². -/
  | cycle
  /-- The PPU address before the current one. -/
  | before
  /-- The byte that the windows put on the bus for this read. -/
  | mapped
  /-- The last byte on the CPU bus. -/
  | openBus
  | pin (p : Pin)
  /-- How many banks of `2 ^ shift` bytes a chip has, at least one. -/
  | banks (m : Memory) (shift : Nat)
  /-- One byte of a chip, modulo its size. -/
  | peek (m : Memory) (offset : Expr)
  | ask (p : Part) (port : Expr)
  | bin (op : Op) (a b : Expr)
  | pick (c a b : Expr)
  deriving BEq, Repr, Inhabited

namespace Expr
instance (n : Nat) : OfNat Expr n := ⟨.const (UInt32.ofNat n)⟩
instance : Coe Nat Expr := ⟨fun n ↦ .const (UInt32.ofNat n)⟩
instance : HAnd Expr Expr Expr := ⟨.bin .and⟩
instance : HOr Expr Expr Expr := ⟨.bin .or⟩
instance : HXor Expr Expr Expr := ⟨.bin .xor⟩
instance : HAdd Expr Expr Expr := ⟨.bin .add⟩
instance : HSub Expr Expr Expr := ⟨.bin .sub⟩
instance : HMul Expr Expr Expr := ⟨.bin .mul⟩
instance : HMod Expr Expr Expr := ⟨.bin .mod⟩
instance : HShiftLeft Expr Expr Expr := ⟨.bin .shl⟩
instance : HShiftRight Expr Expr Expr := ⟨.bin .shr⟩
instance : HShiftLeft Expr Nat Expr := ⟨fun a n ↦ .bin .shl a (n : Expr)⟩
instance : HShiftRight Expr Nat Expr := ⟨fun a n ↦ .bin .shr a (n : Expr)⟩

def is (a b : Expr) : Expr := .bin .eq a b
def lessThan (a b : Expr) : Expr := .bin .lt a b
/-- True if `a` is zero. -/
def not (a : Expr) : Expr := a.is 0
def isNot (a b : Expr) : Expr := (a.is b).not
def atLeast (a b : Expr) : Expr := (a.lessThan b).not
/-- Both conditions, each of them 0 or 1. -/
def both (a b : Expr) : Expr := .bin .and a b
def either (a b : Expr) : Expr := .bin .or a b
def bit (a : Expr) (n : Nat) : Expr := .bin .and (if n == 0 then a else .bin .shr a (n : Expr)) 1
/-- `count` bits from bit `first` up. -/
def bits (a : Expr) (first count : Nat) : Expr :=
  .bin .and (if first == 0 then a else .bin .shr a (first : Expr)) ((1 <<< count - 1 : Nat) : Expr)
/-- Build a number from single bits of `a`, most significant first. -/
def wires (a : Expr) (order : List Nat) : Expr :=
  let n := order.length
  let parts := order.zipIdx.map fun (from_, i) ↦
    let to := n - 1 - i
    if to == 0 then a.bit from_ else .bin .shl (a.bit from_) (to : Expr)
  match parts with
  | [] => 0
  | first :: rest => rest.foldl (.bin .or) first
/-- Replace `count` bits of `a` from bit `first` up with the low bits of `b`. -/
def withBits (a : Expr) (first count : Nat) (b : Expr) : Expr :=
  let mask := (1 <<< count - 1 : Nat)
  let kept := UInt32.ofNat (0xffffffff - (mask <<< first))
  .bin .or (.bin .and a (.const kept))
    (if first == 0 then .bin .and b (mask : Expr)
     else .bin .shl (.bin .and b (mask : Expr)) (first : Expr))
/-- The address of this access lies between two others, both included. -/
def addrIn (first last : Nat) : Expr :=
  (Expr.addr.atLeast (first : Expr)).both (Expr.addr.lessThan ((last + 1 : Nat) : Expr))
end Expr

/-- What answers in a window. -/
inductive Source where
  /-- Bank `n` of a chip, counted in windows. A ROM ignores writes. -/
  | bank (m : Memory) (n : Expr) (writable : Expr := 1)
  /-- No chip answers. The CPU then reads the last byte on its bus. -/
  | nothing
  | pick (c : Expr) (a b : Source)
  deriving BEq, Repr, Inhabited

/-- `2 ^ shift` bytes of the address space, from `start` up. The CPU's map has
steps of 2 KiB and the PPU's has steps of 1 KiB. Later windows replace earlier
ones. -/
structure Window where
  start : Nat
  shift : Nat
  source : Source
  deriving BEq, Repr, Inhabited

inductive Action where
  | set (i : Nat) (e : Expr)
  /-- Set register `base + i % count`. -/
  | setAt (base : Nat) (i : Expr) (count : Nat) (e : Expr)
  /-- Write one byte of a chip, modulo its size. -/
  | poke (m : Memory) (offset value : Expr)
  /-- Write `count` bytes of a chip, such as an erased flash sector. -/
  | fill (m : Memory) (offset count value : Expr)
  | send (p : Part) (port value : Expr)
  | when (c : Expr) (yes no : List Action)
  deriving Repr, Inhabited

/-- A register that the CPU can read. The first reply whose condition holds
answers instead of the windows. Its actions run after the read. -/
structure Reply where
  condition : Expr
  value : Expr
  actions : List Action := []
  deriving Repr, Inhabited

/-- What a description rests on. A match with one emulator is a good guess and no more. -/
inductive Evidence where
  /-- The linked page, or somebody who traced the board, names the registers. -/
  | page
  /-- The program of a cartridge shows them, because the page does not. -/
  | program
  /-- Two or more emulators agree, and no document names the registers. -/
  | emulators
  | oneEmulator
  deriving BEq, DecidableEq, Repr, Inhabited

structure Board where
  name : String
  /-- The page that describes the board. -/
  source : String
  evidence : Evidence := .page
  /-- Windows from $4800 to $FFFF. -/
  cpu : List Window
  /-- Windows from $0000 to $1FFF. -/
  ppu : List Window := [⟨0, 13, .bank .chr 0⟩]
  /-- The name tables at $2000, $2400, $2800 and $2C00. -/
  names : List Source
  /-- What answers from $3000 to $3EFF, or the name tables again if empty. -/
  upper : List Source := []
  /-- Run once at power-on, with every register at zero. -/
  power : List Action := []
  /-- Run when the player presses reset. -/
  reset : List Action := []
  /-- Run on a CPU write at or above `writesFrom`, after the chips saw it. From 0 the
  board also sees writes to the console's RAM, which ends the event-driven engine's fast path.
  From an address between $2008 and $201F the board owns the registers up to $201F, as on
  an enhanced console, and the PPU does not see those writes. -/
  write : List Action := []
  writesFrom : Nat := 0x4020
  /-- A ROM at the same address also drives the bus, and low bits win. -/
  conflicts : Bool := false
  read : List Reply := []
  /-- Run once on every CPU cycle. Use only registers and `peek` and `poke` of the
  disk here. The interrupt pin may not depend on a byte that the clock wrote. -/
  tick : List Action := []
  /-- Run once on every CPU cycle before `tick`, with the address that the CPU or a DMA unit
  puts on the bus. The chips then run in step, which ends the event-driven engine's fast path. -/
  addressed : List Action := []
  /-- Run when the player changes the disk. `data` is the side from 1, or 0 for an
  empty drive. -/
  insert : List Action := []
  /-- Run when a key moves on a keyboard that is plugged into the cartridge itself. `data` is
  the byte that the keyboard sends. -/
  typed : List Action := []
  /-- The interrupt pin of these registers. Parts drive it too. -/
  irq : Expr := 0
  /-- Run after the PPU has read a byte. The next read sees the change. -/
  fetched : List Action := []
  /-- Run after the PPU has written a byte, whether or not a chip took it. -/
  stored : List Action := []
  /-- Bytes that the mapper chip puts on the PPU bus instead of a window's. -/
  supply : List Reply := []
  /-- Run whenever the PPU puts a new address on its pins. -/
  presented : List Action := []
  parts : List Part := []
  /-- The RAM inside the mapper chip, in bytes. -/
  innerBytes : Nat := 0
  /-- Work RAM of an old iNES image that does not name a size, in bytes. -/
  legacyWork : Nat := 8192
  /-- Whether the real board had that RAM even if the image does not ask for it. -/
  alwaysWork : Bool := false
  /-- Pattern RAM of an old iNES image, in bytes. Without a pattern ROM it has at least
  8 KiB. -/
  legacyChrRam : Nat := 0
  /-- The board reads the extra ROM of an NES 2.0 image, such as recorded speech. -/
  extraRom : Bool := false
  /-- That ROM only holds recorded speech. An image may announce it and leave it out. -/
  speechRom : Bool := false
  /-- The board does not work without that ROM, such as the program of a microcontroller. -/
  needsExtraRom : Bool := false
  /-- Pattern RAM of an old iNES image without a pattern ROM, in bytes. -/
  legacyPatterns : Nat := 8192
  /-- Pattern RAM that the real board has, in bytes, even if the image counts less. -/
  alwaysPatterns : Nat := 0
  /-- The image fills RAM, as on a copier. The windows then decide about writes to
  the program and the patterns. -/
  soft : Bool := false
  /-- Where the loader puts a trainer. What lies below $6000 goes to `inner`, which
  then answers from $5000. -/
  trainerAt : Nat := 0x7000
  /-- Name the console if the board only came in cartridges for one of them, such as
  `some .famicom` for a board with 60 pins. Otherwise the region decides. -/
  startup : Option Startup := none
  deriving Repr, Inhabited

/-- The header numbers that select a board. -/
structure Entry where
  mapper : Nat
  submappers : List Nat := [0]
  board : Board
  deriving Repr, Inhabited

/-! ## Short names for descriptions -/
namespace Syntax
def r (i : Nat) : Expr := .reg i
def addr : Expr := .addr
def data : Expr := .data
def set (i : Nat) (e : Expr) : Action := .set i e
def when (c : Expr) (yes : List Action) (no : List Action := []) : Action := .when c yes no

/-- Run the actions next to the value that `e` has, or `other`. -/
def cases (e : Expr) (arms : List (Nat × List Action)) (other : List Action := []) : List Action :=
  arms.foldr (fun (n, acts) rest ↦ [.when (e.is (n : Expr)) acts rest]) other

/-- Actions for any write to $8000 and above. -/
def onRom (acts : List Action) : List Action := [.when (Expr.addr.atLeast 0x8000) acts []]

/-- Clear some registers. -/
def clear (ids : List Nat) : List Action := ids.map (.set · 0)

/-! No cartridge pin carries the reset signal. The clock line M2 stops while the button is
held, though, and a diode, a resistor and a capacitor turn that into a reset for the latches.
The wiki found this circuit in "almost any" multicart. It also gives a latch its first value.
So a board whose games only start from bank 0 returns there on a reset, unless its page says
otherwise. https://www.nesdev.org/wiki/Implementing_Mappers_In_Hardware -/

/-- The page of a mapper number from 256 up. -/
def wiki (mapper : Nat) : String := s!"https://www.nesdev.org/wiki/NES_2.0_Mapper_{mapper}"

/-- The access goes to $6000 to $7FFF. -/
def inWork : Expr := (addr >>> 13).is 3

/-- Entry `i` of a table. The last entry also answers for larger numbers. -/
def select (i : Expr) (table : List Expr) : Expr :=
  table.zipIdx.dropLast.foldr (fun (x, n) rest ↦ .pick (i.is (n : Expr)) x rest) (table.getLastD 0)

/-- Entry `i` of a table of eight numbers below 16. -/
def lookup (digits : List Nat) (i : Expr) : Expr :=
  let packed := digits.zipIdx.foldl (fun sum (d, at_) ↦ sum + d <<< (4 * at_)) 0
  ((packed : Expr) >>> ((i &&& 7) * 4)) &&& 0xf

/-- A bank of program ROM. -/
def prg (start shift : Nat) (bank : Expr) : Window := ⟨start, shift, .bank .prg bank⟩
/-- The last bank of this size, or the one `back` before it. -/
def lastPrg (shift : Nat) (back : Nat := 0) : Expr := .banks .prg shift - ((back + 1 : Nat) : Expr)
def chr (start shift : Nat) (bank : Expr) : Window := ⟨start, shift, .bank .chr bank⟩
/-- 8 KiB of work RAM at $6000 that nothing protects. -/
def workRam (bank : Expr := 0) : Window := ⟨0x6000, 13, .bank .work bank⟩

/-- Four program windows of 8 KiB from $8000. The ROM stays silent while `closed` is 1. -/
def prgSlots (bank : Nat → Expr) (closed : Expr := 0) : List Window :=
  (List.range 4).map fun i ↦ ⟨0x8000 + 0x2000 * i, 13,
    if closed == 0 then .bank .prg (bank i) else .pick closed .nothing (.bank .prg (bank i))⟩
/-- Eight pattern windows of 1 KiB, or 8 KiB of RAM while `ram` is 1. -/
def chrSlots (bank : Nat → Expr) (ram : Expr := 0) : List Window :=
  (List.range 8).map fun i ↦ ⟨0x400 * i, 10,
    if ram == 0 then .bank .chr (bank i) else .pick ram (.bank .chrRam i) (.bank .chr (bank i))⟩

/-- The layout that many chips share. Four windows of 8 KiB show `a`, `b`, `c` and `last`, and
`a` and `c` trade places while `swapped` is 1. -/
def swapSlots (swapped a b c last : Expr) (slot : Nat) : Expr :=
  match slot with
  | 0 => .pick swapped c a
  | 1 => b
  | 2 => .pick swapped a c
  | _ => last

/-- The low `bits` lines of a bank come from the inner chip, the rest from the outer bank. -/
def within (bits : Nat) (inner outer : Expr) : Expr := inner.bits 0 bits ||| outer <<< bits

/-- The 16 KiB bank in the lower half (0) or the upper half (1) of the ROM space. Both show
`bank`, as on NROM-128. While `wide` is 1, CPU A14 replaces its low line, as on NROM-256.
While `fixed` is 1, the upper half shows the last bank of the same 128 KiB, as on UNROM. -/
def halfBank (bank wide : Expr) (half : Nat) (fixed : Expr := 0) : Expr :=
  if half == 0 then .pick wide (bank &&& 0xfffe) bank else
  let own : Expr := .pick wide (bank ||| 1) bank
  if fixed == 0 then own else .pick fixed (bank ||| 7) own
/-- Two windows of 16 KiB with the banks of `halfBank`. -/
def halves (bank wide : Expr) (fixed : Expr := 0) : List Window :=
  [prg 0x8000 14 (halfBank bank wide 0 fixed), prg 0xc000 14 (halfBank bank wide 1 fixed)]
/-- The same banks seen through one of four windows of 8 KiB. -/
def quarterBank (bank wide : Expr) (slot : Nat) : Expr :=
  halfBank bank wide (slot / 2) <<< 1 ||| (slot % 2 : Nat)

/-- The low address lines of the ROM while solder pads drive the first `lines` of them. A menu
reads some of its bytes this way to tell the variants of a cartridge apart. -/
def padLines (lines : Nat) : Expr :=
  let pads := 1 <<< lines - 1
  (addr &&& (0x3fff - pads : Nat)) ||| (.pin .switches &&& (pads : Nat))
/-- The place in the program ROM behind an address from $8000 up. That space shows two `banks` of
16 KiB or four of 8 KiB, and `low` drives the lines inside them. -/
def romPlace (banks : List Expr) (low : Expr := addr) : Expr :=
  let upper := fun (line i : Nat) ↦ Expr.pick (addr.bit line) (banks.getD (i + 1) 0) (banks.getD i 0)
  if banks.length == 2 then upper 14 0 <<< 14 ||| (low &&& 0x3fff)
  else Expr.pick (addr.bit 14) (upper 13 2) (upper 13 0) <<< 13 ||| (low &&& 0x1fff)
/-- While `on` is 1, the ROM answers with `low` in place of the CPU's low address lines. -/
def rewired (on : Expr) (banks : List Expr) (low : Expr) : Reply where
  condition := on.both (addr.atLeast 0x8000)
  value := .peek .prg (romPlace banks low)

def page (n : Expr) : Source := .bank .names n
def sideBySide : List Source := [page 0, page 1, page 0, page 1]
def stacked : List Source := [page 0, page 0, page 1, page 1]
def single (n : Expr) : List Source := List.replicate 4 (page n)
def fourPages : List Source := [page 0, page 1, page 2, page 3]
def pickNames (c : Expr) (a b : List Source) : List Source := List.zipWith (Source.pick c) a b
/-- The board's wires arrange the name tables. -/
def wiredNames : List Source :=
  pickNames (.pin .fourScreen) fourPages (pickNames (.pin .vertical) sideBySide stacked)
/-- Keep four screens if the board has the RAM for them. -/
def unlessFour (names : List Source) : List Source := pickNames (.pin .fourScreen) fourPages names
/-- 1 shows the tables side by side (vertical mirroring), 0 stacks them. -/
def switchedNames (vertical : Expr) : List Source :=
  unlessFour (pickNames vertical sideBySide stacked)
/-- 1 stacks the tables (horizontal mirroring), 0 shows them side by side. -/
def stackedIf (c : Expr) : List Source := switchedNames c.not
/-- Two bits choose one of four arrangements. -/
def fourWays (mode : Expr) (a b c d : List Source) : List Source :=
  pickNames (mode.bit 1) (pickNames (mode.bit 0) d c) (pickNames (mode.bit 0) b a)
/-- The usual order of a two-bit field: side by side, stacked, page 0 and page 1. -/
def arranged (mode : Expr) : List Source :=
  pickNames (mode.bit 1) (single (mode.bit 0)) (pickNames (mode.bit 0) stacked sideBySide)
end Syntax

end Lemurs.NES.Boards
