import Lemurs.NES.Boards.Nintendo

/-! # Bandai, Irem and Jaleco boards

Some Jaleco boards also carry a speech chip, the µPD7755C or µPD7756C. Its
samples are not part of a cartridge image, so the boards here ignore its bits. -/
namespace Lemurs.NES.Boards
open Syntax

/-- Eight windows of 1 KiB, each with its own register. -/
private def eightChr (first : Nat) : List Window :=
  chrSlots fun i ↦ r (first + i)

/-! ## Bandai FCG and LZ93D50

Registers 0 to 7 hold the pattern banks, 8 the program bank, 9 the mirroring, 10
the interrupt enable, 11 the counter, 12 its latch, 13 the interrupt pin and 14
what $800D holds. -/
namespace Bandai

/-- The registers at the low four address bits. The FCG-1 and FCG-2 write the
counter itself. The LZ93D50 writes a latch and copies it with the control. -/
private def registers (latched : Bool) (select control : List Action) : List Action :=
  let count := if latched then 12 else 11
  cases (addr &&& 0xf) [
    (8, [set 8 (data &&& 0xf)]), (9, [set 9 (data &&& 3)]),
    (0xa, (if latched then [set 11 (r 12)] else []) ++
      [set 10 (data.bit 0), set 13 ((data.bit 0).both (r 11).not)]),
    (0xb, [set count ((r count).withBits 0 8 data)]),
    (0xc, [set count ((r count).withBits 8 8 data)]), (0xd, control), (0xe, []), (0xf, [])]
    select

/-- The counter interrupts when it reaches zero and then wraps. -/
private def count : List Action :=
  [when (r 10) [set 11 ((r 11 - 1) &&& 0xffff), when (r 11).not [set 13 1]]]

private def setChr : List Action := [.setAt 0 (addr &&& 7) 8 data]

/-- $800D drives the EEPROM. Bit 5 is its clock and bit 6 its data, which the chip
lets go of while bit 7 selects reading. A second chip has its own clock. -/
private def wires (secondClock : Expr) : List Action :=
  [.send .eeprom 1 (((r 14).bit 6).either ((r 14).bit 7) ||| (r 14).bit 5 <<< 1 |||
    secondClock <<< 2)]

/-- Bit 4 of any read from $6000 to $7FFF is the EEPROM's data line. -/
private def readSerial (others : Nat) : List Reply :=
  [{ condition := .addrIn 0x6000 0x7fff
     value := (.openBus &&& (others : Expr)) ||| Expr.ask .eeprom 0 <<< 4 }]

/-- The image names a serial EEPROM, which is smaller than any work RAM. -/
private def hasSerial : Expr := (Expr.banks .work 6).isNot 1

/-- Banks of 16 KiB and 1 KiB, mirroring and a 16-bit counter of CPU cycles. -/
private def base (source : String) : Board where
  name := "Bandai FCG"
  source
  cpu := [prg 0x8000 14 (r 8), prg 0xc000 14 (lastPrg 14)]
  ppu := eightChr 0
  names := arranged (r 9)
  tick := count
  irq := r 13
  legacyWork := 0

private def page16 := "https://www.nesdev.org/wiki/INES_Mapper_016"

/-- The FCG-1 and FCG-2 answer from $6000 to $7FFF. -/
def fcg : Board :=
  { base page16 with
    write := [when (.addrIn 0x6000 0x7fff) (registers false setChr [])] }

/-- The LZ93D50 answers from $8000 up and can drive a serial EEPROM. `chip` is its
type, as in `Parts/Eeprom.lean`. -/
def lz93d50 (source : String) (chip : Expr) : Board :=
  { base source with
    name := "Bandai LZ93D50"
    power := [.send .eeprom 0 chip]
    write := onRom (registers true setChr (set 14 data :: wires 0))
    read := readSerial 0xef
    parts := [.eeprom] }

