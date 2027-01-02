import Lemurs.NES.Boards.Nintendo

/-!
# NES 2.0 mappers 343 to 421: plain latches and disk game conversions

Many of these boards hold several games. An outer register picks the game and
returns to its first value on reset, which brings the menu back.
-/
namespace Lemurs.NES.Boards
open Syntax
namespace Extended343

/-- 8 KiB of patterns that a board can protect from writes. -/
def patterns (bank : Expr := 0) (writable : Expr := 1) : List Window :=
  [⟨0, 13, .bank .chr bank writable⟩]

/-- One bank in both halves, or the 32 KiB around it if `wide` holds. -/
def nromHalves (wide bank : Expr) : Expr × Expr := (halfBank bank wide 0, halfBank bank wide 1)

/-- Pick both halves at once. -/
def pickHalves (c : Expr) (a b : Expr × Expr) : Expr × Expr := (.pick c a.1 b.1, .pick c a.2 b.2)

/-- A board without a mapper chip. It latches the address or the data of a write
to the ROM. `horizontal` selects the mirroring. -/
def latched (number : Nat) (name : String) (banks : Expr × Expr) (horizontal : Expr)
    (write : List Action := [set 0 addr]) (ppu : List Window := patterns)
    (low : Window := workRam) (conflicts : Bool := false) : Board where
  name := name
  source := wiki number
  cpu := [low, prg 0x8000 14 banks.1, prg 0xc000 14 banks.2]
  ppu := ppu
  names := switchedNames horizontal.not
  write := onRom write
  reset := clear [0, 1, 2]
  conflicts := conflicts

/-! ## Address and data latches -/

/-- Kaiser's conversion of Zanac. Two addresses choose one of two 32 KiB banks. -/
def ks7012 : Board where
  name := "Kaiser KS-7012"
  source := wiki 346
  cpu := [workRam, prg 0x8000 15 (r 0)]
  names := wiredNames
  power := [set 0 1]
  reset := [set 0 1]
  write := cases addr [(0xe0a0, [set 0 0]), (0xee36, [set 0 1])]

/-- The 14-in-1 latches the address. It runs UNROM games and both NROM sizes. -/
def g146 : Board :=
  let n := r 0 &&& 0x3f
  let split := (r 0).bit 6
  latched 349 "BMC-G-146" (pickHalves ((r 0).bit 11) (n ||| split, n ||| 7)
    (nromHalves split.not n)) ((r 0).bit 7)

/-- Two data latches hold the game and the bank inside it. Register 0 is the
outer one. Only UNROM games reach the second 512 KiB and write the patterns. -/
def bmc891227 : Board :=
  let unrom := (r 0).bit 6
  let game := (r 0).bits 3 2 <<< 3
  let inner := r 1 &&& 7
  latched 350 "BMC-891227"
    (pickHalves unrom (game ||| (r 0).bit 5 <<< 5 ||| inner, game ||| (r 0).bit 5 <<< 5 ||| 7)
      (nromHalves ((r 0).bit 5) (game ||| inner)))
    ((r 0).bit 7) [.when (addr.bit 14) [set 1 data] [set 0 data]]
    (patterns (writable := unrom)) (prg 0x6000 13 1)

/-- Each press of reset shows the next NROM game. -/
def resetNrom : Board where
  name := "NROM-256 multicart (reset)"
  source := wiki 352
  cpu := [workRam, prg 0x8000 15 (r 0)]
  ppu := patterns (r 0)
  names := wiredNames
  reset := [set 0 (r 0 + 1)]

