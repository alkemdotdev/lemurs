import Lemurs.NES.Boards.Discrete
import Lemurs.NES.Boards.Konami
import Lemurs.NES.Boards.MMC3Licensed
import Lemurs.NES.Boards.ChineseASIC
import Lemurs.NES.Boards.MulticartsA
import Lemurs.NES.Boards.TengenSachen

/-!
# Multicarts and conversions, mappers 142 to 255

Most of these boards latch the address of a write to $8000 or above and ignore
the data. The latch then selects 16 KiB program banks and 8 KiB pattern banks.

Every latch starts at zero. Reset clears it only if the page says so. Images of the other
boards begin most banks with a jump to the menu, which only a latch that survives needs.
-/
namespace Lemurs.NES.Boards
open Syntax

namespace MulticartsB

private def ines (number : Nat) : String :=
  s!"https://www.nesdev.org/wiki/INES_Mapper_{number}"

/-- A board whose only register is the address of a write to $8000 or above. -/
def addressLatch (name : String) (number : Nat) (cpu : List Window) (chrBank : Expr)
    (names : List Source) : Board where
  name
  source := ines number
  cpu
  ppu := [chr 0 13 chrBank]
  names
  write := onRom [set 0 addr]

/-! ## Conversions of single games -/

/-- A KS202 alone. Its fourth bank appears at $6000. -/
def ks7032 : Board where
  name := "UNL-KS7032"
  source := ines 142
  cpu := [prg 0x6000 13 (r 4), prg 0x8000 13 (r 1), prg 0xa000 13 (r 2), prg 0xc000 13 (r 3),
          prg 0xe000 13 (lastPrg 13)]
  names := wiredNames
  write := cases (addr >>> 12) (MulticartsA.KS202.write ++ [(0xf, [MulticartsA.KS202.setBank])])
  tick := MulticartsA.KS202.tick
  irq := MulticartsA.KS202.irq

/-- Eight 10-bit pattern banks and one 16 KiB program bank. The console shows
one page of names until the game chooses a layout, as on the board of Koko Adventure. -/
def dis23c01 : Board where
  name := "DIS23C01"
  source := ines 156
  cpu := [workRam, prg 0x8000 14 (r 16), prg 0xc000 14 (lastPrg 14)]
  ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10 (r i ||| ((r (i + 8) &&& 3) <<< 8))
  names := pickNames (r 18) (switchedNames (r 17).not) (single 0)
  write := [when (addr.atLeast 0xc000) (cases (addr &&& 0x1f)
    [(0x10, [set 16 (data &&& 0x7f)]), (0x14, [set 17 (data.bit 0), set 18 1])]
    [when (addr.bit 4).not [.setAt 0 (addr.wires [2, 3, 1, 0]) 16 data]])]

/-- NROM with a one-bit protection latch. The page names only the game. Its code
writes bit 6 to $6502 or $7000 and waits for the same level in bit 7 of $7001 or $7777. -/
def fujiya : Board where
  name := "Shiko Game Syu"
  source := ines 170
  cpu := [prg 0x8000 15 0]
  names := wiredNames
  write := [when (.addrIn 0x6000 0x7fff) [set 0 (data.bit 6)]]
  read := [⟨.addrIn 0x6000 0x7fff, (.openBus &&& 0x7f) ||| (r 0 <<< 7), []⟩]

/-- A VRC4 copy with the pins of mapper 23.2. Address lines choose one of 16 banks of
program ROM at $6000. -/
def shuiguanPipe : Board :=
  let chip := vrc4 ⟨[2], [3]⟩
  { chip with
    name := "Shui Guan Pipe"
    source := ines 183
    cpu := prg 0x6000 13 (r 18) :: VRC24.prgWindows
    write := when (.addrIn 0x6000 0x7fff) [set 18 (addr &&& 0xf)] :: chip.write }

/-- A microphone with two buttons, 128 KiB of its own ROM and room for a second
cartridge. Images hold the second ROM after the first. Nobody sings or presses a button. -/
def karaoke : Board where
  name := "Karaoke Studio"
  source := ines 188
  cpu :=
    let inside := (r 0).bit 4
    [⟨0x8000, 14, .pick (inside.either (Expr.atLeast (.banks .prg 14) 9))
        (.bank .prg (.pick inside (r 0 &&& 7) (8 + (r 0 &&& 0xf)))) .nothing⟩,
     prg 0xc000 14 7]
  names := switchedNames ((r 0).bit 5).not
  write := onRom [set 0 data]
  conflicts := true
  read := [⟨.addrIn 0x6000 0x7fff, (.openBus &&& 0xf8) ||| 3, []⟩]

