import Lemurs.NES.Boards.Nintendo

/-!
# Konami VRC boards and their copies

`VRCIrq` is the interrupt unit of the VRC4, VRC6 and VRC7. `VRC24` holds the
registers and windows of the VRC2 and VRC4. Boards that copy these chips build
on both.
-/
namespace Lemurs.NES.Boards
open Syntax

/-! The interrupt unit counts CPU cycles, or lines of 113⅔ cycles. It uses five
registers from `first` up. They hold the latch, the control bits, the counter,
the prescaler and the interrupt pin. https://www.nesdev.org/wiki/VRC_IRQ -/
namespace VRCIrq
variable (first : Nat)

/-- The interrupt pin, for `Board.irq`. -/
def pending : Expr := r (first + 4)

def setLatch : List Action := [set first data]
/-- The VRC4 splits the latch over two addresses. -/
def setLatchLow : List Action := [set first ((r first).withBits 0 4 data)]
def setLatchHigh : List Action := [set first ((r first).withBits 4 4 data)]

/-- Clear the pin and restart the prescaler. Bit 1 starts the counter from the
latch, bit 0 waits for `acknowledge` and bit 2 counts cycles instead of lines. -/
def setControl : List Action :=
  [set (first + 4) 0, set (first + 1) (data &&& 7), set (first + 3) 341,
   when (data.bit 1) [set (first + 2) (r first)]]

/-- Clear the pin and copy control bit 0 to the enable bit. Some clones forget the copy. -/
def acknowledge (copies : Bool := true) : List Action :=
  set (first + 4) 0 ::
    if copies then [set (first + 1) ((r (first + 1)).withBits 1 1 (r (first + 1)))] else []

private def clock : List Action :=
  [when ((r (first + 2)).is 0xff) [set (first + 2) (r first), set (first + 4) 1]
    [set (first + 2) (r (first + 2) + 1)]]

/-- One CPU cycle. Lines last 114, 114 and 113 cycles in turn. -/
def tick : List Action :=
  let prescaler := r (first + 3)
  [when ((r (first + 1)).bit 1) [when ((r (first + 1)).bit 2) (clock first)
    [when (prescaler.lessThan 4) (set (first + 3) (prescaler + 338) :: clock first)
      [set (first + 3) (prescaler - 3)]]]]

end VRCIrq

/-- The CPU address lines on a chip's two register pins. Old headers give two
boards one number, and then either line drives the pin. -/
structure VRCPins where
  a0 : List Nat
  a1 : List Nat

/-- The register number from 0 to 3 that the two pins select. -/
def VRCPins.port (p : VRCPins) : Expr :=
  let any : List Nat → Expr := fun lines ↦ match lines.map addr.bit with
    | [] => 0
    | line :: rest => rest.foldl .either line
  any p.a0 ||| (any p.a1 <<< 1)

/-- 0 places the name tables side by side, 1 stacks them, 2 and 3 show one. -/
def vrcNames (mode : Expr) : List Source := unlessFour (arranged mode)

/-! The VRC2 is a VRC4 without interrupts, single screens and the swap mode.
Registers 0 and 1 hold the program banks, 2 the mirroring, 3 the RAM enable and
the swap mode, 4 to 11 the pattern banks, 12 to 16 the interrupt unit and 17 the
output pin of the VRC2. Copies use the registers from 18 up. A board with several
chips moves the first 17 registers up to `first`. -/
namespace VRC24

def chrBank (slot : Nat) (first : Nat := 0) : Expr := r (first + 4 + slot)

/-- The program bank in one of the four 8 KiB windows. -/
def prgBank (slot : Nat) (first : Nat := 0) : Expr :=
  swapSlots ((r (first + 3)).bit 1) (r first) (r (first + 1)) (lastPrg 13 1) (lastPrg 13) slot
/-- The same number on the chip's five program lines. The fixed banks set them, whatever the size
of the ROM, so that an outer bank can replace the high ones. -/
def prgLines (slot : Nat) (first : Nat := 0) : Expr :=
  swapSlots ((r (first + 3)).bit 1) (r first) (r (first + 1)) 0x1e 0x1f slot
def prgWindows : List Window := prgSlots fun i ↦ prgBank i