/-- An old image does not name the chip, so both answer in their own ranges. -/
def fcgOrLz93d50 : Board :=
  { lz93d50 page16 2 with
    name := "Bandai FCG or LZ93D50"
    write := [when (.addrIn 0x6000 0x7fff) (registers false setChr [])] ++
      (lz93d50 page16 2).write }

/-- Famicom Jump II has 512 KiB of program memory, 8 KiB of battery-backed RAM
and no pattern banks. The PPU's address picks one of four registers that hold the
highest program bit. The program writes the same bit to all of them, so the first
one decides here. The game hangs at power-on if all of the RAM is zero, which no
real chip starts with. -/
def lz93d50Ram : Board :=
  let bank := fun inner ↦ ((r 0).bit 0 <<< 4) ||| inner
  { base "https://www.nesdev.org/wiki/INES_Mapper_153" with
    name := "Bandai LZ93D50 with RAM"
    cpu := [⟨0x6000, 13, .pick ((r 14).bit 5) (.bank .work 0) .nothing⟩,
            prg 0x8000 14 (bank (r 8)), prg 0xc000 14 (bank 0xf)]
    ppu := [chr 0 13 0]
    power := [.fill .work 0 0x2000 0xff]
    write := onRom (registers true [when (addr.bit 2).not [.setAt 0 (addr &&& 3) 4 data]]
      [set 14 data])
    legacyWork := 8192, alwaysWork := true }

/-- The Datach Joint ROM System has an X24C02 in the main unit. A game can add an
X24C01, clocked by bit 3 of $8000 to $8003. The PPU's address picks one of these
four registers, and the program keeps them equal or stops rendering, so the last
write decides here. Bit 3 of a read is the barcode scanner, whose line rests at
zero. To scan a code, a device has to set that bit to the color of each bar for as
long as the card takes to pass, measured in CPU cycles. -/
def datach : Board :=
  { base "https://www.nesdev.org/wiki/INES_Mapper_157" with
    name := "Bandai Datach"
    ppu := [chr 0 13 0]
    power := [.send .eeprom 0 (.pick hasSerial 6 2)]
    write := onRom (registers true
      [when (addr.bit 2).not (set 0 data :: wires ((r 0).bit 3))]
      (set 14 data :: wires ((r 0).bit 3)))
    read := readSerial 0xe7
    parts := [.eeprom]
    legacyWork := 128 }

end Bandai

/-- One latch selects 16 KiB of program and 8 KiB of patterns. Mapper 70 wires the
name tables. Mapper 152 shows the page that bit 7 selects. -/
def bandaiLatch (source : String) (switched : Bool) : Board where
  name := "Bandai 74161/7432"
  source
  cpu := [prg 0x8000 14 (if switched then (r 0).bits 4 3 else (r 0).bits 4 4),
          prg 0xc000 14 (lastPrg 14)]
  ppu := [chr 0 13 (r 0 &&& 0xf)]
  names := if switched then single ((r 0).bit 7) else wiredNames
  write := onRom [set 0 data]
  conflicts := true

/-- Oeka Kids draws on 32 KiB of pattern RAM. Whenever the PPU's address enters
$2000 to $2FFF, bits 8 and 9 select the bank for $0000. Each quarter of the screen
then has 256 tiles of its own. $1000 always shows bank 3. -/
def oekaKids : Board where
  name := "Bandai Oeka Kids"
  source := "https://www.nesdev.org/wiki/INES_Mapper_096"
  cpu := [prg 0x8000 15 (r 0 &&& 3)]
  ppu := [chr 0x0000 12 (r 0 &&& 4 ||| r 1), chr 0x1000 12 (r 0 &&& 4 ||| 3)]
  names := sideBySide
  write := onRom [set 0 (data &&& 7)]
  conflicts := true
  presented := [when (((addr &&& 0x3000).is 0x2000).both ((Expr.before &&& 0x3000).isNot 0x2000))
    [set 1 (addr.bits 8 2)]]
  legacyChrRam := 0x8000

/-! ## Irem -/