/-- One 8 KiB program bank, one 4 KiB and two 2 KiB pattern banks. No known game writes the
mirroring register. Each one needs the layout of its value 0, even the image whose old header
says otherwise, so the register decides from the start. -/
def tc112 : Board where
  name := "NTDEC TC-112"
  source := ines 193
  cpu := [prg 0x8000 13 (r 3), prg 0xa000 13 (lastPrg 13 2), prg 0xc000 13 (lastPrg 13 1),
          prg 0xe000 13 (lastPrg 13)]
  ppu := [chr 0 12 (r 0 >>> 2), chr 0x1000 11 (r 1 >>> 1), chr 0x1800 11 (r 2 >>> 1)]
  names := switchedNames (r 4).not
  write := [when (.addrIn 0x6000 0x7fff) [when ((addr &&& 7).lessThan 4)
    [.setAt 0 addr 4 (.pick ((addr &&& 7).is 3) (data &&& 0xf) data)]
    [when ((addr &&& 7).is 4) [set 4 (data.bit 0)]]]]

/-- What the protection chip of mapper 208 does to a byte, for an index written to $5000.
The page lists the 256 results. -/
def sf4Key (index : Expr) : Expr :=
  let mixed := (index.bit 1 <<< 6) ||| (index.bit 0 <<< 4) ||| (index.bit 4 <<< 3) ||| index.bit 7
  .pick (index.bit 3 ^^^ index.bit 6) mixed 0 ^^^ .pick (index.bit 6) 0 0x59

/-- An MMC3 for patterns and interrupts, with 32 KiB program banks, its own
mirroring bit and four scrambled bytes at $5800. -/
def sf4 : Board where
  name := "Street Fighter IV"
  source := ines 208
  cpu := [prg 0x8000 15 ((r 11).wires [4, 0])]
  ppu := MMC3.chrWindows
  names := switchedNames ((r 11).bit 5).not
  power := MMC3.power ++ [set 11 0x11]
  write := cases (addr >>> 11) [
      (0x4800 >>> 11, [set 11 data]), (0x6800 >>> 11, [set 11 data]),
      (0x5000 >>> 11, [set 12 data]), (0x5800 >>> 11, [.setAt 13 addr 4 (data ^^^ sf4Key (r 12))])]
    (onRom (cases (addr &&& 0xe001) [
      (0x8000, MMC3.selectBank), (0x8001, MMC3.setBank),
      (0xc000, MMC3.counter 0), (0xc001, MMC3.counter 1),
      (0xe000, MMC3.counter 2), (0xe001, MMC3.counter 3)]))
  read := [⟨.addrIn 0x5800 0x5fff, .regAt 13 addr 4, []⟩]
  parts := [.a12Counter]

/-- An MMC3 whose bank register 6 selects 32 KiB in steps of four. -/
def jj01 : Board := { mmc3 with
  name := "JJ-01"
  source := ines 208
  cpu := [MMC3.workWindow, prg 0x8000 15 (r 6 >>> 2)] }

/-- The address selects 32 KiB of program and 8 KiB of patterns. The page names only
the games, and their writes give this layout. Two of them talk to a chip at $5000 that
no page describes. Its bits 6 and 7 stay low here, and those games report a broken cartridge. -/
def bonza : Board :=
  { addressLatch "Bonza" 216 [prg 0x8000 15 (r 0 &&& 1)] ((r 0).bits 1 3) wiredNames with
    read := [⟨Expr.is addr 0x5000, .openBus &&& 0x3f, []⟩] }

/-- One data byte selects 32 KiB of program or 8 KiB of patterns and scrambles the
bank number. The page names only the game. Its ROM lists the byte for each bank under
each of the keys in bits 4 to 6, except for pattern key 7, which it never uses. -/
def decathlon : Board where
  name := "C&E Decathlon"
  source := ines 244
  cpu := [prg 0x8000 15 (r 0)]
  ppu := [chr 0 13 (r 1)]
  names := wiredNames
  write :=
    let orders := [[2, 1, 0], [2, 0, 1], [1, 2, 0], [0, 2, 1], [0, 1, 2], [1, 0, 2]]
    onRom [when (data.bit 3)
      [set 1 (orders.zipIdx.foldr (fun (order, key) rest ↦
        .pick ((data.bits 4 3).is key) (data.wires order) rest) ((data &&& 7) ^^^ 7))]
      [set 0 (.pick (data.bit 5) (data.wires [0, 1]) (data &&& 3) ^^^ .pick (data.bit 4) 3 0)]]