/-- The chip enables up to 4 KiB of RAM at $6000. Boards with 8 KiB decode it
themselves, and $9002 cannot disable it. -/
def workWindows : List Window :=
  let large := (Expr.banks .work 12).atLeast 2
  [⟨0x6000, 12, .pick (large.either ((r 3).bit 0)) (.bank .work 0) .nothing⟩,
   ⟨0x7000, 12, .pick large (.bank .work 1) .nothing⟩]

/-- $B000 to $EFFF set the low 4 bits of a pattern bank, or the `high` bits above. -/
private def setChr (port group : Expr) (high first : Nat) : List Action :=
  let slot := (group - 11) * 2 + port.bit 1
  let bank := Expr.regAt (first + 4) slot 8
  [.setAt (first + 4) slot 8
    (.pick (port.bit 0) (bank.withBits 4 high data) (bank.withBits 0 4 data))]

private def setPrg (group : Expr) (first : Nat) (names irq chr : List Action) : List Action :=
  onRom (cases group [(0x8, [set first (data &&& 0x1f)]), (0x9, names),
    (0xa, [set (first + 1) (data &&& 0x1f)]), (0xf, irq)] chr)

/-- The registers of the VRC2. `port` tells the four addresses of a group apart. -/
def write2 (port : Expr) (first : Nat := 0) : List Action :=
  let group := addr >>> 12
  setPrg group first [set (first + 2) (data.bit 0)] [] (setChr port group 4 first)

/-- The registers of the VRC4. `group` is the highest address digit that the chip sees, and
`copies` is the argument of `VRCIrq.acknowledge`. -/
def write4 (port : Expr) (first : Nat := 0) (group : Expr := addr >>> 12) (copies : Bool := true) :
    List Action :=
  let irq := first + 12
  setPrg group first
    (cases port [(0, [set (first + 2) (data &&& 3)]), (2, [set (first + 3) (data &&& 3)])])
    (cases port [(0, VRCIrq.setLatchLow irq), (1, VRCIrq.setLatchHigh irq),
      (2, VRCIrq.setControl irq)] (VRCIrq.acknowledge irq copies))
    (setChr port group 5 first)

/-- A board without RAM reads an input pin of the VRC2 on D0 at $6000. -/
def readPin (input : Expr) : List Reply :=
  [{ condition := (Expr.addrIn 0x6000 0x6fff).both ((Expr.banks .work 0).is 1)
     value := (.openBus &&& 0xfe) ||| input }]

def setPin : List Action := [when (Expr.addrIn 0x6000 0x6fff) [set 17 (data.bit 0)]]

end VRC24

/-- Two program banks, eight pattern banks and a one-bit latch. `wiredBack` joins
the latch to the input pin. Otherwise the input is grounded. `shift` drops low
bits of the pattern banks. -/
def vrc2 (pins : VRCPins) (wiredBack : Bool := false) (shift : Nat := 0) : Board where
  name := "VRC2"
  source := "https://www.nesdev.org/wiki/VRC2_and_VRC4"
  cpu := workRam :: VRC24.prgWindows
  ppu := (List.range 8).map fun i ↦
    chr (0x400 * i) 10 (if shift == 0 then VRC24.chrBank i else VRC24.chrBank i >>> shift)
  names := vrcNames (r 2)
  write := VRC24.write2 pins.port ++ if wiredBack then VRC24.setPin else []
  read := VRC24.readPin (if wiredBack then r 17 else 0)
  legacyWork := 0

/-- The VRC2's banks with 9 bits for patterns, a swap mode, single screens and
interrupts. -/
def vrc4 (pins : VRCPins) (copies : Bool := true) : Board where
  name := "VRC4"
  source := "https://www.nesdev.org/wiki/VRC2_and_VRC4"
  cpu := VRC24.workWindows ++ VRC24.prgWindows
  ppu := chrSlots fun i ↦ VRC24.chrBank i
  names := vrcNames (r 2)
  write := VRC24.write4 pins.port (copies := copies)
  tick := VRCIrq.tick 12
  irq := VRCIrq.pending 12

