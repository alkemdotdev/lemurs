import Lemurs.NES.Boards.Nintendo

/-! # Boards that homebrew projects designed, and copiers -/
namespace Lemurs.NES.Boards
open Syntax

/-! ## Flash memory

A program that runs from RAM can rewrite the chip that holds it. It writes a few
fixed bytes to fixed addresses, and then the command. Every command takes effect
at once here. The real chip needs some microseconds for a byte and some
milliseconds for a sector, and programs read until two answers agree. -/

/-- One kind of flash chip, and the register that follows its commands. The
next register shows that the chip answers with its numbers instead of data. -/
structure Flash where
  step : Nat
  maker : Nat
  device : Nat
  /-- The chip erases sectors of `2 ^ sector` bytes. -/
  sector : Nat
  /-- The address lines that a command decodes. -/
  lines : Nat

/-- SST39SF040 by Microchip, 512 KiB in sectors of 4 KiB. -/
def sst39 (step : Nat) : Flash := { step, maker := 0xbf, device := 0xb7, sector := 12, lines := 0x7fff }
/-- A29040B by AMIC, 512 KiB in sectors of 64 KiB. -/
def amic29 (step : Nat) : Flash := { step, maker := 0x37, device := 0x86, sector := 16, lines := 0x7ff }

namespace Flash
/-- A RAM of two bytes holds the numbers of the maker and the device. -/
def power (f : Flash) : List Action := [.poke .inner 0 f.maker, .poke .inner 1 f.device]

/-- A bank of the chip, or its numbers at every even and odd address. -/
def window (f : Flash) (start shift : Nat) (bank : Expr) : Window :=
  ⟨start, shift, .pick (r (f.step + 1)) (.bank .inner 0 0) (.bank .prg bank)⟩

/-- A write reaches the chip at this offset. -/
def write (f : Flash) (offset : Expr) : List Action :=
  let at_ := fun (place value : Nat) ↦
    ((offset &&& f.lines).is ((place &&& f.lines : Nat) : Expr)).both (data.is value)
  let goes := fun (n : Nat) ↦ [set f.step n]
  let first := fun (n : Nat) ↦ when (at_ 0x5555 0xaa) (goes n) (goes 0)
  let second := fun (n : Nat) ↦ when (at_ 0x2aaa 0x55) (goes n) (goes 0)
  let numbers := fun (on : Nat) ↦ set (f.step + 1) on :: goes 0
  [when ((data.is 0xf0).both ((r f.step).isNot 6)) (numbers 0)
    (cases (r f.step) [
      (0, [first 1]), (1, [second 2]),
      (2, [when (at_ 0x5555 0x80) (goes 3) [when (at_ 0x5555 0x90) (numbers 1)
        [when (at_ 0x5555 0xa0) (goes 6) (goes 0)]]]),
      (3, [first 4]), (4, [second 5]),
      (5, [when (data.is 0x30)
        [.fill .prg ((offset >>> f.sector) <<< f.sector) ((1 <<< f.sector : Nat) : Expr) 0xff]
        [when (at_ 0x5555 0x10) [.fill .prg 0 (Expr.banks .prg 11 <<< 11) 0xff]]] ++ goes 0)]
      -- A programmed bit turns from 1 to 0. Only an erased sector has ones again.
      (.poke .prg offset (.peek .prg offset &&& data) :: goes 0))]
end Flash

/-! ## Boards with pattern RAM -/

/-- Four simple boards in one. The program first picks one of four registers at
$5000 and then writes its value anywhere in the ROM. Registers 1 to 4 hold the
pattern bank, the inner bank, the mode and the outer bank. -/
def action53 : Board where
  name := "Action 53"
  source := "https://www.nesdev.org/wiki/Action_53_mapper"
  cpu := [workRam, prg 0x8000 14 (bank 0), prg 0xc000 14 (bank 1)]
  ppu := [chr 0 13 (r 1)]
  names := pickNames ((r 3).bit 1) (pickNames ((r 3).bit 0) stacked sideBySide) (single ((r 3).bit 0))
  legacyPatterns := 0x8000
  -- Only the last 16 KiB at $C000 are certain at power-on.
  power := [set 4 0xff]
  write := [when (.addrIn 0x5000 0x5fff) [set 0 (data &&& 0x81)]] ++
    onRom (cases (r 0) [
      (0x00, set 1 (data &&& 3) :: oneScreen), (0x01, set 2 (data &&& 15) :: oneScreen),
      (0x80, [set 3 (data &&& 0x3f)]), (0x81, [set 4 data])])
where
  /-- With one screen, bit 4 of both bank registers selects it, as on AxROM. -/
  oneScreen := [when ((r 3).bit 1).not [set 3 ((r 3).withBits 0 1 (data >>> 4))]]
  /-- The 16 KiB bank in the lower or upper half. The mode says how many bits come
  from the inner bank. A fixed half takes all but the last from the outer bank. -/
  bank (half : Nat) : Expr :=
    let outer := (r 4 <<< 1) ||| (half : Expr)
    let inner := .pick ((r 3).bit 3) (r 2) ((r 2 <<< 1) ||| (half : Expr))
    let mask := ((2 : Expr) <<< (r 3).bits 4 2) - 1
    .pick (((r 3).bits 2 2).is ((2 + half : Nat) : Expr)) outer (((inner ^^^ outer) &&& mask) ^^^ outer)

/-- One latch selects 16 KiB of program and 8 KiB of pattern RAM. -/
def cufrom : Board where
  name := "RET-CUFROM"
  source := "https://www.nesdev.org/wiki/INES_Mapper_029"
  cpu := [workRam, prg 0x8000 14 (r 0 >>> 2), prg 0xc000 14 (lastPrg 14)]
  ppu := [chr 0 13 (r 0 &&& 3)]
  names := sideBySide
  legacyPatterns := 0x8000
  alwaysWork := true
  write := onRom [set 0 (data &&& 0x1f)]

/-- UNROM with 32 KiB of pattern RAM. Most carts hold a flash chip that the game
rewrites to save. Submapper 0 has that chip if the header asks for a battery,
and bus conflicts if not. -/
def unrom512 (submapper : Nat) : Board where
  name := "UNROM 512"
  source := "https://www.nesdev.org/wiki/UNROM_512"
  cpu := [workRam, flash.window 0x8000 14 bank, flash.window 0xc000 14 (lastPrg 14)]
  ppu := [chr 0 13 ((r 0).bits 5 2)]
  names := tables 0
  upper := tables 4
  legacyPatterns := 0x8000
  innerBytes := 2
  power := flash.power
  write := onRom (match submapper with
    | 0 => [when (.pin .battery) flashable [set 0 (data &&& .peek .prg offset)]]
    | 2 => [set 0 data]
    | 3 => [when high [set 0 data]]
    | 4 => when high [] [set 3 data] :: flashable
    | _ => flashable)
  conflicts := submapper == 2