/-- One byte at $4020 to $5FFF selects 32 KiB of program and 8 KiB of patterns.
Two boards decode different addresses. This one answers where either does. -/
def cne240 : Board where
  name := "C&E 240"
  source := ines 240
  cpu := [workRam, prg 0x8000 15 (r 0 >>> 4)]
  ppu := [chr 0 13 (r 0 &&& 0xf)]
  names := wiredNames
  write := [when (((addr &&& 0xe800).is 0x4800).either ((addr &&& 0xe100).is 0x4100)) [set 0 data]]

/-- Four 8 KiB program banks, four 2 KiB pattern banks and 2 KiB of work RAM.
The vectors always come from the upper 128 KiB of a 256 KiB block. -/
def g0151 : Board where
  name := "G0151-1"
  source := ines 246
  cpu := ⟨0x6800, 11, .bank .work 0 1⟩ ::
    (List.range 4).map fun i ↦ prg (0x8000 + 0x2000 * i) 13 (r i &&& 0x3f)
  ppu := (List.range 4).map fun i ↦ chr (0x800 * i) 11 (r (i + 4))
  names := wiredNames
  power := [set 3 0xff]
  write := [when ((addr &&& 0xffe0).is 0x6000) [.setAt 0 addr 8 data]]
  read := [⟨(addr &&& 0xffe4).is 0xffe4,
    .peek .prg ((((r 3 &&& 0x3f) ||| 0x10) <<< 13) ||| (addr &&& 0x1fff)), []⟩]
  legacyWork := 2048

/-! ## Multicarts that latch an address -/

def ntdec5in1 : Board :=
  addressLatch "NTDEC 5-in-1" 174 (halves ((r 0).bits 4 3) ((r 0).bit 7)) ((r 0).bits 1 3)
    (switchedNames ((r 0).bit 0).not)

/-- The top bit of the bank number also stacks the name tables. -/
def mg109 (bits : Nat) : Board :=
  addressLatch "MG109" 200 (halves ((r 0).bits 0 bits) 0) ((r 0).bits 0 bits)
    (switchedNames ((r 0).bit (bits - 1)).not)

/-- Bits 1 and 2 together join two banks. The page names only the games. The menu
of the 64-in-1 uses six of these banks, and its one 32 KiB game needs pattern bank 6. -/
def cart64in1 : Board :=
  let wide := (r 0).bit 1 &&& (r 0).bit 2
  addressLatch "64-in-1" 204 (halves (r 0 &&& 7) wide) (.pick wide 6 (r 0 &&& 7))
    (switchedNames ((r 0).bit 4).not)

def sp60 : Board :=
  addressLatch "150-in-1" 202 (halves ((r 0).bits 1 3) ((r 0 &&& 9).is 9)) ((r 0).bits 1 3)
    (switchedNames ((r 0).bit 0).not)

/-- Reading $6000 or $6010 shows which menu the solder pads choose. -/
def superHik300 : Board :=
  { addressLatch "Super HiK 300-in-1" 212 (halves (r 0 &&& 7) ((r 0).bit 14)) (r 0 &&& 7)
      (switchedNames ((r 0).bit 3).not) with
    read := [⟨.addrIn 0x6000 0x7fff,
      (.openBus &&& 0x70) ||| ((addr.bit 4).not <<< 7) ||| (.pin .switches &&& 0xf), []⟩] }

/-- Writes below $C000 choose the game and its board type. Writes above choose
the bank inside the game and protect the pattern RAM. Two emulators read the game's
number from A5 to A7 instead of A2 to A4, and no image was at hand to decide. -/
def n625092 : Board where
  name := "NTDEC N625092"
  source := ines 221
  cpu :=
    let game := ((r 0).bits 2 3 <<< 3) ||| ((r 0).bit 9 <<< 6)
    let bank := r 1 &&& 7
    [prg 0x8000 14 (game ||| .pick ((r 0).bit 1 &&& ((r 0).bit 8).not) (bank &&& 6) bank),
     prg 0xc000 14 (game ||| .pick ((r 0).bit 1) (.pick ((r 0).bit 8) 7 (bank ||| 1)) bank)]
  ppu := [⟨0, 13, .bank .chr 0 ((r 1).bit 3).not⟩]
  names := switchedNames ((r 0).bit 0).not
  write := onRom [when (addr.bit 14) [set 1 addr] [set 0 addr]]