/-- The G-101 has two program banks and can swap the first one with the fixed bank
at $C000. `wired` is Major League's board, which shows one page and ignores
$9000. Registers 0 and 1 hold the program banks, 2 the mode and 3 to 10 the
pattern banks. -/
def g101 (wired : Bool) : Board where
  name := "Irem G-101"
  source := "https://www.nesdev.org/wiki/INES_Mapper_032"
  cpu := [workRam, prg 0x8000 13 (.pick ((r 2).bit 1) (lastPrg 13 1) (r 0)), prg 0xa000 13 (r 1),
          prg 0xc000 13 (.pick ((r 2).bit 1) (r 0) (lastPrg 13 1)), prg 0xe000 13 (lastPrg 13)]
  ppu := eightChr 3
  names := if wired then single 1 else pickNames ((r 2).bit 0) stacked sideBySide
  write := cases (addr >>> 12) [
    (8, [set 0 (data &&& 0x1f)]), (9, if wired then [] else [set 2 (data &&& 3)]),
    (0xa, [set 1 (data &&& 0x1f)]), (0xb, [.setAt 3 (addr &&& 7) 8 data])]

/-- The H3001 has two program banks and a 16-bit counter of CPU cycles that stops
at zero. Registers 0 and 1 hold the program banks, 2 the layout, 3 the mirroring, 4
the interrupt enable, 5 the counter, 6 its latch, 7 the interrupt pin and 8 to 15
the pattern banks. -/
def h3001 : Board where
  name := "Irem H3001"
  source := "https://www.nesdev.org/wiki/INES_Mapper_065"
  cpu := [workRam, prg 0x8000 13 (.pick (r 2) 0x3e (r 0)), prg 0xa000 13 (r 1),
          prg 0xc000 13 (.pick (r 2) (r 0) 0x3e), prg 0xe000 13 0x3f]
  ppu := eightChr 8
  names := pickNames ((r 3).bit 0) (single 0) (pickNames ((r 3).bit 1) stacked sideBySide)
  power := [set 1 1]
  write := cases (addr >>> 12) [
    (8, [set 0 (data &&& 0x3f)]), (0xa, [set 1 (data &&& 0x3f)]),
    (0xb, [.setAt 8 (addr &&& 7) 8 data]),
    (9, cases (addr &&& 7) [
      (0, [set 2 (data.bit 7)]), (1, [set 3 (data >>> 6)]),
      (3, [set 4 (data.bit 7), set 7 0]), (4, [set 5 (r 6), set 7 0]),
      (5, [set 6 ((r 6).withBits 8 8 data)]), (6, [set 6 ((r 6).withBits 0 8 data)])])]
  tick := [when ((r 4).both ((r 5).isNot 0)) [set 5 (r 5 - 1), when (r 5).not [set 7 1]]]
  irq := r 7
  legacyWork := 0

/-- The TAM-S1 fixes the last 16 KiB at $8000 and switches the bank at $C000. -/
def tamS1 : Board where
  name := "Irem TAM-S1"
  source := "https://www.nesdev.org/wiki/INES_Mapper_097"
  cpu := [prg 0x8000 14 (lastPrg 14), prg 0xc000 14 (r 0 &&& 0x1f)]
  names := pickNames ((r 0).bit 7) sideBySide stacked
  write := [when (.addrIn 0x8000 0xbfff) [set 0 data]]

/-- Napoleon Senki switches 2 KiB of pattern ROM. 8 KiB of RAM hold the other
patterns and the first two name tables, and the console's RAM the last two. Nothing
answers from $3000 up. -/
def napoleonSenki : Board where
  name := "Irem 74161/74138"
  source := "https://www.nesdev.org/wiki/INES_Mapper_077"
  cpu := [prg 0x8000 15 (r 0 &&& 0xf)]
  ppu := chr 0 11 (r 0 >>> 4) :: (List.range 3).map fun i ↦
    ⟨0x800 * (i + 1), 11, .bank .chrRam ((i + 1 : Nat) : Expr)⟩
  names := [.bank .chrRam 0, .bank .chrRam 1, page 0, page 1]
  upper := List.replicate 4 .nothing
  write := onRom [set 0 data]
  conflicts := true
  legacyChrRam := 8192