where
  flash := sst39 1
  high := Expr.addr.atLeast 0xc000
  /-- A ROM above 512 KiB also takes the two bits that select patterns. The page does
  not mention such a board, but an image of 2 MiB needs it. -/
  bank := r 0 &&& 127
  offset : Expr := (addr &&& 0x3fff) ||| (Expr.pick high (lastPrg 14) bank <<< 14)
  /-- Register 3 holds the lights of submapper 4. -/
  flashable := [when high [set 0 data] [when (.pin .battery) (flash.write offset)]]
  /-- Solder pads arrange the name tables. One setting replaces the console's RAM
  with the last 8 KiB of the pattern RAM, which also answers from $3000. -/
  tables (first : Nat) : List Source :=
    let cartridge := (List.range 4).map fun i ↦
      .bank .chrRam ((.banks .chrRam 13 - 1) * 8 + ((first + i : Nat) : Expr))
    if submapper == 3 then pickNames ((r 0).bit 7) sideBySide stacked else
    pickNames (.pin .fourScreen)
      (pickNames (.pin .vertical) cartridge (single ((r 0).bit 7)))
      (pickNames (.pin .vertical) sideBySide stacked)

/-- Eight banks of 4 KiB, as in a file of NES music. -/
def nsfSubset : Board where
  name := "NSF subset"
  source := "https://www.nesdev.org/wiki/INES_Mapper_031"
  cpu := workRam :: (List.range 8).map fun i ↦ prg (0x8000 + 0x1000 * i) 12 (r i)
  names := wiredNames
  power := [set 7 0xff]
  write := [when (.addrIn 0x5000 0x5fff) [.setAt 0 addr 8 data]]

/-- A console RAM chip of 2 KiB holds both the patterns and the name tables. A
wire to one of four PPU address lines splits it. -/
def magicFloor : Board where
  name := "Magic Floor"
  source := "https://www.nesdev.org/wiki/INES_Mapper_218"
  cpu := [workRam, prg 0x8000 15 0]
  ppu := (List.range 8).map fun i ↦ ⟨0x400 * i, 10, wire (0x400 * i)⟩
  names := (List.range 4).map fun i ↦ wire (0x2000 + 0x400 * i)
  upper := (List.range 4).map fun i ↦ wire (0x3000 + 0x400 * i)
where
  wire (at_ : Nat) : Source :=
    let line := fun (n : Nat) ↦ page ((at_ >>> n &&& 1 : Nat) : Expr)
    .pick (.pin .fourScreen) (.pick (.pin .vertical) (line 13) (line 12))
      (.pick (.pin .vertical) (line 10) (line 11))

/-- Flash memory and 32 KiB of RAM for the PPU. One register selects 32 KiB of
program, 8 KiB of patterns and 8 KiB of name tables. A read of the register
stores the open bus.

An image with a pattern ROM is a translation that shares the number. Its chip
banks like an MMC1 and takes each value in one write. Registers 4 to 7 hold the
control, both pattern banks and the program bank. -/
def gtrom : Board where
  name := "GTROM"
  source := "https://www.nesdev.org/wiki/GTROM"
  cpu := [⟨0x6000, 13, .pick rom (.bank .work 0) .nothing⟩,
    flash.window 0x8000 14 (program 0), flash.window 0xc000 14 (program 1)]
  ppu := [chr 0x0000 12 (patterns 0), chr 0x1000 12 (patterns 1)]
  names := tables 0
  upper := tables 4
  innerBytes := 2
  alwaysPatterns := 0x8000
  power := set 4 0x0c :: flash.power
  write := [when rom
    (onRom (cases ((addr >>> 13) &&& 3) [
      (0, [set 4 data]), (1, [set 5 data]), (2, [set 6 data]), (3, [set 7 (data &&& 15)])]))
    [when register [set 0 data] (onRom (flash.write (((r 0 &&& 15) <<< 15) ||| (addr &&& 0x7fff))))]]
  read := [⟨rom.not.both register, .openBus, [set 0 .openBus]⟩]
where
  rom : Expr := .pin .chrRom
  flash := sst39 1
  /-- $5000 to $5FFF and $7000 to $7FFF. -/
  register := (addr &&& 0xd000).is 0x5000
  program (half : Nat) : Expr :=
    let fixed := if half == 0 then 0 else lastPrg 14
    .pick rom
      (.pick ((r 4).bit 3) (.pick ((r 4).bit 2 ^^^ (half : Expr)) (r 7) fixed)
        ((r 7 &&& 14) ||| (half : Expr)))
      (((r 0 &&& 15) <<< 1) ||| (half : Expr))
  patterns (half : Nat) : Expr :=
    .pick rom (.pick ((r 4).bit 4) (r (5 + half)) ((r 5 &&& 0xfe) ||| (half : Expr)))
      (((r 0).bit 4 <<< 1) ||| (half : Expr))
  tables (first : Nat) : List Source := pickNames rom
    (pickNames ((r 4).bit 1) (pickNames ((r 4).bit 0) stacked sideBySide) (single ((r 4).bit 0)))
    ((List.range 4).map fun i ↦ .bank .chrRam (((r 0).bit 5 <<< 3) + ((16 + first + i : Nat) : Expr)))

/-- The address, and not the value, of a write sets the registers of this board. It
banks a flash chip for the high score and clocks an MMC3 counter. A second model
adds a music player at $6000, which is left out. -/
def haratyler : Board where
  name := "Haratyler HG"
  source := "https://www.nesdev.org/wiki/NES_2.0_Mapper_451"
  cpu := (List.range 4).map fun i ↦ flash.window (0x8000 + 0x2000 * i) 13 (bank i)
  ppu := [chr 0 13 ((r 0).bit 0)]
  names := pickNames (r 3) stacked sideBySide
  innerBytes := 2
  power := flash.power
  write := onRom (flash.write ((addr &&& 0x1fff) ||| (selected <<< 13)) ++ cases (addr >>> 13) [
    (5, [set 3 (addr.bit 0)]),
    (6, [.send .a12Counter 0 (addr - 1 &&& 0xff), .send .a12Counter 1 0,
      when ((addr &&& 0xff).is 0xff) [.send .a12Counter 2 0] [.send .a12Counter 3 0]]),
    (7, [set 0 (addr &&& 3)])])
  parts := [.a12Counter]