/-- Address and data form one latch. Mode 5 is for a disk game that wants ROM at
$6000. `first` is the lowest address that reaches the latch. -/
def fam250 (first : Nat) : Board :=
  let mode := (r 0).bits 0 3
  let n := (r 1).bits 0 6 ||| (r 0).bit 4 <<< 6 |||
    (if first == 0xf000 then (0 : Expr) else (r 0).bit 12 <<< 7)
  let half := (r 1).bit 7
  { latched 354 "250-in-1" (0, 0) ((r 1).bit 6)
      [when (addr.atLeast first) [set 0 addr, set 1 data]]
      (patterns (writable := ((r 0).bit 3).not))
    with cpu :=
      ⟨0x6000, 13, .pick (mode.is 5) (.bank .prg (n <<< 1 ||| half)) (.bank .work 0)⟩ ::
      (List.range 4).map fun i ↦
        let high := i / 2
        let wide := (n &&& 0xfe) <<< 1 ||| i
        prg (0x8000 + 0x2000 * i) 13 <|
          .pick (mode.is 5) (wide ||| 0xc) <|
          .pick (mode.is 1) ((if high == 1 then n ||| 7 else n) <<< 1 ||| (i % 2 : Nat)) <|
          .pick ((mode &&& 3).is 0) wide (n <<< 1 ||| .pick (mode.bit 0) (i % 2 : Nat) half) }

/-- Five switches on the cartridge choose the game. All of them off give Super
Mario Bros. its 32 KiB. The page leaves the patterns open. Each game gets 8 KiB. -/
def bit3150 : Board where
  name := "Bit Corp. 31-in-1"
  source := wiki 360
  cpu :=
    let game := Expr.pin .switches &&& 0x1f
    workRam :: halves game game.not
  ppu := patterns (.pin .switches &&& 0x1f)
  names := switchedNames ((Expr.pin .switches).bit 4).not

/-- The PC-95 computer with its program and pattern banks. The page does not
know which write selects the mirroring, so the header does. The keyboard and the
printer are not modeled. -/
def asder : Board where
  name := "Asder PC-95"
  source := wiki 365
  cpu := [workRam, prg 0x8000 13 (r 0), prg 0xa000 13 (r 1), prg 0xc000 13 (r 2),
    prg 0xe000 13 (r 3 ||| 1)]
  ppu := chrSlots fun i ↦ r (4 + i)
  names := wiredNames
  write := cases (addr >>> 13) [(4, [.setAt 0 addr 4 data]), (5, [.setAt 4 addr 8 data])]

/-- A Spanish home computer with two program chips. One screen mode takes two
pattern address lines from the last name that the PPU read, so that every pixel
has its own bit. The reset on a read of $D100 is left out. -/
def pec586 : Board :=
  let chip := (r 0).bits 4 3
  let bank := Expr.pick (chip.is 5) (4 + ((r 0 &&& 0xf) ||| (r 1).bit 0 <<< 4))
  let half := fun (n : Expr) ↦
    Source.pick (chip.not.either (chip.is 5)) (.bank .prg (bank n)) .nothing
  -- Reads and writes at pattern addresses arrive at `cell` in the screen mode.
  let onePlane := ((r 0).bit 7).both (addr.lessThan 0x2000)
  let cell := (addr &&& 0xff7) ||| r 2
  { name := "PEC-586 (Spanish)"
    source := wiki 371
    cpu := [workRam, ⟨0x8000, 14, half (r 0 &&& 3)⟩, ⟨0xc000, 14, half 3⟩]
    names := switchedNames ((r 1).bit 1)
    power := [set 1 3]
    reset := [set 0 0, set 1 3]
    write := cases (addr >>> 8) [(0x50, [set 0 data]), (0x51, [set 1 data])]
    -- No tape plays.
    read := [{ condition := (addr >>> 8).is 0x55, value := .openBus &&& 0xfb }]
    fetched := [when (((r 0).bit 7).both ((Expr.addrIn 0x2000 0x2fff).both
        ((addr &&& 0x3ff).lessThan 0x3c0))) [set 2 (addr.bit 0 <<< 3 ||| addr.bit 9 <<< 12)]]
    ppu := patterns (writable := ((r 0).bit 7).not)
    supply := [{ condition := onePlane, value := .peek .chr cell }]
    stored := [when onePlane [.poke .chr cell data]] }

/-- A 2 MiB address latch that can hand its three inner bits to a data latch. -/
def bmc375 : Board :=
  let wired := (r 0).bit 11
  let inner := Expr.pick wired (r 1 &&& 7) ((r 0).bits 2 3)
  let outer := (r 0).wires [10, 8, 6, 5] <<< 3
  let even := (r 0).bit 0
  latched 375 "2 MiB multicart"
    (pickHalves ((r 0).bit 7) (nromHalves even (outer ||| inner))
      (outer ||| Expr.pick even (inner &&& 6) inner, outer ||| Expr.pick ((r 0).bit 9) 7 0))
    ((r 0).bit 1) [when wired.not [set 0 addr], set 1 data]
    (patterns (writable := ((r 0).bit 7).not))