/-- One high bit extends both the program and the pattern bank. Some boards add
four registers of four bits at $5800. -/
def et4310 (number : Nat) (ram : Bool) : Board :=
  let high := (r 0).bit 14 <<< 6
  let port : Expr := .addrIn 0x5800 0x5fff
  let base := addressLatch "ET-4310" number (halves ((r 0).bits 6 6 ||| high) ((r 0).bit 12).not)
    ((r 0).bits 0 6 ||| high) (switchedNames ((r 0).bit 13).not)
  if !ram then base else { base with
    write := when port [.setAt 1 addr 4 (data &&& 0xf)] :: base.write
    read := [⟨port, (.openBus &&& 0xf0) ||| .regAt 1 addr 4, []⟩] }

/-- Two bytes hold a 7-bit bank. Bit 1 of the second one protects the pattern RAM. -/
def super42 : Board where
  name := "Super 42-in-1"
  source := ines 226
  cpu := halves (r 0 &&& 0x1f ||| ((r 0).bit 7 <<< 5) ||| ((r 1).bit 0 <<< 6)) ((r 0).bit 5).not
  ppu := [⟨0, 13, .bank .chr 0 ((r 1).bit 1).not⟩]
  names := switchedNames ((r 0).bit 6)
  write := onRom [.setAt 0 addr 2 data]
  reset := clear [0, 1]

/-- What submappers 1 and 2 of mapper 227 add. -/
inductive Kind227 where
  | plain | pads | lowBlock
  deriving BEq

/-- Either NROM or UNROM with the first or last bank of 128 KiB fixed. Multicarts
protect the pattern RAM in NROM mode. Role-playing games with a battery do not. -/
def cart227 (kind : Kind227) : Board :=
  let inner := (r 0).bits 2 3
  let outer := (r 0).wires [8, 6, 5] <<< 3
  let nrom := (r 0).bit 7
  let even := .pick (r 0 &&& 1) (inner &&& 6) inner
  let low := outer ||| even
  let fixed := .pick ((r 0).bit 9) (outer ||| 7)
    (if kind == .lowBlock then outer &&& 0x20 else outer)
  let high := .pick nrom (outer ||| inner ||| (r 0 &&& 1)) fixed
  let open_ := if kind == .plain then nrom.not.either (.pin .battery) else nrom.not
  { name := "810449-C-A1"
    source := ines 227
    cpu := [workRam, prg 0x8000 14 low, prg 0xc000 14 high]
    ppu := [⟨0, 13, .bank .chr 0 open_⟩]
    names := switchedNames ((r 0).bit 1).not
    write := onRom [set 0 addr]
    reset := clear [0]
    read := if kind == .pads then [rewired ((r 0).bit 10) [low, high] (padLines 4)] else [] }

/-- Three 512 KiB program chips answer to the numbers 0, 1 and 3. The pattern
bank takes its low bits from the data. The page doubts the rumored RAM at $4020. -/
def action52 : Board where
  name := "Active Enterprises"
  source := ines 228
  cpu :=
    let chip := (r 0).bits 11 2
    let bank := .pick (chip.is 3) 0x40 (chip <<< 5) ||| (r 0).bits 6 5
    (halves bank ((r 0).bit 5).not).map fun w ↦
      { w with source := .pick (chip.is 2) .nothing w.source }
  ppu := [chr 0 13 (((r 0 &&& 0xf) <<< 2) ||| r 1)]
  names := switchedNames ((r 0).bit 13).not
  write := onRom [set 0 addr, set 1 (data &&& 3)]
  reset := clear [0, 1]

/-- Banks 0 and 1 hold the one 32 KiB game. Every other bank shows twice. The page
asks for a zero latch, but the menu starts that game with a write to $8001. -/
def cart31in1 : Board :=
  let bank := r 0 &&& 0x1f
  addressLatch "31-in-1" 229 (halves bank (bank &&& 0x1e).not) bank
    (switchedNames ((r 0).bit 5).not)