/-- A board from 256 up around a copy of one of these chips. `bank` and `tile` say what the ROMs
see in each window, and `work` is what answers at $6000. `extra` runs before the chip's own writes.
Reset clears register 18, which holds the outer bank. -/
def VRC24.clone (chip : Board) (mapper : Nat) (name : String) (bank tile : Nat → Expr)
    (extra : List Action := []) (work : List Window := [workRam]) : Board :=
  { chip with
    name, source := wiki mapper
    cpu := work ++ prgSlots bank
    ppu := chrSlots tile
    reset := clear [18]
    write := extra ++ chip.write
    read := [] }

/-- Submapper 0 of mappers 21, 23 and 25 answers to both wirings as a VRC4. Work
RAM stands in for the latch of the VRC2, and the latch answers without it. -/
def vrc4Either (pins : VRCPins) (latch : Bool) : Board :=
  let b := { vrc4 pins with name := "VRC2 or VRC4", alwaysWork := true }
  if latch then { b with write := b.write ++ VRC24.setPin, read := VRC24.readPin (r 17) } else b

/-- A VRC4 copy with 2 KiB of pattern RAM, which replaces ROM banks `first` and
`first + 1`. -/
def waixingVRC4 (first : Nat) (page : String) : Board :=
  { vrc4 ⟨[2], [3]⟩ with
    name := "Waixing VRC4 with pattern RAM"
    source := s!"https://www.nesdev.org/wiki/{page}"
    ppu := (List.range 8).map fun i ↦
      let bank := VRC24.chrBank i
      let shown := ((bank &&& 0x1fe).is first).both (r 18).not
      ⟨0x400 * i, 10, .pick shown (.bank .chrRam bank) (.bank .chr bank)⟩
    alwaysWork := true, legacyChrRam := 2048 }

/-- Mapper 253 also has the switch that the pages of mappers 195 and 544 describe.
A PPU write to bank $88 uncovers the ROM, and one to bank $C8 brings the RAM back.
The page of mapper 253 omits it, but one image compares the ROM below the RAM. -/
def waixing253 : Board :=
  { waixingVRC4 4 "INES_Mapper_253" with
    stored := [when (addr.lessThan 0x2000) (cases (.regAt 4 (addr >>> 10) 8 &&& 0xff)
      [(0x88, [set 18 1]), (0xc8, [set 18 0])])] }

/-- Three 8 KiB program banks and two 4 KiB pattern banks. Register 3 holds the
mirroring and bit 4 of both pattern banks. The chip has 4 program bank bits for
128 KiB, where the upper bits change nothing. A later 256 KiB image needs them. -/
def vrc1 : Board where
  name := "VRC1"
  source := "https://www.nesdev.org/wiki/VRC1"
  cpu := [workRam, prg 0x8000 13 (r 0), prg 0xa000 13 (r 1), prg 0xc000 13 (r 2),
          prg 0xe000 13 (lastPrg 13)]
  ppu := [chr 0x0000 12 (r 4 ||| ((r 3).bit 1 <<< 4)), chr 0x1000 12 (r 5 ||| ((r 3).bit 2 <<< 4))]
  names := switchedNames ((r 3).bit 0).not
  write := cases (addr >>> 12) [
    (0x8, [set 0 data]), (0x9, [set 3 (data &&& 7)]), (0xa, [set 1 data]),
    (0xc, [set 2 data]), (0xe, [set 4 (data &&& 0xf)]), (0xf, [set 5 (data &&& 0xf)])]
  legacyWork := 0

/-- One 16 KiB program bank and a 16-bit cycle counter. Registers 1 to 4 hold
the latch, the control bits, the counter and the interrupt pin. -/
def vrc3 : Board where
  name := "VRC3"
  source := "https://www.nesdev.org/wiki/VRC3"
  cpu := [workRam, prg 0x8000 14 (r 0), prg 0xc000 14 (lastPrg 14)]
  names := wiredNames
  write := cases (addr >>> 12) ((List.range 4).map (fun i ↦
      (8 + i, [set 1 ((r 1).withBits (4 * i) 4 data)])) ++ [
    (0xc, [set 4 0, set 2 (data &&& 7), when (data.bit 1) [set 3 (r 1)]]),
    (0xd, [set 4 0, set 2 ((r 2).withBits 1 1 (r 2))]), (0xf, [set 0 (data &&& 7)])])
  tick := [when ((r 2).bit 1) [when ((r 2).bit 2)
    [when ((r 3 &&& 0xff).is 0xff) [set 3 ((r 3).withBits 0 8 (r 1)), set 4 1] [set 3 (r 3 + 1)]]
    [when ((r 3).is 0xffff) [set 3 (r 1), set 4 1] [set 3 (r 3 + 1)]]]]
  irq := r 4
  alwaysWork := true