/-- A latch for one AxROM game and two UNROM games. The page draws it on the address
lines. But its bits sit where an AxROM game writes them as data, and FCEUmm latches data. -/
def axUnrom : Board :=
  let unrom := (r 0).bit 5
  let wide := (r 0).bits 0 3 <<< 1
  { latched 378 "8-in-1 (AxROM and UNROM)"
      (pickHalves unrom (0x10 ||| wide ||| (r 0).bit 3, 0x17 ||| (r 0).bit 2 <<< 3)
        (nromHalves 1 wide)) 0 [set 0 data] with
    names := arranged (.pick unrom ((r 0).bit 2) (2 ||| (r 0).bit 4)) }

/-- A GNROM with other bits for each chip. -/
def bh35 : Board := { latched 379 "35BH-1" (nromHalves 1 ((r 0 &&& 3) <<< 1)) 0
    [set 0 data] (patterns ((r 0).bits 2 2)) with names := wiredNames }

/-- An address latch for UNROM and NROM games. The menu reads solder pads, or
on submapper 1 the same line selects UOROM games. -/
def bmc970630 (uorom : Bool) : Board :=
  let n := (r 0).bits 2 5
  let m := (r 0).bit 8
  let last := n ||| if uorom then Expr.pick m 0xf 7 else 7
  let (low, high) := pickHalves ((r 0).bit 9) (nromHalves ((r 0).bit 0).not n) (n, last)
  { latched 380 (if uorom then "KN-35A" else "970630C") (low, high) ((r 0).bit 1)
      (ppu := patterns (writable := ((r 0).bit 7).not)) with
    read := if uorom then [] else [rewired m [low, high] (padLines 4)] }

/-- Two UOROM games. Reset swaps them. -/
def kn42 : Board :=
  let game := r 1 <<< 4
  { latched 381 "KN-42" (game ||| (r 0).bits 0 3 <<< 1 ||| (r 0).bit 4, game ||| 0xf) 0
      [set 0 data] (conflicts := true) with
    names := wiredNames
    reset := [set 0 0, set 1 (r 1).not] }

/-- The address picks the game and the data the bank inside it. -/
def bmc830928 : Board :=
  let game := (r 0).bits 0 3 <<< 3
  latched 382 "830928C"
    (pickHalves ((r 0).bit 3) (nromHalves 1 (game ||| (r 1).bits 0 2 <<< 1))
      (game ||| (r 1).bits 0 3, game ||| 7))
    ((r 0).bit 4) [when ((r 0).bit 5).not [set 0 addr], set 1 data] (conflicts := true)

/-- Five NROM-128 games behind an address latch. -/
def ntdec2779 : Board := latched 385 "NTDEC 2779" ((r 0).bits 1 3, (r 0).bits 1 3) ((r 0).bit 0)

/-- Three address latches. Register 0 is at $8000, 1 at $9000 and 2 from $A000. -/
def caltron9 : Board :=
  let game := (r 0).bits 3 4 <<< 1
  latched 389 "Caltron 9-in-1"
    (pickHalves ((r 1).bit 1) ((game &&& 0x1c) ||| (r 2).bits 2 2, game ||| 3) (nromHalves 1 game))
    ((r 0).bit 0)
    (cases (addr >>> 12) [(8, [set 0 addr]), (9, [set 1 addr])] [set 2 addr])
    (patterns ((r 1).bits 3 3 <<< 2 ||| (r 2).bits 0 2))

/-- UNROM with an outer bank. Register 0 holds the outer byte. `tables` finds the
mirroring bit in it, and `wide` also lets $8000 reach it. -/
def yy850437 (tables : Expr) (wide : Bool) : Board :=
  let game := (r 0).bits 0 3 <<< 3
  let outer := if wide then (addr.bit 14).not else (addr >>> 13).is 5
  latched 396 "YY850437C" (game ||| (r 1).bits 0 3, game ||| 7) tables
    [.when outer [set 0 data] [set 1 data]]