/-- The reset button swaps a 512 KiB multicart for a 128 KiB UNROM game and back.
The page leaves the first mode open. This board starts with the multicart. -/
def cart22in1 : Board where
  name := "22-in-1"
  source := ines 230
  cpu :=
    let bank := 8 + (r 0 &&& 0x1f)
    [prg 0x8000 14 (.pick (r 1) (r 0 &&& 7) (.pick ((r 0).bit 5) bank (bank &&& 0xfe))),
     prg 0xc000 14 (.pick (r 1) 7 (.pick ((r 0).bit 5) bank (bank ||| 1)))]
  names := switchedNames (.pick (r 1) 1 ((r 0).bit 6))
  write := onRom [set 0 data]
  reset := [set 0 0, set 1 (r 1 ^^^ 1)]

/-- The lower window drops the low bit of the bank number. -/
def cart20in1 : Board :=
  let bank := r 0 &&& 0x1e
  addressLatch "20-in-1" 231 [prg 0x8000 14 bank, prg 0xc000 14 (bank ||| (r 0).bit 5)] 0
    (switchedNames ((r 0).bit 7).not)

/-- The Golden Game cartridges have sockets for four 1 MiB chips. Images leave
out the empty ones. Their first chips sit in sockets 0, 2 and 3. The H and V of the page
name the layout of the tables. Its games scroll sideways with bit 13 clear. -/
def goldenGame : Board :=
  let socket := (r 0).bits 8 2
  let chips : Expr := .banks .prg 20
  let gap := (chips.lessThan 4).both (Expr.lessThan 0 socket)
  let empty := gap.both ((socket.is 1).either (chips.lessThan socket))
  let bank := ((socket - gap) <<< 6) ||| ((r 0 &&& 0x1f) <<< 1) ||| (r 0).bit 12
  { addressLatch "Golden Game" 235
      ((halves bank ((r 0).bit 11).not).map fun w ↦
        { w with source := .pick empty .nothing w.source }) 0
      (pickNames ((r 0).bit 10) (single 0) (switchedNames ((r 0).bit 13).not)) with
    reset := clear [0] }

/-- Writes below $C000 choose the patterns, or the 128 KiB program block on a
board with pattern RAM. Writes above choose the bank and one of four modes. -/
def realtec : Board :=
  let bank := .pick (.pin .chrRom) (r 1 &&& 0xf) (((r 0 &&& 7) <<< 3) ||| (r 1 &&& 7))
  let mode := (r 1).bits 4 2
  let low := .pick (mode.is 2) (bank &&& 0xfffe) bank
  let high := .pick (mode.bit 1) (.pick (mode.bit 0) bank (bank ||| 1)) (bank ||| 7)
  { name := "Realtec 8031"
    source := ines 236
    cpu := [prg 0x8000 14 low, prg 0xc000 14 high]
    ppu := [chr 0 13 (.pick (.pin .chrRom) (r 0 &&& 0xf) 0)]
    names := switchedNames ((r 0).bit 5).not
    write := onRom [when (addr.bit 14) [set 1 addr] [set 0 addr]]
    read := [rewired (mode.is 1) [low, high] (padLines 4)] }

/-! ## Multicarts that latch data -/

def cart35in1 : Board where
  name := "35-in-1"
  source := ines 203
  cpu := halves (r 0 >>> 2) 0
  ppu := [chr 0 13 (r 0 &&& 3)]
  names := wiredNames
  write := onRom [set 0 data]

/-- The register reaches 512 KiB. The 1 MiB image holds a menu of 22 games and one
of 20 games, and the reset button swaps them. The page does not mention the button. -/
def cart42in1 : Board where
  name := "42-in-1"
  source := ines 233
  cpu := halves ((r 0 &&& 0x1f) ||| (r 1 <<< 5)) ((r 0).bit 5).not
  names := fourWays (r 0 >>> 6) lowerRight sideBySide stacked (single 1)
  write := onRom [set 0 data]
  reset := [set 0 0, set 1 (r 1 ^^^ 1)]