/-! The VRC6 keeps its program banks in registers 0 and 1, $B003 in 2, the
pattern banks R0 to R7 in 3 to 10 and the interrupt unit in 11 to 15. -/
namespace VRC6

private def mode : Expr := r 2 &&& 3
def bank (i : Nat) : Expr := r (3 + i)

/-- With bit 5 set, a 2 KiB bank takes its low bit from the address. -/
private def half (i slot : Nat) : Expr :=
  .pick ((r 2).bit 5) ((bank i).withBits 0 1 (slot % 2 : Nat)) (bank i)

/-- Eight banks of 1 KiB, four of 2 KiB, or four small ones below two large ones. -/
def chrBank (slot : Nat) : Expr :=
  .pick (mode.is 0) (bank slot) (.pick (mode.is 1) (half (slot / 2) slot)
    (if slot < 4 then bank slot else half (4 + (slot - 4) / 2) slot))

/-- The pattern bank behind a name table. Its low bit selects the console's page.
In modes 0 and 3, bits 2 and 3 of $B003 replace that bit if bit 5 is set. -/
def nameBank (slot : Nat) : Expr :=
  let row : Expr := (slot / 2 : Nat)
  let column : Expr := (slot % 2 : Nat)
  -- Values 0, 6 and 7 in the low 3 bits give each row one register.
  let rows := ((r 2 + 2) &&& 7).lessThan 3
  let chosen := Expr.pick (mode.is 1) (bank (4 + slot))
    (.pick rows (bank (6 + slot / 2)) (bank (6 + slot % 2)))
  let low := (r 2).bit 2 ^^^ (r 2).bit 0
  let a10 := Expr.pick ((r 2).bit 3) low (.pick low row column)
  .pick ((r 2).bit 5 |>.both (((r 2).bit 0).is ((r 2).bit 1))) (chosen.withBits 0 1 a10) chosen

end VRC6

/-- A 16 KiB and an 8 KiB program bank, name tables from either chip, interrupts
and three sound channels. -/
def vrc6 (pins : VRCPins) (ram : Bool) : Board where
  name := "VRC6"
  source := "https://www.nesdev.org/wiki/VRC6"
  cpu := [⟨0x6000, 13, .pick ((r 2).bit 7) (.bank .work 0) .nothing⟩,
          prg 0x8000 14 (r 0), prg 0xc000 13 (r 1), prg 0xe000 13 (lastPrg 13)]
  ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10 (VRC6.chrBank i)
  names := (List.range 4).map fun i ↦
    .pick ((r 2).bit 4) (.bank .chr (VRC6.nameBank i)) (page (VRC6.nameBank i &&& 1))
  write :=
    let port := pins.port
    let sound : List Action := [.send .vrc6Sound ((addr &&& 0xf000) ||| port) data]
    cases (addr >>> 12) [
      (0x8, [set 0 (data &&& 0xf)]), (0x9, sound), (0xa, sound),
      (0xb, [when (port.is 3) [set 2 data] sound]), (0xc, [set 1 (data &&& 0x1f)]),
      (0xd, [.setAt 3 port 4 data]), (0xe, [.setAt 7 port 4 data]),
      (0xf, cases port [(0, VRCIrq.setLatch 11), (1, VRCIrq.setControl 11),
        (2, VRCIrq.acknowledge 11)])]
  tick := VRCIrq.tick 11
  irq := VRCIrq.pending 11
  parts := [.vrc6Sound]
  alwaysWork := ram