where
  flash := amic29 1
  /-- Banks $00 and $30 never move. -/
  bank (slot : Nat) : Expr :=
    let moving := ((r 0).bit 1 <<< 3) ||| (r 0).bit 0
    if slot % 3 == 0 then ((16 * slot : Nat) : Expr) else ((16 * slot : Nat) : Expr) ||| moving
  selected : Expr := (List.range 3).foldl (fun rest (i : Nat) ↦
    .pick (((addr >>> 13) &&& 3).is (i : Expr)) (bank i) rest) (bank 3)

/-! ## Copiers

A copier loads a game from a disk into RAM and then plays the part of its board.
The images come from those disks. All models share a latch whose mode names a
Nintendo board. Register 0 holds the latch, 1 the mode, 2 the switch of the
program registers 8 to 11, and 3 the 8 KiB pattern bank. -/
namespace Copier

/-- The value next to the number that `e` has, or `other`. -/
def choose (e : Expr) (arms : List (Nat × Expr)) (other : Expr) : Expr :=
  arms.foldr (fun (n, x) rest ↦ .pick (e.is (n : Expr)) x rest) other

/-- Bits 5 to 7 hold the kind of latch and bit 4 a mirroring bit. Address line 1
is in bit 1 and line 0 in bit 0. -/
def setMode : List Action := [set 1 ((data &&& 0xf0) ||| (addr &&& 3))]
def startMode (latch : Nat) : Action :=
  set 1 (((latch <<< 5 ||| 3 : Nat) : Expr) ||| (.pick (.pin .vertical) 0 0x10 : Expr))
def kind : Expr := (r 1).bits 5 3
/-- The program rejects writes, and the latch listens instead. -/
def locked : Expr := (r 1).bit 1
def names : List Source :=
  pickNames ((r 1).bit 0) (pickNames ((r 1).bit 4) stacked sideBySide) (single ((r 1).bit 4))

/-- The 8 KiB bank that the latch puts in one of four windows. Bung and Venus
gave the last two kinds another meaning than Front Fareast. -/
def latched (bung : Bool) (slot : Nat) : Expr :=
  let low := slot % 2
  let wide := fun (bank : Expr) ↦ (bank <<< 1) ||| (low : Expr)
  let pair := fun (first second : Expr) ↦ if slot < 2 then first else second
  let last := ((12 + slot : Nat) : Expr)
  choose kind ([
    (0, pair (wide (r 0 &&& 7)) last), (1, pair (wide ((r 0).bits 2 4)) last),
    (2, pair (wide (r 0 &&& 15)) ((28 + slot : Nat) : Expr)),
    (3, pair ((30 + low : Nat) : Expr) (wide (r 0 &&& 15))),
    (4, ((r 0).bits 4 2 <<< 2) ||| (slot : Expr))] ++
    if !bung then [] else
      let half := if slot == 0 then r 0 &&& 15 else r 0 >>> 4
      let pairs := if slot == 0 then r 0 &&& 14 else (r 0 >>> 4) ||| 1
      [(6, pair half last), (7, pair pairs last)]) last

/-- The 8 KiB pattern bank. `free` says that the latch does not choose it. -/
def patterns (bung : Bool) (free : Expr) : Expr :=
  .pick free (r 3) (choose kind ([(0, 0), (2, 0), (3, (r 0).bits 4 2)] ++
    if bung then [] else [(6, r 3 &&& 1), (7, 0)]) (r 3))

def program (bank : Nat → Source) : List Window :=
  (List.range 4).map fun i ↦ ⟨0x8000 + 0x2000 * i, 13, bank i⟩
/-- Kinds 4 to 7 stand for boards with a pattern ROM. -/
def chrWritable : Expr := ((r 1).bit 7).not

/-- A write to the locked program sets the latch and one program register. -/
def setLatch : List Action :=
  [when locked [set 0 data, .setAt 8 (addr >>> 13) 4 (data >>> 2)]]

/-- Two kinds of latch on the clones leave the pattern bank alone. -/
def bungPatterns : List Action :=
  [when (locked.both ((kind.lessThan 6).either (r 2).not)) [set 3 (data &&& 3)]]

/-- Count up to zero, one step at a time. -/
def count : List Action := [set 32 ((r 32 + 1) &&& 0xffff), when (r 32).not [set 34 1]]

/-- The disk interface under the copier. Some games use its data interrupt as a
clock with a period of 1,792 master clocks, which is 149⅓ CPU cycles. -/
def diskClock : List Action :=
  [when (r 36) [set 35 (r 35 + 12), when ((r 35).atLeast 1792) [set 35 (r 35 - 1792), set 37 1]]]
def diskPorts : List (Nat × List Action) :=
  [(0x4024, [set 37 0]), (0x4025, [set 36 (data.bit 7), when (data.bit 7).not [set 35 0, set 37 0]])]
end Copier

open Copier in
/-- The Super Magic Card, which also runs the disks of the older Magic Cards.
Registers 16 to 27 hold 1 KiB pattern banks, 4 the card's mode, 5 and 6 the tiles
that the MMC4 mode saw last, and 32 to 34 the interrupt counter.