/-- Registers at the end of the ROM latch the byte on the bus, whether the CPU
reads or writes. The outer one locks once it selects a block. -/
def maxi15 : Board :=
  let outer := r 0
  let inner := r 1
  let nina := outer.bit 6
  let second := outer.bit 5
  let latch := fun (byte : Expr) ↦ [
    when (.both (.addrIn 0xff80 0xff9f) (outer &&& 0x3f).not) [set 0 byte],
    when (.addrIn 0xffe8 0xfff7) [set 1 byte]]
  let prgBank := (second <<< 4) ||| .pick nina ((outer &&& 0xe) ||| (inner &&& 1)) (outer &&& 0xf)
  let chrBank := (second <<< 6) ||| .pick nina
    (((outer &&& 0xe) <<< 2) ||| inner.bits 4 3) (((outer &&& 0xf) <<< 2) ||| inner.bits 4 2)
  let off := second.both (outer.bit 4)
  { name := "Maxi 15"
    source := ines 234
    cpu := [⟨0x8000, 15, .pick off .nothing (.bank .prg prgBank)⟩]
    ppu := [⟨0, 13, .pick off .nothing (.bank .chr chrBank)⟩]
    names := switchedNames (outer.bit 7).not
    write := latch data
    conflicts := true
    read := [⟨.addrIn 0xff80 0xfff7, .mapped, latch .mapped⟩]
    reset := clear [0, 1] }

/-- Data and three address bits choose the bank. Address bit 1 locks all but the
inner bank. Address bit 0 forces ROM address line A1 high, which marks the menu.
One emulator has the mirroring bit the other way round, and no image was at hand to decide. -/
def teletubbies : Board :=
  let bank := (r 0 &&& 0x1f) ||| ((r 1).bit 2 <<< 5)
  let even := .pick ((r 0).bit 6) (bank &&& 0x3e) bank
  let high := .pick ((r 0).bit 7) (bank ||| (r 0).bit 6) (bank ||| 7)
  { name := "Teletubbies 420-in-1"
    source := ines 237
    cpu := [prg 0x8000 14 even, prg 0xc000 14 high]
    names := switchedNames ((r 0).bit 5)
    write := onRom [when ((r 1).bit 1) [set 0 ((r 0).withBits 0 3 data)] [set 0 data, set 1 addr]]
    reset := clear [0, 1]
    read := [rewired ((r 1).bit 0) [even, high] (addr ||| 2)] }

/-- The page calls `number` a duplicate. Register its submapper 0 with the board of `original`. -/
def duplicate (number original : Nat) (family : List Entry) : List Entry :=
  (family.find? fun e ↦ e.mapper == original && e.submappers.contains 0).toList.map fun e ↦
    { mapper := number, board := e.board }

end MulticartsB

open MulticartsB in
def MulticartsB.boards : List Entry := [
  { mapper := 142, board := ks7032 },
  { mapper := 156, board := dis23c01 },
  { mapper := 170, board := fujiya },
  { mapper := 174, board := ntdec5in1 },
  { mapper := 183, board := shuiguanPipe },
  { mapper := 188, board := karaoke },
  { mapper := 193, board := tc112 },
  { mapper := 200, board := mg109 4 },
  { mapper := 200, submappers := [1], board := mg109 3 },
  { mapper := 201, board := MulticartsA.novelDiamond },
  { mapper := 202, board := sp60 },
  { mapper := 203, board := cart35in1 },
  { mapper := 204, board := cart64in1 },
  { mapper := 208, board := sf4 },
  { mapper := 208, submappers := [1], board := jj01 },
  { mapper := 212, board := superHik300 },
  { mapper := 216, board := bonza },
  { mapper := 221, board := n625092 },
  { mapper := 225, board := et4310 225 true },
  { mapper := 226, board := super42 },
  { mapper := 227, board := cart227 .plain },
  { mapper := 227, submappers := [1], board := cart227 .pads },
  { mapper := 227, submappers := [2], board := cart227 .lowBlock },
  { mapper := 228, board := action52 },
  { mapper := 229, board := cart31in1 },
  { mapper := 230, board := cart22in1 },
  { mapper := 231, board := cart20in1 },
  { mapper := 233, board := cart42in1 },
  { mapper := 234, board := maxi15 },
  { mapper := 235, board := goldenGame },
  { mapper := 236, board := realtec },
  -- An NES 2.0 number for the same page.
  { mapper := 390, board := realtec },
  { mapper := 237, board := teletubbies },
  { mapper := 240, board := cne240 },
  { mapper := 244, board := decathlon },
  { mapper := 246, board := g0151 },
  { mapper := 255, board := et4310 255 false }] ++
  duplicate 39 241 ChineseASIC.boards ++ duplicate 160 90 ChineseASIC.boards ++
  duplicate 161 1 Discrete.boards ++ duplicate 179 176 ChineseASIC.boards ++
  duplicate 213 58 MulticartsA.boards ++
  duplicate 223 199 MMC3Licensed.boards ++ duplicate 251 45 MMC3Licensed.boards

end Lemurs.NES.Boards