/-- Three 8 KiB program banks, eight pattern banks and interrupts. `lines` drive
the register pin. The board of submapper 1 lacks the clock of the sound chip.
Registers 0 to 2 hold the program banks, 3 holds $E000, 4 to 11 the pattern banks
and 12 to 16 the interrupt unit. -/
def vrc7 (lines : List Nat) (sound : Bool) : Board where
  name := "VRC7"
  source := "https://www.nesdev.org/wiki/VRC7"
  -- The chip drives only the chip enable of the RAM, so bit 7 also stops reads.
  cpu := [⟨0x6000, 13, .pick ((r 3).bit 7) (.bank .work 0) .nothing⟩,
          prg 0x8000 13 (r 0), prg 0xa000 13 (r 1), prg 0xc000 13 (r 2), prg 0xe000 13 (lastPrg 13)]
  ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10 (r (4 + i))
  names := vrcNames (r 3)
  write :=
    let port := (VRCPins.mk lines []).port
    -- Port 2 of the sound chip is its reset pin.
    let play := if sound then [Action.send .vrc7Sound (addr.bit 5) data] else []
    let silence := if sound then [Action.send .vrc7Sound 2 (data.bit 6)] else []
    onRom (cases (addr >>> 12) [
      (0x8, [when port [set 1 (data &&& 0x3f)] [set 0 (data &&& 0x3f)]]),
      (0x9, [when port play [set 2 (data &&& 0x3f)]]),
      (0xe, [when port (VRCIrq.setLatch 12) (set 3 data :: silence)]),
      (0xf, [when port (VRCIrq.acknowledge 12) (VRCIrq.setControl 12)])]
      [.setAt 4 (((addr >>> 12) - 10) * 2 + port) 8 data])
  tick := VRCIrq.tick 12
  irq := VRCIrq.pending 12
  parts := if sound then [.vrc7Sound] else []

/-- One bit selects both 4 KiB pattern banks and the single screen. $8000 takes
it from the data and every other address from address bit 0. Mapper 27 once meant
a VRC4 copy for World Hero, which mapper 23 covers. -/
def miHunChe : Board where
  name := "Mi Hun Che"
  source := "https://www.nesdev.org/wiki/INES_Mapper_027"
  cpu := [prg 0x8000 15 0]
  ppu := [chr 0x0000 12 (r 0), chr 0x1000 12 (r 0)]
  names := single (r 0)
  write := onRom [set 0 (.pick (addr.is 0x8000) (data.bit 0) (addr.bit 0))]
  legacyWork := 0

def Konami.boards : List Entry := [
  { mapper := 21, submappers := [0], board := vrc4Either ⟨[1, 6], [2, 7]⟩ (latch := false) },
  { mapper := 21, submappers := [1], board := vrc4 ⟨[1], [2]⟩ },
  { mapper := 21, submappers := [2], board := vrc4 ⟨[6], [7]⟩ },
  { mapper := 22, board := vrc2 ⟨[1], [0]⟩ (shift := 1) },
  { mapper := 23, submappers := [0], board := vrc4Either ⟨[0, 2], [1, 3]⟩ (latch := true) },
  { mapper := 23, submappers := [1], board := vrc4 ⟨[0], [1]⟩ },
  { mapper := 23, submappers := [2], board := vrc4 ⟨[2], [3]⟩ },
  { mapper := 23, submappers := [3], board := vrc2 ⟨[0], [1]⟩ (wiredBack := true) },
  { mapper := 24, board := vrc6 ⟨[0], [1]⟩ (ram := false) },
  { mapper := 25, submappers := [0], board := vrc4Either ⟨[1, 3], [0, 2]⟩ (latch := false) },
  { mapper := 25, submappers := [1], board := vrc4 ⟨[1], [0]⟩ },
  { mapper := 25, submappers := [2], board := vrc4 ⟨[3], [2]⟩ },
  { mapper := 25, submappers := [3], board := vrc2 ⟨[1], [0]⟩ },
  { mapper := 26, board := vrc6 ⟨[1], [0]⟩ (ram := true) },
  { mapper := 27, board := miHunChe },
  { mapper := 73, board := vrc3 },
  { mapper := 75, board := vrc1 },
  { mapper := 85, submappers := [0], board := vrc7 [3, 4] (sound := true) },
  { mapper := 85, submappers := [1], board := vrc7 [3] (sound := false) },
  { mapper := 85, submappers := [2], board := vrc7 [4] (sound := true) },
  -- The Vs. System adds 2 KiB, which gives the same chip four screens.
  { mapper := 151, board := { vrc1 with names := fourPages } },
  { mapper := 252, board := waixingVRC4 6 "INES_Mapper_252" },
  { mapper := 253, board := waixing253 }]

end Lemurs.NES.Boards