The card's own program loads a game long after power-on, when the PPU already
takes writes. Then it runs the code that an image may carry and starts the game. A
few bytes at $57E0 do the same here after three pictures. They also turn off the
APU's frame interrupt, because some games allow interrupts before they do so. Register 7 puts their
address at $FFFC until the CPU gets there. The card's menu, floppy drive and
parallel port are left out. -/
def magicCard (power : List Action) (chrInPrg : Bool := false)
    (trainerAt : Nat := 0x7000) (entry : Nat := 0x7003) : Board where
  name := "Super Magic Card"
  source := "https://www.nesdev.org/wiki/Super_Magic_Card"
  cpu := [⟨0x5000, 12, .bank .inner 0⟩, workRam ((r 4).bits 4 2)] ++ program (code 13 <| bank ·) ++
    [⟨0xf800, 11, .pick (r 7) (.bank .inner 0 0) (code 11 ((bank 3 <<< 2) ||| 3))⟩]
  ppu := (List.range 8).map fun i ↦ ⟨0x400 * i, 10, tiles (.pick ((r 4).bit 0)
    (.pick ((r 4).bit 2) (r (16 + i)) (seen i)) ((patterns false ((r 2).bit 0).not <<< 3) ||| (i : Expr)))⟩
  names := pickNames ((r 4).bit 1) Copier.names ((List.range 4).map fun i ↦ tiles (r (24 + i)))
  power := power ++ set 7 1 :: store 0x7fc [0xe0, 0x57] ++ store 0x7e0 wait ++
    [when (.pin .trainer) (store 0x7ef call) (store 0x7ef play)]
  write := [when (addr.atLeast 0x8000) (setLatch ++ [when locked [set 3 (data &&& 3)]])] ++ cases addr (diskPorts ++ [
    (0x4500, [set 4 data]), (0x4501, [set 33 0, set 34 0]),
    (0x4502, [set 32 ((r 32).withBits 0 8 data), set 34 0]),
    (0x4503, [set 32 ((r 32).withBits 8 8 data), set 33 1, set 34 0])])
    (cases (addr &&& 0xfffc) [(0x42fc, setMode), (0x43fc, [set 2 (addr &&& 3), set 3 (data &&& 3)]),
      (0x4504, [when (r 2) [.setAt 8 addr 4 (data >>> 2), set 3 (data &&& 3)]
        [.setAt 8 addr 4 (data &&& 0x3f)]])]
      [when (.addrIn 0x4510 0x451b) [.setAt 16 (addr &&& 15) 12 data]]) ++
    -- The card keeps a copy of its own registers for the menu.
    [when (.addrIn 0x4500 0x451f) [.poke .inner (addr - 0x4000) data]]
  read := [⟨addr.is 0x4500, 0x40 ||| (kind <<< 3) ||| ((r 1).bit 4 <<< 2) ||| (r 1 &&& 3), []⟩,
    ⟨addr.is 0x4501, ((r 0 &&& 0x3f) <<< 2) ||| r 2, []⟩,
    ⟨(addr.is 0x57e0).both (r 7), .mapped, [set 7 0]⟩]
  tick := [when ((r 33).both ((r 4).bit 3).not) count] ++ diskClock
  irq := (r 34).either (r 37)
  presented := [when ((r 33).both (((r 4).bit 3).both ((addr.bit 12).both (Expr.before.bit 12).not))) count]
  fetched := cases (addr &&& 0x3ff8) [
    (0x0fd8, [set 5 0]), (0x0fe8, [set 5 1]), (0x1fd8, [set 6 0]), (0x1fe8, [set 6 1])]
  innerBytes := 0x1000
  legacyWork := 0x8000
  alwaysPatterns := 0x40000
  soft := true
  trainerAt
where
  /-- Any of both program modes overrides the latch. -/
  bank (slot : Nat) : Expr := .pick ((r 2).bit 0) (latched false slot) (r (8 + slot))
  /-- The Magic Card 4M loads patterns behind the first 256 KiB of the program,
  and its games copy them to a RAM of 32 KiB. -/
  code (shift : Nat) (bank : Expr) : Source :=
    let here := .bank .prg bank locked.not
    let first : Expr := (0x40000 >>> shift : Nat)
    if chrInPrg then .pick ((Expr.pin .chrRom).both (bank.atLeast first))
      (.bank .chr (bank - first) locked.not) here else here
  tiles (bank : Expr) : Source := .bank (if chrInPrg then .chrRam else .chr) bank chrWritable
  /-- The MMC4 mode shows 4 KiB for the last tile $FD or $FE that the PPU read. -/
  seen (i : Nat) : Expr :=
    let first := 16 + i / 4 * 4 + i % 2
    (.pick (r (5 + i / 4)) (r (first + 2)) (r first) &&& 0xfc) ||| ((i % 4 : Nat) : Expr)
  store (first : Nat) (bytes : List Nat) : List Action :=
    bytes.zipIdx.map fun (byte, i) ↦ .poke .inner ((first + i : Nat) : Expr) (byte : Expr)
  /-- `LDA #$40`, `STA $4017` and `LDX #3`. Then `BIT $2002`, `BPL`, `DEX` and `BNE`
  repeat until the third picture. -/
  wait : List Nat := [0xa9, 0x40, 0x8d, 0x17, 0x40, 0xa2, 3, 0x2c, 0x02, 0x20, 0x10, 0xfb, 0xca, 0xd0, 0xf8]
  /-- `JMP ($FFFC)`. -/
  play : List Nat := [0x6c, 0xfc, 0xff]
  /-- `JSR` to the code that comes with the image. -/
  call : List Nat := [0x20, entry % 256, entry / 256] ++ play

open Copier in
/-- Magic Card 1M and 2M disks. The latch stands for one of eight boards. -/
def magicCard2M (latch : Nat) : Board :=
  magicCard [set 4 0x42, startMode latch, set 2 3]

/-- Power-on with the last 32 KiB of the program in the four registers. -/
def lastBanks : List Action :=
  (List.range 4).map fun i ↦ set (8 + i) (lastPrg 13 (3 - i))

open Copier in
/-- Magic Card 4M disks, which map the program in banks of 8 KiB. -/
def magicCard4M : Board :=
  { magicCard (chrInPrg := true) ([set 4 0x42, startMode 1] ++ lastBanks) with alwaysPatterns := 0x8000 }

open Copier in
/-- Super Magic Card disks, which also map 1 KiB pattern banks. The page does not
name their first banks, and some games expect 0 to 7. It says that the card jumps to
the first byte of the image's own code, which then starts the game. Some images
return instead, so call it. -/
def superMagicCard (trainerAt : Nat) : Board :=
  magicCard ([set 4 0x47, startMode 1] ++ lastBanks ++ (List.range 8).map fun i ↦ set (16 + i) (i : Expr))
    (trainerAt := trainerAt) (entry := trainerAt)

open Copier in
/-- The Super Game Doctor by Bung, a clone of the Magic Card 2M with a counter. A
write to $4101 starts it, and zero stops it. -/
def superGameDoctor (latch : Nat) : Board where
  name := "Super Game Doctor"
  source := "https://www.nesdev.org/wiki/NES_2.0_Mapper_561"
  cpu := workRam :: program fun i ↦
    .bank .prg (.pick (r 2) (latched true i) (r (8 + i))) locked.not
  ppu := [⟨0, 13, .bank .chr (patterns true (r 2).not) chrWritable⟩]
  names := Copier.names
  power := [startMode latch, set 2 1]
  write := [when (addr.atLeast 0x8000) (setLatch ++ bungPatterns)] ++ cases addr (diskPorts ++ [
    (0x4100, [set 32 ((r 32).withBits 0 8 data)]),
    (0x4101, [set 32 ((r 32).withBits 8 8 data), set 33 (data.isNot 0), when data.not [set 34 0]])])
    (cases (addr &&& 0xfffe) [(0x42fc, setMode), (0x42fe, setMode),
      (0x43fe, [set 2 (addr &&& 1), set 3 (data &&& 3)])])
  tick := [when (r 33) count] ++ diskClock
  irq := (r 34).either (r 37)
  alwaysPatterns := 0x8000
  soft := true