/-- An address latch that can also show the top of the program at $6000, for a
game from a disk. -/
def j2282 : Board :=
  let (low, high) := nromHalves ((r 0).bit 6).not ((r 0).bits 0 5)
  latched 402 "J-2282" (low, high) ((r 0).bit 7)
    (ppu := patterns (writable := ((r 0).bit 10)))
    (low := ⟨0x6000, 13, .pick ((r 0).bit 11) (.bank .prg (high <<< 1 ||| 1)) .nothing⟩)

/-- Registers at $4100 hold the program bank, the pattern bank and the mode. The
mode can open a second way to the pattern bank above $8000. -/
def b89433 : Board :=
  { latched 403 "89433" (nromHalves ((r 2).bit 0).not ((r 0).bits 1 6)) ((r 2).bit 4)
      (ppu := patterns (r 1)) with
    write := cases (addr &&& 0xe103) [(0x4100, [set 0 data]), (0x4101, [set 1 (data &&& 3)]),
        (0x4102, [set 2 data])]
      [when ((addr.atLeast 0x8000).both ((r 2).bit 2)) [set 1 (data &&& 3)]] }

/-- Twelve address lines choose one of 4,096 banks for recorded sound. The page
guesses that every write above $8000 counts. -/
def dpcmCart : Board := { latched 409 "retroUSB DPCMcart" (r 0,
  lastPrg 14) 0 [set 0 (addr &&& 0xfff)]
  with names := wiredNames, reset := [] }

/-- NROM games with an address latch for the program and a data latch for the
patterns. The menu finds its solder pads by the ROM that they switch off. -/
def bmc9999999 : Board :=
  let (low, high) := nromHalves ((r 0).bit 13) ((r 0).bits 1 2)
  let b := latched 414 "9999999-in-1" (low, high) ((r 0).bit 0) [set 0 addr, set 1 data]
    (patterns (r 1 &&& 3)) (conflicts := true)
  let dark := ((r 0).bit 8).not.both (((r 0).bits 4 4 &&& .pin .switches).isNot 0)
  { b with cpu := [workRam, prg 0x8000 14 low, ⟨0xc000, 14,
  .pick dark .nothing (.bank .prg high)⟩] }

/-- A conversion of a disk game with a ROM window where the disk system has RAM. -/
def bmc0353 : Board := latched 415 "0353 (Lucky Rabbit)" (lastPrg 14 1, lastPrg 14) ((r 0).bit 4)
  [set 0 data] (low := prg 0x6000 13 (r 0 &&& 0xf))

/-- A holiday cartridge with UNROM games in 4 MiB. Each half of the ROM space has
its own outer bank. The lamps and the display stay dark. -/
def xmas2017 : Board where
  name := "retroUSB 8-BIT XMAS 2017"
  source := wiki 400
  cpu := [prg 0x8000 14 (r 1 ||| (r 0 &&& 7)), prg 0xc000 14 (r 2 &&& 0xf8 ||| 7)]
  ppu := patterns ((r 0).bits 5 2)
  names := switchedNames ((r 2).bit 5).not
  reset := clear [0, 1, 2]
  write := [when (addr.atLeast 0xc000) [set 0 data],
    when ((addr &&& 0xf83f).is 0x7000) [set 1 (data &&& 0xf8)],
    when ((addr &&& 0xf800).is 0x7800) [set 2 data]]

/-! ## Disk games on a cartridge -/

/-- Kaiser's conversion of Doki Doki Panic with pieces of RAM between the ROM.
Two of them end in the middle of a 2 KiB step, where the board answers itself. -/
def ks7030 : Board where
  name := "Kaiser KS-7030"
  source := wiki 347
  cpu := [⟨0x6000, 11, .bank .work 0⟩, ⟨0x6800, 11, .bank .work 1 0⟩,
    prg 0x7000 12 (0x10 ||| (r 0 &&& 7)), prg 0x8000 15 3, ⟨0xb800, 11, .bank .work 3⟩,
    prg 0xc000 11 (r 1 <<< 1), ⟨0xc800, 11, .bank .work 1 0⟩, ⟨0xd000, 11, .bank .work 2⟩]
  names := switchedNames ((r 0).bit 3).not
  reset := clear [0, 1]
  write := cases (addr >>> 12) [(8, [set 0 (addr &&& 0xf)]), (9, [set 1 (addr &&& 0xf)])]
    [when ((Expr.addrIn 0x6800 0x6bff).either (.addrIn 0xcc00 0xcfff))
      [.poke .work (0x800 ||| (addr &&& 0x7ff)) data]]
  read := [{ condition := (Expr.addrIn 0x6c00 0x6fff).either (.addrIn 0xc800 0xcbff)
             value := .peek .prg (r 1 <<< 12 ||| (addr &&& 0xfff)) }]