/-- Mapper 78 joins two boards. Holy Diver's bit 3 switches between the two
mirrorings, and Cosmo Carrier's selects one page. -/
def jaleco78 (names : List Source) : Board where
  name := "Irem and Jaleco 74161/7432"
  source := "https://www.nesdev.org/wiki/INES_Mapper_078"
  cpu := [prg 0x8000 14 (r 0 &&& 7), prg 0xc000 14 (lastPrg 14)]
  ppu := [chr 0 13 (r 0 >>> 4)]
  names
  write := onRom [set 0 data]
  conflicts := true

private def holyDiver : List Source := pickNames ((r 0).bit 3) sideBySide stacked
private def cosmoCarrier : List Source := single ((r 0).bit 3)

/-! ## Jaleco -/

/-- The SS 88006 sees four data bits, so a bank takes two writes. Registers 0 to 2
hold the program banks, 3 the RAM control, 4 to 11 the pattern banks, 12 the
latch, 13 the counter, 14 its enable, 15 the bits that it counts with, 16 the
interrupt pin and 17 the mirroring. -/
def ss88006 : Board where
  name := "Jaleco SS 88006"
  source := "https://www.nesdev.org/wiki/INES_Mapper_018"
  cpu := [⟨0x6000, 13, .pick ((r 3).bit 0) (.bank .work 0 ((r 3).bit 1)) .nothing⟩,
          prg 0x8000 13 (r 0 &&& 0x3f), prg 0xa000 13 (r 1 &&& 0x3f),
          prg 0xc000 13 (r 2 &&& 0x3f), prg 0xe000 13 (lastPrg 13)]
  ppu := eightChr 4
  names := fourWays (r 17) stacked sideBySide (single 0) (single 1)
  write :=
    -- $8000 and $8001 reach register 0, $8002 and $8003 register 1, and so on.
    let bank := ((addr >>> 11) &&& 0xe) ||| addr.bit 1
    let old := Expr.regAt 0 bank 12
    let nibble : Expr := 0xf
    let shift := (addr &&& 3) <<< 2
    onRom (cases (addr &&& 0xf003) [
        (0xf000, [set 13 (r 12), set 16 0]),
        (0xf001, [set 14 (data.bit 0), set 16 0, set 15 (.pick (data.bit 3) 0xf
          (.pick (data.bit 2) 0xff (.pick (data.bit 1) 0xfff 0xffff)))]),
        (0xf002, [set 17 (data &&& 3)]), (0xf003, [])]
      [when (addr.lessThan 0xe000)
        [.setAt 0 bank 12 (.pick (addr.bit 0) (old.withBits 4 4 data) (old.withBits 0 4 data))]
        [set 12 ((r 12 &&& (nibble <<< shift ^^^ 0xffff)) ||| (data &&& nibble) <<< shift)]])
  -- Only the low bits count. The interrupt comes when they borrow.
  tick := [when (r 14) [when (r 13 &&& r 15).not [set 16 1],
    set 13 (r 13 ^^^ ((r 13 ^^^ (r 13 - 1)) &&& r 15))]]
  irq := r 16

/-- A bank number loads when bit 7 or bit 6 goes from 0 to 1. Bit 7 loads the
program bank and bit 6 the pattern bank. Bits 5 and 4 and the address drive the
speech chip. Mapper 92 fixes the first program bank instead of the last one. -/
def jf17 (source : String) (firstFixed : Bool) : Board where
  name := if firstFixed then "Jaleco JF-19" else "Jaleco JF-17"
  source
  cpu := if firstFixed then [prg 0x8000 14 0, prg 0xc000 14 (r 0)]
    else [prg 0x8000 14 (r 0), prg 0xc000 14 (lastPrg 14)]
  ppu := [chr 0 13 (r 1)]
  names := wiredNames
  write :=
    let rises := fun n ↦ (data.bit n).both ((r 2).bit n).not
    onRom [when (rises 7) [set 0 (data &&& 0xf)], when (rises 6) [set 1 (data &&& 0xf)],
      set 2 data]
  conflicts := true