open Copier in
/-- The Turbo Game Doctor by Venus. Registers 16 to 23 hold 1 KiB pattern banks, 4
the card's mode and 12 a program address line for its 2M mode. Its counter runs
from $8000 to $FFFF and interrupts at the target in register 38. The card's own
program at $4800 is left out. -/
def turboGameDoctor (latch : Nat) : Board where
  name := "Turbo Game Doctor"
  source := "https://www.nesdev.org/wiki/NES_2.0_Mapper_562"
  cpu := workRam :: program fun i ↦ .bank .prg (.pick ((r 4).bit 7) (r (8 + i))
    (.pick (r 2) (latched true i) ((r (8 + i) &&& 15) ||| (r 12 <<< 4)))) locked.not
  ppu := (List.range 8).map fun i ↦ ⟨0x400 * i, 10, .bank .chr (.pick ((r 4).bit 6) (r (16 + i))
    ((patterns true (((r 4).bit 7).either (r 2).not) <<< 3) ||| (i : Expr))) chrWritable⟩
  names := Copier.names
  power := [startMode latch, set 2 1, set 32 0x8000]
  write := [when (addr.atLeast 0x8000) (setLatch ++ bungPatterns)] ++ cases addr [
    (0x4411, [set 4 data]),
    (0x440c, [set 38 ((r 38).withBits 8 8 data), set 34 0, set 33 (data.bit 7),
      when (data.bit 7).not [set 32 0x8000]]),
    (0x440d, [set 38 ((r 38).withBits 0 8 data), set 34 0])]
    (cases (addr &&& 0xfffe) [(0x42fc, setMode), (0x42fe, setMode),
      (0x43fe, [set 2 (addr &&& 1), set 3 (data &&& 3), set 12 (data.bit 6)])]
      [when (.addrIn 0x4400 0x4407) [.setAt 16 addr 8 data]])
  read := [⟨.addrIn 0x4400 0x4407, .regAt 16 addr 8, []⟩, ⟨addr.is 0x4411, r 4, []⟩,
    ⟨addr.is 0x440c, r 32 >>> 8, []⟩, ⟨addr.is 0x440d, r 32, []⟩,
    ⟨addr.is 0x4420, .regAt 16 (r 13) 8, []⟩]
  tick := [when ((r 33).both ((r 32).isNot 0xffff))
    [set 32 (r 32 + 1), when ((r 32).is (r 38)) [set 34 1]]]
  irq := r 34
  -- $4420 shows the bank that the PPU reads at this moment.
  presented := [set 13 ((addr >>> 10) &&& 7)]
  alwaysPatterns := 0x8000
  soft := true

/-! ## COOLGIRL

A multicart whose menu copies patterns to RAM and then asks the chip to act as
another mapper. Registers 0 to 7 hold what the menu wrote at $5000 to $5007. The
mappers share banks: 8 to 11 select 8 KiB of program (A to D on the page) and 12
to 19 select 1 KiB of patterns (A to H). Registers 20, 21 and 22 hold the layout
of the program, the layout of the patterns and the mirroring.

Each mapper follows its own page. This description leaves out the modes that the
page calls partial, which are MMC5 (code 15), J.Y. Company (13) and mapper 83
(35), the 16 KiB of work RAM for the MMC1, and writes to the flash chip, whose
commands the page does not give. -/
namespace Coolgirl
open Copier (choose)

def code : Expr := (r 6 &&& 31) ||| ((r 7).bit 6 <<< 5)
def flag (n : Nat) : Expr := (r 6).bit (5 + n)
def acts (n : Nat) : Expr := code.is (n : Expr)

/-- The 8 KiB program bank in one of four windows, before the menu's base. -/
def program (slot : Nat) : Expr :=
  let half := fun (i : Nat) ↦ (r i &&& 0xfe) ||| ((slot % 2 : Nat) : Expr)
  let whole := fun (i : Nat) ↦ (r i &&& 0xfc) ||| (slot : Expr)
  choose (r 20) [(0, half (if slot < 2 then 8 else 10)), (1, half (if slot < 2 then 10 else 8)),
    (4, r (8 + slot)), (5, r (if slot % 2 == 0 then 10 - slot else 8 + slot)),
    (6, whole 9)] (whole 8)
/-- A base moves the game and a mask limits its size, both in steps of 16 KiB. -/
def code8 (bank : Expr) : Expr :=
  (((r 0 <<< 8) ||| r 1) <<< 1) ||| (bank &&& (((r 2 &&& 0x7f) <<< 1) ^^^ 0xff))

/-- The 1 KiB pattern bank in one of eight windows. Registers 24 and 25 hold the
tiles that the MMC2 and MMC4 watch. Layout 1 follows the line of a picture. -/
def patterns (slot : Nat) : Expr :=
  let low := fun (first count : Nat) ↦
    (r first &&& ((512 - count : Nat) : Expr)) ||| ((slot % count : Nat) : Expr)
  let mmc3 := fun (slot : Nat) ↦ if slot < 4 then low (12 + slot / 2 * 2) 2 else r (12 + slot)
  let quarter := slot / 4 * 4
  choose (r 21) [(0, low 12 8), (1, (r 24 <<< 2) ||| ((slot % 4 : Nat) : Expr)), (2, mmc3 slot),
    (3, mmc3 (slot ^^^ 4)), (4, low (12 + quarter) 4),
    (5, .pick (r (24 + slot / 4)) (low (13 + quarter) 4) (low (12 + quarter) 4)),
    (6, low (12 + slot / 2 * 2) 2)]
    -- The VRC2a leaves its lowest line open.
    (.pick ((acts 24).both (flag 1)) (r (12 + slot) >>> 1) (r (12 + slot)))
def masked (bank : Expr) : Expr :=
  bank &&& ((((r 2).bit 7 <<< 8) ||| ((r 4 &&& 31) <<< 3)) ^^^ 0x1ff)

/-- Four screens use the last 8 KiB of the pattern RAM. The page does not say
where they are. TxSROM takes the page from a pattern bank. -/
def names : List Source := (List.range 4).map fun (i : Nat) ↦
  .pick ((r 7).bit 5) (.bank .chrRam ((.banks .chrRam 13 - 1) * 8 + (i : Expr)))
    (.pick ((acts 20).both (flag 0)) (page ((patterns i).bit 7))
      (.pick ((r 22).bit 1) (page ((r 22).bit 0))
        (.pick ((r 22).bit 0) (page ((i / 2 : Nat) : Expr)) (page ((i % 2 : Nat) : Expr)))))