/-- Count CPU cycles in register `count` while register `enable` is set. The
counter has `bits` bits, and register `pin` rises when it wraps. -/
def cycleCounter (enable count pin bits : Nat) : List Action :=
  [when (r enable) [set count ((r count + 1) &&& (1 <<< bits - 1 : Nat)),
    when (r count).not [set pin 1]]]

/-- Bit 0 starts the counter in registers 2 to 4. Zero clears it. -/
def startCounter : List Action := [set 2 (data.bit 0), when (data.bit 0).not (clear [3, 4])]

/-- The bank that the YUNG-08 puts at $C000. Odd numbers all give bank 3. -/
def yungBank : Expr := .pick ((r 0).bit 0) 3 (4 ||| (r 0).bits 1 2)

/-- Super Mario Bros. 2 on a cartridge, with a counter in place of the timer of
the disk system. Its latch at $4122 proves that the board is genuine. -/
def yung08 : Board where
  name := "YUNG-08"
  source := wiki 368
  cpu := [prg 0x6000 13 2, prg 0x8000 13 1, prg 0xa000 13 0, prg 0xc000 13 yungBank,
    prg 0xe000 13 8]
  names := wiredNames
  reset := clear [0, 1, 2, 3, 4]
  write := cases (addr &&& 0xf1ff) [(0x4022, [set 0 data]),
    (0x4122, set 1 (data &&& 0x35) :: startCounter)]
  read := [{ condition := (addr &&& 0xf1ff).is 0x4122, value := r 1 ||| 0x8a }]
  tick := cycleCounter 2 3 4 12
  irq := r 4

/-- Two switches on the cartridge choose the YUNG-08 conversion or one of three
UNROM games. -/
def bit4602 : Board :=
  let game := Expr.pin .switches &&& 3
  let pick := fun disk unrom ↦ Source.pick game unrom disk
  { name := "Bit Corp. 4602"
    source := wiki 357
    cpu := [⟨0x5000, 12, pick (.bank .prg 16) .nothing⟩,
      ⟨0x6000, 13, pick (.bank .prg (.pick (r 1) 0 2)) .nothing⟩,
      ⟨0x8000, 13, pick (.bank .prg 1) (.bank .prg (game <<< 4 ||| r 5 <<< 1))⟩,
      ⟨0xa000, 13, pick (.bank .prg 0) (.bank .prg (game <<< 4 ||| r 5 <<< 1 ||| 1))⟩,
      ⟨0xc000, 13, pick (.bank .prg yungBank) (.bank .prg (game <<< 4 ||| 14))⟩,
      ⟨0xe000, 13, pick (.bank .prg (.pick (r 1) 8 10)) (.bank .prg (game <<< 4 ||| 15))⟩]
    names := switchedNames (game.is 3).not
    reset := clear [0, 1, 2, 3, 4, 5]
    write := .when game (onRom [set 5 (data &&& 7)])
      (cases (addr &&& 0x71ff) [(0x4022, [set 0 data]), (0x4120, [set 1 (data.bit 0)]),
        (0x4122, startCounter)]) :: []
    tick := cycleCounter 2 3 4 12
    irq := r 4 }

