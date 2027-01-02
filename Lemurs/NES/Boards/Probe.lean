import Lemurs.NES.Cartridge

/-!
# Ask a board where its windows point

Tests plug a blank image into the console, write to some registers and compare
the chip and the bank behind an address with the documentation.
-/
namespace Lemurs.NES.Boards.Probe

/-- Chip sizes in KiB. Each byte holds the number of its 1 KiB bank. -/
structure Image where
  prg : Nat := 256
  chr : Nat := 128
  chrRam : Nat := 0
  work : Nat := 8
  vertical : Bool := false
  fourScreen : Bool := false
  battery : Bool := false
  switches : UInt32 := 0

private def tagged (kib : Nat) : ByteArray :=
  (List.range kib).foldl (fun chip i ↦ chip ++ ⟨Array.replicate 1024 i.toUInt8⟩) .empty

/-- Power on the board with these header numbers. -/
def plug (mapper : Nat) (submapper : Nat := 0) (image : Image := {}) : State :=
  let board := (Boards.find mapper submapper).getD default
  State.powerOn {
    board, prg := tagged image.prg, chrRom := tagged image.chr
    chrRam := tagged image.chrRam, wram := tagged image.work
    ciram := tagged (if image.fourScreen then 4 else 2)
    inner := ⟨Array.replicate board.innerBytes 0⟩
    pins := { vertical := image.vertical, fourScreen := image.fourScreen
              battery := image.battery, switches := image.switches } }

/-- Write each value to its address, one CPU cycle in eight. -/
def writes (s : State) (accesses : List (Nat × UInt8)) : State :=
  (accesses.zipIdx).foldl (fun s ((addr, v), i) ↦ s.cpuWrite addr v (8 * i + 8).toUInt32) s

private def place (slot : Slot) (low : Nat) : Option (Memory × Nat) :=
  let chip := [Memory.prg, .work, .chr, .chrRam, .names, .inner, .disk].find? (·.code == slot.code)
  chip.map (·, (slot.offset + low) / 1024)

/-- The chip and its 1 KiB bank behind a CPU address, or `none` on the open bus. -/
def cpuAt (s : State) (addr : Nat) : Option (Memory × Nat) :=
  place s.cpuMap[(addr - 0x4000) >>> 11]! (addr &&& 0x7ff)

/-- The chip and its 1 KiB bank behind a PPU address. -/
def ppuAt (s : State) (addr : Nat) : Option (Memory × Nat) :=
  place s.ppuMap[addr >>> 10]! (addr &&& 0x3ff)

/-- Program banks of `size` KiB at $8000, $A000, $C000 and $E000. -/
def prgBanks (s : State) (size : Nat := 8) : List Nat :=
  [0x8000, 0xa000, 0xc000, 0xe000].map fun a ↦
    match cpuAt s a with | some (.prg, kib) => kib / size | _ => 999

/-- Pattern banks of 1 KiB at $0000, $0400, … $1C00. -/
def chrBanks (s : State) : List Nat :=
  (List.range 8).map fun i ↦
    match ppuAt s (0x400 * i) with | some (_, kib) => kib | _ => 999

/-- The pages behind the four name tables. -/
def namePages (s : State) : List Nat :=
  (List.range 4).map fun i ↦
    match ppuAt s (0x2000 + 0x400 * i) with | some (.names, kib) => kib | _ => 999

/-- CPU cycles until the interrupt pin is high, or `none` within `limit`. -/
def cyclesToIrq (s : State) (limit : Nat := 40000) : Option Nat := Id.run do
  let mut s := s
  for i in [:limit] do
    if s.irq then return some i
    s := s.tick
  return none

/-- Raise A12 once after it was low for long enough. -/
def a12Rise (s : State) (dot : Nat) : State :=
  (s.observe 0x0000 dot).observe 0x1000 (dot + 12)

-- The MMC3 as an example. Bank registers 6 and 0, then both layout bits.
#guard prgBanks (writes (plug 4) [(0x8000, 6), (0x8001, 5)]) == [5, 1, 30, 31]
#guard prgBanks (writes (plug 4) [(0x8000, 0x46), (0x8001, 5)]) == [30, 1, 5, 31]
#guard chrBanks (writes (plug 4) [(0x8000, 0x80), (0x8001, 9)]) == [4, 5, 6, 7, 8, 9, 2, 3]
#guard namePages (writes (plug 4) [(0xa000, 1)]) == [0, 0, 1, 1]
#guard cpuAt (writes (plug 4) [(0xa001, 0)]) 0x6000 == none
#guard cpuAt (plug 4) 0x7c00 == some (.work, 7)

end Lemurs.NES.Boards.Probe