def prg16 (bank : Expr) : Action := set 8 (bank <<< 1)
def prg32 (bank : Expr) : Action := set 8 (bank <<< 2)
def chr8 (bank : Expr) : Action := set 12 (bank <<< 3)
def mirror (kind : Expr) : Action := set 22 kind
/-- Replace four bits of register `i` at bit `first`. -/
def nibble (i first : Nat) : Action := set i ((r i).withBits first 4 data)
def quiet : Action := set 35 0

/-- The menu's registers. Bit 7 of the last one closes them. -/
def menu : List Action := .setAt 0 addr 8 data :: cases (addr &&& 7) [
  (3, [set 12 ((r 12).withBits 3 5 data), set 20 (data >>> 5)]), (4, [set 21 (data >>> 5)]),
  (5, [set 12 ((r 12).withBits 8 1 (data >>> 7)), set 8 ((r 8).withBits 1 5 (data >>> 2))]),
  (7, [mirror (data.bits 3 2)])]

/-- Writes that set the eight pattern banks in halves of four bits, as `offset`
counts them from the first one. -/
def patternHalves (offset high : Expr) : List Action :=
  let now := .regAt 12 (offset >>> 1) 8
  [.setAt 12 (offset >>> 1) 8 (.pick high ((now &&& 15) ||| (data <<< 4)) ((now &&& 0x1f0) ||| (data &&& 15)))]

/-- Serial writes of the MMC1. Register 31 shifts a one to its end after four of
them. Register 28 finds the second write of an instruction, which can reset the
port but brings no bit. -/
def mmc1 : List Action :=
  let value := (r 31 >>> 1) ||| (data.bit 0 <<< 4)
  let finish := cases ((addr >>> 13) &&& 3) [
    (0, [mirror (value.bits 0 2 ^^^ 2), set 21 (value.bit 4 <<< 2),
      set 10 (.pick (value.bit 2) 0xfe 0),
      set 20 (.pick (value.bit 3) (value.bit 2).not 7)]),
    (1, [set 12 (value <<< 2)]), (2, [set 16 (value <<< 2)]), (3, [prg16 (value &&& 15)])]
  [when (data.bit 7) [set 31 0x10, set 20 0, set 10 0xfe]
    [when ((Expr.cycle - r 28).isNot 1)
      [when ((r 31).bit 0) (finish ++ [set 31 0x10]) [set 31 value]]], set 28 .cycle]

/-- MMC3 and its relatives. Flags select TxSROM, mapper 189 and mapper 206. -/
def mmc3 : List Action := cases (addr &&& 0xe001) [
  (0x8000, set 26 data :: [when (flag 2).not [set 21 (2 ||| data.bit 7),
    when (flag 1).not [set 20 (4 ||| data.bit 6)]]]),
  (0x8001, [when ((r 26 &&& 7).lessThan 2) [.setAt 12 (r 26 <<< 1) 4 data]
    [when ((r 26 &&& 7).lessThan 6) [.setAt 16 (r 26 - 2) 4 data]
      [when (flag 1).not [.setAt 8 (r 26) 2 data]]]]),
  (0xa000, [when ((flag 2).either (flag 0)).not [mirror (data.bit 0)]])] ++
  [when (flag 2).not (cases (addr &&& 0xe001) [(0xc000, MMC3.counter 0), (0xc001, MMC3.counter 1),
    (0xe000, MMC3.counter 2), (0xe001, MMC3.counter 3)])]

/-- Two address lines name a register of the VRC2 and VRC4. Flags 2 and 0 say how
the board wires them. -/
def vrcPort : Expr :=
  let port := fun (low high : List Nat) ↦
    let line := fun (ns : List Nat) ↦ ns.foldl (fun e n ↦ .either e (addr.bit n)) (0 : Expr)
    line low ||| (line high <<< 1)
  choose ((flag 2 <<< 1) ||| flag 0) [(0, port [1, 6] [2, 7]), (1, port [1] [0]),
    (2, port [0, 2] [1, 3])] (port [1, 3] [0, 2])
def vrc4 : List Action := cases (addr >>> 12) [
  (8, [set 8 (data &&& 31)]), (10, [set 9 (data &&& 31)]),
  (9, [when (vrcPort.bit 1) [set 20 (4 ||| data.bit 1)] [mirror (data &&& 3)]]),
  (15, cases vrcPort [(0, [nibble 33 0]), (1, [nibble 33 4]),
    (2, [quiet, set 36 341, set 37 (data.bit 0), set 34 (data.bit 1), set 39 (data.bit 2),
      when (data.bit 1) [set 32 (r 33)]]), (3, [quiet, set 34 (r 37)])])]
  [when (addr.atLeast 0xb000) (patternHalves ((((addr >>> 12) - 11) <<< 2) ||| vrcPort) (vrcPort.bit 0))]

/-- Mapper 18 counts down in 16, 12, 8 or 4 bits. Register 36 holds the mask. -/
def ss88006 : List Action :=
  let port := addr &&& 0xf003
  cases port [(0x8000, [nibble 8 0]), (0x8001, [nibble 8 4]), (0x8002, [nibble 9 0]),
    (0x8003, [nibble 9 4]), (0x9000, [nibble 10 0]), (0x9001, [nibble 10 4]),
    (0xe000, [nibble 33 0]), (0xe001, [nibble 33 4]), (0xe002, [nibble 33 8]), (0xe003, [nibble 33 12]),
    (0xf000, [quiet, set 32 (r 33)]),
    (0xf001, [quiet, set 34 (data.bit 0), set 36 (.pick (data.bit 3) 0xf
      (.pick (data.bit 2) 0xff (.pick (data.bit 1) 0xfff 0xffff)))]),
    (0xf002, [mirror (.pick (data.bit 1) (data &&& 3) (data.bit 0).not)])]
    [when (.addrIn 0xa000 0xdfff) (patternHalves ((((addr >>> 12) - 10) <<< 2) ||| (addr &&& 3)) (addr.bit 0))]