/-- NROM games next to the N-32 conversion, which keeps its own registers at
$4020 and $4120. The page leaves its fixed banks open. They follow mapper 50. -/
def n32four : Board :=
  let normal := (r 1).bit 3
  let base := (r 1).bit 7 <<< 2
  let bank := fun (i : Nat) ↦
    .pick normal (0x8 ||| base ||| .pick ((r 1).bit 7) i
      ((r 1).bit 5 <<< 1 ||| .pick ((r 1).bit 6) (i % 2 : Nat) 0))
      (match i with | 0 => 0 | 1 => 1 | 2 => (r 0).wires [0, 2, 1] | _ => 3)
  { name := "4-in-1 with N-32"
    source := wiki 416
    cpu := prg 0x6000 13 7 :: prgSlots bank
    ppu := patterns ((r 1).bits 1 2)
    names := switchedNames ((r 1).bit 2).not
    reset := clear [0, 1, 2, 3, 4]
    write := onRom [set 1 data] ++ cases (addr &&& 0xe120) [(0x4020, [set 0 data]),
      (0x4120, startCounter)]
    tick := cycleCounter 2 3 4 12
    irq := r 4 }

/-! ## Single games -/

/-- Dustmop's board keeps the first and the last 8 KiB in place and counts
scanlines like an MMC3. Bit 7 of the data picks the window. The page does not
mention submapper 1. Its image runs code from the second-last bank at $6000,
writes every register $2000 lower and moves 16 KiB at $8000. -/
def batmap (lowered : Bool) : Board where
  name := "BATMAP-000"
  source := wiki 399
  cpu := (if lowered then [prg 0x6000 13 (lastPrg 13 1), prg 0x8000 14 (r 2)]
      else [workRam, prg 0x8000 13 0, prg 0xa000 13 (r 2)]) ++
    [prg 0xc000 13 (r 3), prg 0xe000 13 (lastPrg 13)]
  ppu := [chr 0x0000 12 (r 0), chr 0x1000 12 (r 1)]
  names := switchedNames (r 9)
  power := [set 1 1, set 2 1, set 3 (lastPrg 13 1), set 9 (.pin .vertical)]
  write := onRom (cases (addr &&& 0x6001) ([
    (0x0000, [.setAt 0 (data.bit 7) 2 (data &&& 7)]),
    (0x0001, [.setAt 2 (data.bit 7) 2 (data &&& 0x7f)]), (0x2000, MMC3.setNames),
    (0x4000, MMC3.counter 0), (0x4001, MMC3.counter 1),
    (0x6000, MMC3.counter 2), (0x6001, MMC3.counter 3)].map fun (port, acts) ↦
      (if lowered then (port + 0x6000) % 0x8000 else port, acts)))
  parts := [.a12Counter]

/-- A bootleg of Batman with banks for everything, name tables included. The
counter for interrupts has 10 bits. RoboCop has 12 and takes the name tables from
bit 7 of the pattern registers. A disabled counter cannot be seen, so it rests.

The page of mapper 127 only names Double Dragon II, but that game writes to these
registers. It counts 82 interrupts down to its status bar, which puts them 256 CPU
cycles apart, or 8 bits. -/
def fineStudio (robocop : Bool) (bits : Nat := if robocop then 12 else 10) : Board where
  name := "Fine Studio"
  source := wiki 417
  cpu := [workRam, prg 0x8000 13 (r 0), prg 0xa000 13 (r 1), prg 0xc000 13 (r 2),
    prg 0xe000 13 (lastPrg 13)]
  ppu := chrSlots fun i ↦ r (4 + i)
  names := (List.range 4).map fun i ↦
  page (if robocop then (r (4 + i)).bit 7 else (r (12 + i)).bit 0)
  write := onRom (cases (addr &&& 0x70) ([
    (0x00, [when ((addr &&& 3).lessThan 3) [.setAt 0 addr 4 data]]),
    (0x10, [.setAt 4 addr 4 data]), (0x20, [.setAt 8 addr 4 data]),
    (0x30, [set 16 1, set 17 0]), (0x40, [set 16 0, set 18 0])] ++
    if robocop then [] else [(0x50, [.setAt 12 addr 4 data])]))
  tick := cycleCounter 16 17 18 bits
  irq := r 18

/-- Highway Star on a clone of Namco's 108. The page only names the boards. The
game itself writes its banks like a 108 and its mirroring to register 5. -/
def lh42 : Board where
  name := "820106-C (Highway Star)"
  source := wiki 418
  cpu := [workRam, prg 0x8000 13 (r 6), prg 0xa000 13 (r 7), prg 0xc000 13 (lastPrg 13 1),
    prg 0xe000 13 (lastPrg 13)]
  names := switchedNames ((r 5).bit 0).not
  power := [set 7 1]
  write := cases (addr &&& 0xe001) [(0x8000, MMC3.selectBank), (0x8001, MMC3.setBank)]