/-- The bank register answers from $6000 to $6FFF and again from $E000 to $EFFF,
because the decoder ignores A15. $7000 drives the speech chip. -/
def jf13 : Board where
  name := "Jaleco JF-13"
  source := "https://www.nesdev.org/wiki/INES_Mapper_086"
  cpu := [prg 0x8000 15 ((r 0).bits 4 2)]
  ppu := [chr 0 13 ((r 0).bit 6 <<< 2 ||| (r 0 &&& 3))]
  names := wiredNames
  write := [when ((addr &&& 0x7000).is 0x6000) [set 0 data]]

/-- A bootleg of a JF-13 cartridge. A UM5100 with a ROM of its own takes the place of the
speech chip, and a write to $5000 sets its speed. It stays silent here. -/
def lh12 : Board := { jf13 with
  name := "LH12", source := "https://forums.nesdev.org/viewtopic.php?t=762&start=60"
  extraRom := true, speechRom := true }

/-- A write from $6000 to $7FFF selects 8 KiB of patterns. -/
def j87 (source : String) (bank : Expr) : Board where
  name := "Jaleco J87"
  source
  cpu := [prg 0x8000 15 0]
  ppu := [chr 0 13 (r 0)]
  names := wiredNames
  write := [when (.addrIn 0x6000 0x7fff) [set 0 bank]]

def BandaiIremJaleco.boards : List Entry :=
  let page := fun (n : String) ↦ "https://www.nesdev.org/wiki/INES_Mapper_" ++ n
  let x24c01 := Bandai.lz93d50 (page "159") 1
  [ { mapper := 16, board := Bandai.fcgOrLz93d50 },
    -- The page retired submappers 1 to 3 in favor of mappers 159, 157 and 153.
    { mapper := 16, submappers := [1], board := x24c01 },
    { mapper := 16, submappers := [2], board := Bandai.datach },
    { mapper := 16, submappers := [3], board := Bandai.lz93d50Ram },
    { mapper := 16, submappers := [4], board := Bandai.fcg },
    { mapper := 16, submappers := [5],
      board := Bandai.lz93d50 (page "016") (.pick Bandai.hasSerial 2 0) },
    { mapper := 18, board := ss88006 },
    { mapper := 32, board := g101 false },
    { mapper := 32, submappers := [1], board := g101 true },
    { mapper := 65, board := h3001 },
    { mapper := 70, board := bandaiLatch (page "070") false },
    { mapper := 72, board := jf17 (page "072") false },
    { mapper := 77, board := napoleonSenki },
    -- Old headers ask for four screens to mark Holy Diver.
    { mapper := 78, board := jaleco78 (pickNames (.pin .fourScreen) holyDiver cosmoCarrier) },
    { mapper := 78, submappers := [1], board := jaleco78 cosmoCarrier },
    { mapper := 78, submappers := [3], board := jaleco78 holyDiver },
    { mapper := 86, board := jf13 },
    { mapper := 86, submappers := [1], board := lh12 },
    { mapper := 87, board := j87 (page "087") (data.wires [0, 1]) },
    { mapper := 92, board := jf17 (page "092") true },
    { mapper := 96, board := oekaKids },
    { mapper := 97, board := tamS1 },
    { mapper := 101, board := j87 (page "101") data },
    { mapper := 152, board := bandaiLatch (page "152") true },
    { mapper := 153, board := Bandai.lz93d50Ram },
    { mapper := 157, board := Bandai.datach },
    { mapper := 159, board := x24c01 }]

end Lemurs.NES.Boards