def writes : List Action := cases code [
  (1, [when ((flag 0).both (addr.lessThan 0xa000)) [mirror (2 ||| data.bit 4)]
    [prg16 (data &&& 31), when (flag 1) [chr8 (data.bits 5 2), mirror (2 ||| data.bit 7)]]]),
  (2, [chr8 (data &&& 31)]),
  (3, [prg16 (data &&& 7), chr8 (data >>> 4), mirror (data.bit 3).not]),
  (4, [when (addr.lessThan 0xc000) [prg16 (data &&& 31), mirror (data.bit 7).not]]),
  (5, [prg16 (data.bits 4 3)]), (7, ss88006),
  (8, [prg32 (data &&& 15), when (flag 0).not [mirror (2 ||| data.bit 4)]]),
  (9, [prg32 (addr.bits 7 4), chr8 (((addr &&& 15) <<< 2) ||| (data &&& 3)), mirror (addr.bit 13)]),
  (10, [prg32 (data &&& 3), chr8 (data >>> 4)]), (11, [prg32 (data.bits 4 2), chr8 (data &&& 3)]),
  (14, cases (addr &&& 0xf007) [(0x8000, [set 8 data]), (0xa000, [set 9 data]),
    (0x9000, [set 20 (4 ||| data.bit 7)]),
    (0x9001, [mirror (.pick (data.bit 6) 2 (data.bit 7))]), (0x9003, [quiet, set 34 (data.bit 7)]),
    (0x9004, [quiet, set 32 (r 33)]), (0x9005, [set 33 ((r 33).withBits 8 8 data)]),
    (0x9006, [set 33 ((r 33).withBits 0 8 data)])]
    [when ((addr &&& 0xf000).is 0xb000) [.setAt 12 addr 8 data]]),
  (16, mmc1),
  (17, cases (addr >>> 12) [(10, [set 8 ((data &&& 15) <<< flag 0)]), (11, [set 12 ((data &&& 31) <<< 2)]),
    (12, [set 13 ((data &&& 31) <<< 2)]), (13, [set 16 ((data &&& 31) <<< 2)]),
    (14, [set 17 ((data &&& 31) <<< 2)]), (15, [mirror (data.bit 0)])]),
  (18, [chr8 (data &&& 15), when (flag 0) [prg16 (data.bits 4 3), mirror (2 ||| data.bit 7)]
    [prg16 (data >>> 4)]]),
  (19, cases (addr >>> 12) [(8, [nibble 33 0]), (9, [nibble 33 4]), (10, [nibble 33 8]),
    (11, [nibble 33 12]), (13, [quiet, set 34 (r 37)]), (15, [prg16 (data &&& 7)]),
    (12, [quiet, set 37 (data.bit 0), set 34 (data.bit 1), set 36 (data.bit 2),
      when (data.bit 1) [set 32 (r 33)]])]),
  (20, mmc3),
  (21, cases (addr &&& 0xe001) [(0x8000, [set 26 (data &&& 7)]), (0xe000, [mirror (data.bit 0)]),
    (0xa000, [when ((r 26).lessThan 2) [.setAt 8 (r 26) 2 data]
      [when ((r 26).lessThan 4) [.setAt 12 (r 26 <<< 1) 4 data] [.setAt 16 (r 26) 4 data]]])]),
  (22, cases (addr &&& 0xe003) ([(0x8000, [set 8 (data &&& 63), when (flag 0).not [mirror (data.bit 6)]]),
    (0x8001, [set 9 (data &&& 63)]), (0x8002, [set 12 (data <<< 1)]), (0x8003, [set 14 (data <<< 1)])])
    [when (.addrIn 0xa000 0xbfff) [.setAt 16 addr 4 data],
     when (flag 0) (cases (addr &&& 0xe003) [(0xc000, [.send .a12Counter 0 (data ^^^ 0xff)]),
      (0xc001, MMC3.counter 1), (0xc002, MMC3.counter 3), (0xc003, MMC3.counter 2),
      (0xe000, [mirror (data.bit 6)])])]),
  (23, cases (addr &&& 0xe003) [(0x8000, [chr8 (data &&& 15)]), (0xe000, [set 29 (data &&& 15), set 30 1]),
    (0xe001, [mirror (data.bit 3)]),
    (0xe002, [set 34 (data.bit 1), when (data.bit 1).not [quiet, set 32 0]])]),
  (24, vrc4),
  (25, [when (addr.lessThan 0xa000) [set 26 (data &&& 15)] [when (addr.lessThan 0xc000)
    (cases (r 26) [(8, [set 29 (data &&& 63), set 30 (data.bit 6).not]), (12, [mirror (data &&& 3)]),
      (13, [quiet, set 34 (data.bit 7), set 37 (data.bit 0)]),
      (14, [set 32 ((r 32).withBits 0 8 data)]), (15, [set 32 ((r 32).withBits 8 8 data)])]
      [when ((r 26).lessThan 8) [.setAt 12 (r 26) 8 data] [.setAt 8 (r 26 - 9) 3 (data &&& 63)]])]]),
  (26, cases (addr >>> 12) [(8, [set 8 (data &&& 31)]), (10, [set 9 (data &&& 31)]),
    (9, [mirror (data.bit 0), set 20 (4 ||| data.bit 1)]), (11, [.setAt 12 addr 8 data])]),
  (29, [prg32 (r 27)]),
  (34, cases (addr >>> 12) [(8, [set 8 (data &&& 15)]), (10, [set 9 (data &&& 15)]), (12, [set 10 (data &&& 15)]),
    (9, [mirror (data.bit 0), set 12 ((r 12).withBits 6 1 (data >>> 1)), set 16 ((r 16).withBits 6 1 (data >>> 2))]),
    (14, [nibble 12 2]), (15, [nibble 16 2])]),
  (36, cases (addr &&& 0xf800) [(0x8800, [set 12 (data <<< 1)]), (0x9800, [set 14 (data <<< 1)]),
    (0xa800, [set 16 (data <<< 1)]), (0xb800, [set 18 (data <<< 1)]), (0xe800, [mirror (data &&& 3)]),
    (0xc800, [set 36 (r 36).not, when (r 36) [set 32 ((r 32).withBits 8 8 data)] [set 32 ((r 32).withBits 0 8 data)]]),
    (0xd800, [set 34 (data.bit 4), set 36 0]), (0xf800, [prg16 (data &&& 15)])]
    [when (addr &&& 0x0800).not [quiet]]),
  (37, [prg16 (data.bits 4 3), chr8 ((data.bit 7 <<< 3) ||| (data &&& 7)), mirror (2 ||| data.bit 3)])]