/-- Super Russian Roulette plays its speech from a serial flash chip. The page only
names the game, so this follows its program. $E000 selects three 8 KiB banks and
4 KiB of patterns by bits 6 and 7. $C000 takes a command with an address bit by bit.
In mode 2 each read there returns the next byte, whatever the address. -/
def roulette : Board where
  name := "Super Russian Roulette"
  source := wiki 413
  cpu := [prg 0x5000 12 1, prg 0x6000 13 (r 0), prg 0x8000 13 (r 1), prg 0xa000 13 (r 2),
    prg 0xd000 12 7, prg 0xe000 13 4]
  ppu := [chr 0x0000 12 (r 3), chr 0x1000 12 61]
  names := wiredNames
  write := cases (addr >>> 12) [
    (8, MMC3.counter 0), (9, MMC3.counter 1), (0xa, MMC3.counter 2), (0xb, MMC3.counter 3),
    (0xc, [set 5 (r 5 <<< 1 ||| data.bit 7)]), (0xd, [set 4 (data &&& 3)]),
    (0xe, [.setAt 0 (data >>> 6) 4 (data &&& 0x3f)])]
  -- The byte on its way out of the chip answers, so the first one is stale.
  read := [{ condition := (addr >>> 12).is 0xc, value := r 6, actions := [when ((r 4).is 2)
    [set 6 (.peek .disk (r 5 &&& 0xffffff)), set 5 (r 5 + 1)]] }]
  parts := [.a12Counter]
  extraRom := true

def plainBoards : List Entry := [
  { mapper := 346, board := ks7012 },
  { mapper := 347, board := ks7030 },
  { mapper := 349, board := g146 },
  { mapper := 350, board := bmc891227 },
  { mapper := 352, board := resetNrom },
  { mapper := 354, submappers := [0], board := fam250 0xf000 },
  { mapper := 354, submappers := [1], board := fam250 0xe000 },
  { mapper := 357, board := bit4602 },
  { mapper := 360, board := bit3150 },
  { mapper := 365, board := asder },
  { mapper := 368, board := yung08 },
  { mapper := 371, board := pec586 },
  { mapper := 375, board := bmc375 },
  { mapper := 378, board := axUnrom },
  { mapper := 379, board := bh35 },
  { mapper := 380, submappers := [0], board := bmc970630 false },
  { mapper := 380, submappers := [1], board := bmc970630 true },
  { mapper := 381, board := kn42 },
  { mapper := 382, board := bmc830928 },
  { mapper := 385, board := ntdec2779 },
  { mapper := 389, board := caltron9 },
  -- Submapper 0 cannot tell the two boards apart and obeys either bit.
  { mapper := 396, submappers := [0], board := yy850437 (((r 0) &&& 0x60).isNot 0) false },
  { mapper := 396, submappers := [1], board := yy850437 ((r 0).bit 6) false },
  { mapper := 396, submappers := [2], board := yy850437 ((r 0).bit 5) false },
  { mapper := 396, submappers := [3], board := yy850437 ((r 0).bit 5) true },
  -- The page calls it the same board.
  { mapper := 431, board := yy850437 (((r 0) &&& 0x60).isNot 0) false },
  { mapper := 399, submappers := [0], board := batmap false },
  { mapper := 399, submappers := [1], board := batmap true },
  { mapper := 400, board := xmas2017 },
  { mapper := 402, board := j2282 },
  { mapper := 403, board := b89433 },
  { mapper := 409, board := dpcmCart },
  { mapper := 413, board := roulette },
  { mapper := 414, board := bmc9999999 },
  { mapper := 415, board := bmc0353 },
  { mapper := 416, board := n32four },
  { mapper := 127, board := fineStudio false 8 },
  { mapper := 417, submappers := [0], board := fineStudio false },
  { mapper := 417, submappers := [1], board := fineStudio true },
  { mapper := 418, board := lh42 }]

end Extended343
end Lemurs.NES.Boards