/-- Some boards decode addresses below the program. -/
def lowWrites : List Action := cases code [
  -- Mapper 163 has the 32 KiB bank in register 27 and its mode in 26.
  (6, (cases (addr &&& 0xff00) [
    (0x5000, [set 27 ((r 27).withBits 0 4 swapped), set 21 (data.bit 7)]),
    (0x5200, [set 27 ((r 27).withBits 4 2 swapped)]), (0x5300, [set 26 data]),
    (0x5100, [when (addr.bit 0) [set 23 (r 23 ^^^ r 38)] [set 23 (data.bit 2), set 38 (swapped.bit 0)]])]) ++
    [set 9 ((r 27 ||| .pick ((r 26).bit 2) 0 3) <<< 2)]),
  (12, [when work [chr8 ((data.bit 0 <<< 1) ||| data.bit 1)]]),
  (20, [when (flag 1) [prg32 ((data ||| (data >>> 4)) &&& 3)]]),
  (27, [when port [prg32 (data.bit 3), chr8 (data &&& 7)]]),
  (28, [when port [prg32 (data.bit 2), chr8 (data &&& 3)]]),
  (29, [when ((addr &&& 0xe200).is 0x4200) [chr8 (data &&& 15)], when port (cases (addr &&& 3) [
    (0, [when (r 38) [set 27 (r 27 + 1 &&& 3)] [set 27 (.pick (r 36) (r 26 ^^^ 3) (r 26))]]),
    (1, [set 36 (data.bit 4)]), (2, [set 26 (data.bits 4 2)]), (3, [set 38 (data.bit 4)])])]),
  (31, [when work [set 12 ((data &&& 7) <<< 2), set 16 ((data.bits 4 3 ||| 4) <<< 2)]]),
  (32, [when (addr.atLeast 0x7000) [prg32 (data &&& 3), chr8 (data.bits 2 2)]])]
where
  work := addr.atLeast 0x6000
  port := (addr &&& 0xe100).is 0x4100
  swapped : Expr := .pick (r 26 &&& 1) ((data &&& 0xfc) ||| data.wires [0, 1]) data

/-- The interrupt counters. Register 32 counts, 33 reloads, 34 enables, 35 holds the
request, and 36 to 39 hold the mode. -/
def clocks : List Action := [when (r 34) (cases code [
  (7, [when (r 32 &&& r 36).not [set 35 1],
    set 32 ((r 32 &&& (r 36 ^^^ 0xffff)) ||| (r 32 - 1 &&& r 36))]),
  (14, [when (r 32) [set 32 (r 32 - 1), when (r 32).not [set 35 1]]]),
  (19, [when (r 36)
    [when ((r 32 &&& 0xff).is 0xff) [set 35 1, set 32 ((r 32 &&& 0xff00) ||| (r 33 &&& 0xff))] [set 32 (r 32 + 1)]]
    [when ((r 32).is 0xffff) [set 35 1, set 32 (r 33)] [set 32 (r 32 + 1)]]]),
  (23, [set 32 (r 32 + 1 &&& 0x7fff), set 35 ((r 32).atLeast 0x6000)]),
  (24, [when (r 39).not [set 36 (r 36 - 3)], when ((r 39).either ((r 36 - 1).atLeast 341))
    [when (r 39).not [set 36 (r 36 + 341)],
      when ((r 32).is 0xff) [set 32 (r 33), set 35 1] [set 32 (r 32 + 1)]]]),
  (25, [when ((r 32).not.both (r 37)) [set 35 1], set 32 (r 32 - 1 &&& 0xffff)]),
  (36, [when (r 32).not [set 35 1, set 34 0], set 32 (r 32 - 1 &&& 0xffff)])])]

def start : List Action := clear (List.range 40) ++ [set 9 0xfd, set 10 0xfe, set 11 0xff, set 31 0x10,
  .send .a12Counter 2 0] ++ (List.range 8).map fun i ↦ set (12 + i) (i : Expr)
end Coolgirl

open Coolgirl in
/-- The COOLGIRL multicart, which stands in for about thirty boards. -/
def coolgirl : Board where
  name := "COOLGIRL"
  source := "https://www.nesdev.org/wiki/NES_2.0_Mapper_342"
  -- Mapper 42 and the FME-7 show program memory at $6000, in register 29.
  cpu := ⟨0x6000, 13, .pick (r 30) (.bank .prg (code8 (r 29)))
      (.pick ((r 7).bit 0) (.bank .work (r 5 &&& 3)) .nothing)⟩ ::
    (List.range 4).map fun i ↦ prg (0x8000 + 0x2000 * i) 13 (code8 (program i))
  ppu := (List.range 8).map fun i ↦
    ⟨0x400 * i, 10, .bank .chr (masked (patterns i)) ((r 7).bit 1)⟩
  names := Coolgirl.names
  power := start
  reset := start
  write := [when (addr.atLeast 0x8000) writes
    [when (((r 7).bit 7).not.both (.addrIn 0x5000 0x5fff)) menu lowWrites]]
  read := [⟨(acts 6).both ((addr &&& 0xf300).is 0x5100), (r 23).not <<< 2, []⟩,
    ⟨(acts 29).both ((addr &&& 0xe100).is 0x4100), (.openBus &&& 0xcf) ||| (r 27 <<< 4), []⟩]
  tick := clocks
  irq := r 35
  -- The MMC2 wants the exact row of the lower table. The MMC4 takes all eight.
  fetched := [when (acts 17) (cases (addr &&& (.pick ((flag 0).either (addr.bit 12)) 0x3ff8 0x3fff)) [
    (0x0fd8, [set 24 0]), (0x0fe8, [set 24 1]), (0x1fd8, [set 25 0]), (0x1fe8, [set 25 1])])]
  presented := [when ((acts 6).both ((addr.bit 13).both (Expr.before.bit 13).not)) [set 24 (addr.bit 9)]]
  parts := [.a12Counter]

/-- The submapper of a copier image names the kind of latch. -/
private def perLatch (mapper : Nat) (board : Nat → Board) : List Entry :=
  (List.range 8).map fun n ↦ { mapper, submappers := [n], board := board n }

def Homebrew.boards : List Entry := [
  { mapper := 8, board := magicCard2M 4 },
  { mapper := 12, submappers := [1], board := magicCard4M },
  { mapper := 17, submappers := [0], board := superMagicCard 0x7000 },
  { mapper := 17, submappers := [1], board := superMagicCard 0x5d00 },
  { mapper := 17, submappers := [2], board := superMagicCard 0x5e00 },
  { mapper := 17, submappers := [3], board := superMagicCard 0x5f00 },
  { mapper := 28, board := action53 },
  { mapper := 29, board := cufrom },
  { mapper := 30, submappers := [0], board := unrom512 0 },
  { mapper := 30, submappers := [1], board := unrom512 1 },
  { mapper := 30, submappers := [2], board := unrom512 2 },
  { mapper := 30, submappers := [3], board := unrom512 3 },
  { mapper := 30, submappers := [4], board := unrom512 4 },
  { mapper := 31, board := nsfSubset },
  { mapper := 111, board := gtrom },
  { mapper := 218, board := magicFloor },
  { mapper := 342, board := coolgirl },
  { mapper := 451, board := haratyler }] ++
  perLatch 6 magicCard2M ++ perLatch 561 superGameDoctor ++ perLatch 562 turboGameDoctor

end Lemurs.NES.Boards
