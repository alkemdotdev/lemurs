import Lemurs.NES.Boards.Discrete
import Lemurs.NES.Boards.Konami

/-!
# Multicarts and conversions, mappers 14 to 131

Most of these boards put many small games behind one address latch or turn a disk game into a
cartridge. Few pages say what the reset button does to a latch. The images tell. If every game
starts with code that selects the menu, the latch survives. Otherwise it clears, because nothing
else would bring the menu back.

These numbers have no board here.

| Mapper | Reason |
| --- | --- |
| 124 | An arcade board. The NESdev page points to an archive and lists no registers. |
| 84, 100 | An emulator used the number. No cartridge is known. |
| 98 | The hardware was never finished. |
| 102, 109, 110, 131 | Second numbers for 284, 137, 243 and 205, which live with those boards. |
| 127 | Double Dragon II writes to the registers of 417 and lives with it. |
-/
namespace Lemurs.NES.Boards.MulticartsA
open Syntax

/-- The access hits the register at `target` if only the address bits in `mask` count. -/
def hits (mask target : Nat) : Expr := (addr &&& mask).is target

/-- A binary counter of CPU cycles that runs while register `enable` is 1 and wraps at `limit`. -/
def count (enable counter limit : Nat) : List Action :=
  [when (r enable) [set counter ((r counter + 1) &&& (limit - 1 : Nat))]]

/-! ## Disk games on cartridges -/

/-- A conversion of Super Mario Bros. 2 (Japan). The interrupt comes 4,096 CPU cycles after the
game asks for it, and ends by itself after 4,096 more. The NTDEC 2752 has the same circuit and an
address latch (register 3) that selects NROM games from a second 64 KiB. -/
def ntdec2722 (latch : Bool := false) : Board where
  name := if latch then "NTDEC 2752" else "NTDEC 2722"
  source := "https://www.nesdev.org/wiki/INES_Mapper_040"
  cpu := prg 0x6000 13 6 :: [(0, (4 : Expr)), (1, 5), (2, r 0), (3, 7)].map fun (slot, own) ↦
    let half : Expr := .pick ((r 3).bit 4) (((r 3).bits 5 2 &&& 2) ||| (slot / 2 : Nat)) ((r 3).bits 5 2)
    let game := 8 ||| (half <<< 1) ||| (slot % 2 : Nat)
    prg (0x8000 + 0x2000 * slot) 13 (if latch then .pick ((r 3).bit 3) game own else own)
  ppu := [chr 0 13 ((r 3).bits 1 2)]
  names := if latch then stackedIf ((r 3).bit 0) else wiredNames
  reset := clear [3]
  write := cases (addr >>> 13) [
    (4, clear [1, 2]), (5, [set 1 1]), (6, if latch then [set 3 addr] else []),
    (7, [set 0 (data &&& 7)])]
  tick := count 1 2 0x2000
  irq := (r 2).bit 12

/-- Ai Senshi Nicol and Mario Baby. A 15-bit counter of CPU cycles holds the interrupt pin while
its top two bits are 1. -/
def marioBaby : Board where
  name := "Mario Baby"
  source := "https://www.nesdev.org/wiki/INES_Mapper_042"
  cpu := [prg 0x6000 13 (r 0), prg 0x8000 15 (lastPrg 15)]
  ppu := [chr 0 13 (r 1)]
  names := stackedIf (r 2)
  power := [set 2 (Expr.pin .vertical).not]
  write := cases (addr &&& 0xe003) [
    (0x8000, [set 1 (data &&& 0xf)]), (0xe000, [set 0 (data &&& 0xf)]), (0xe001, [set 2 (data.bit 3)]),
    (0xe002, [set 3 (data.bit 1), when (r 3).not [set 4 0]])]
  tick := count 3 4 0x8000
  irq := (r 4).atLeast 0x6000

/-- Green Beret. Odd addresses from $8001 to $9FFF select the bank at $6000. The chip at $8000 is
the last 32 KiB. -/
def ac08 : Board where
  name := "AC-08"
  source := "https://forums.nesdev.org/viewtopic.php?t=20049"
  cpu := [prg 0x6000 13 (r 0), prg 0x8000 15 (lastPrg 15)]
  names := wiredNames
  write := [when (hits 0xe001 0x8001) [set 0 (data.bits 1 4)]]

/-- Two boards with Super Mario Bros. 2 (Japan). TONY-I has the interrupt register at $4122 and
YS-612 at $8122. The image repeats the 2 KiB chip at $5000 four times. -/
def tonyI : Board where
  name := "TONY-I and YS-612"
  source := "https://www.nesdev.org/wiki/INES_Mapper_043"
  cpu := [prg 0x5000 11 32, prg 0x5800 11 32, prg 0x6000 13 2, prg 0x8000 13 1, prg 0xa000 13 0,
          prg 0xc000 13 (r 0), prg 0xe000 13 9]
  names := wiredNames
  power := [set 0 4]
  write := [
    when (hits 0x71ff 0x4022)
      (cases (data &&& 7) [(1, [set 0 3]), (5, [set 0 7]), (6, [set 0 5]), (7, [set 0 6])] [set 0 4]),
    when ((hits 0xf1ff 0x4122).either (hits 0xf1ff 0x8122))
      [set 1 (data &&& 1), when (r 1).not [set 2 0]]]
  -- The interrupt stays until the game acknowledges it.
  tick := [when ((r 1).both ((r 2).bit 12).not) [set 2 (r 2 + 1)]]
  irq := (r 2).bit 12

/-- Another Super Mario Bros. 2 (Japan), with the bank number's bits out of order. Its counter
works as on the NTDEC 2722. -/
def n32 : Board where
  name := "761214"
  source := "https://www.nesdev.org/wiki/INES_Mapper_050"
  cpu := [prg 0x6000 13 15, prg 0x8000 13 8, prg 0xa000 13 9, prg 0xc000 13 (r 0), prg 0xe000 13 11]
  names := wiredNames
  write := [when (Expr.addrIn 0x4020 0x5fff) (cases (addr &&& 0x4120) [
    (0x4020, [set 0 (data.wires [3, 0, 2, 1])]),
    (0x4120, [set 1 (data &&& 1), when (r 1).not [set 2 0]])])]
  tick := count 1 2 0x2000
  irq := (r 2).bit 12

/-- Doki Doki Panic with 16 KiB of RAM. Register 2 shows ROM instead of the RAM at $6000 and at
$B800, but writes still reach the RAM. -/
def dokiDokiPanic : Board where
  name := "LH30"
  source := "https://www.nesdev.org/wiki/INES_Mapper_103"
  cpu := [⟨0x6000, 13, .pick (r 2) (.bank .prg (r 0)) (.bank .work 1 0)⟩, prg 0x8000 15 (lastPrg 15)]
    ++ (List.range 4).map fun i ↦ ⟨0xb800 + 0x800 * i, 11,
      .pick (r 2) (.bank .prg (lastPrg 11 (8 - i))) (.bank .work i 0)⟩
  names := stackedIf (r 1)
  write := [
    when (Expr.addrIn 0x6000 0x7fff) [.poke .work (addr - 0x4000) data],
    when (Expr.addrIn 0xb800 0xd7ff) [.poke .work (addr - 0xb800) data]] ++
    cases (addr >>> 12) [(8, [set 0 (data &&& 0xf)]), (0xe, [set 1 (data.bit 3)]),
      (0xf, [set 2 (data.bit 4)])]
  legacyWork := 16384
  alwaysWork := true

/-- Whirlwind Manu's conversions have one latch from address `first` up. It selects the program
bank at $6000 unless `fixed`, and the pattern bank if there is more than one. -/
def manu (first fixed : Expr) : Board where
  name := "DH-08 and UNL-BB"
  source := "https://www.nesdev.org/wiki/INES_Mapper_108"
  cpu := [prg 0x6000 13 (.pick fixed (lastPrg 13) (r 0)), prg 0x8000 15 (lastPrg 15)]
  ppu := [chr 0 13 (r 0)]
  names := wiredNames
  write := [when (addr.atLeast first) [set 0 data]]

/-- An old header does not say which of the four boards it means. The page tells them apart by
pattern ROM, its size and the mirroring. -/
def manuUnknown : Board :=
  let small := Expr.lessThan (.banks .chr 13) 3
  manu (.pick (.pin .chrRom) (.pick small 0x8000 0xe000) (.pick (.pin .vertical) 0x8000 0xf000))
    (.both (.pin .chrRom) small)

/-- Tobidase Daisakusen. One register selects the bank at $6000. -/
def lh15 : Board where
  name := "LH15"
  source := "https://www.nesdev.org/wiki/INES_Mapper_120"
  cpu := [prg 0x6000 13 (r 0), prg 0x8000 15 2]
  names := wiredNames
  write := [when (hits 0xe100 0x4100) [set 0 (data &&& 7)]]

/-- Monty on the Run, with RAM at $C000. -/
def lh32 : Board where
  name := "LH32"
  source := "https://www.nesdev.org/wiki/INES_Mapper_125"
  cpu := [prg 0x6000 13 (r 0), prg 0x8000 13 12, prg 0xa000 13 13, ⟨0xc000, 13, .bank .work 0⟩,
          prg 0xe000 13 15]
  names := wiredNames
  write := [when (hits 0xe000 0x6000) [set 0 (data &&& 0xf)]]
  alwaysWork := true

/-! ## Single games -/

/-- Super Mario Bros. with a 2 KiB cheat program at $6000 and 2 KiB of RAM at $7000. -/
def malee : Board where
  name := "BTL-MARIO1-MALEE2"
  source := "https://www.nesdev.org/wiki/INES_Mapper_055"
  cpu := [prg 0x6000 11 16, prg 0x6800 11 16, ⟨0x7000, 11, .bank .work 0⟩, ⟨0x7800, 11, .bank .work 0⟩,
          prg 0x8000 15 0]
  names := wiredNames
  legacyWork := 2048
  alwaysWork := true

/-! Kaiser's KS202 has four program banks, in registers 1 to 4, and the 16-bit interrupt counter of
Konami's VRC3. Registers 9 to 13 hold the number of the bank to set, the reload value, the enable,
the counter and the pin. Mappers 56 and 142 have this chip. -/
namespace KS202

/-- The registers from $8000 to $EFFF, by their highest digit. As on a VRC3, every write to $C000
or $D000 acknowledges. -/
def write : List (Nat × List Action) :=
  (List.range 4).map (fun i ↦ (8 + i, [set 10 ((r 10).withBits (4 * i) 4 data)])) ++ [
    (0xc, [set 11 (data.bit 1), set 13 0, when (r 11) [set 12 (r 10)]]),
    (0xd, [set 13 0]), (0xe, [set 9 (data &&& 7)])]

/-- $F000 sets the bank that $E000 chose. -/
def setBank : Action := .setAt 0 (r 9) 8 (data &&& 0xf)

/-- The counter turns itself off when it overflows, unlike a VRC3's. Super Mario Bros. 3 needs that.
https://forums.nesdev.org/viewtopic.php?t=19314 -/
def tick : List Action :=
  [when (r 11) [set 12 ((r 12 + 1) &&& 0xffff), when (r 12).not [set 11 0, set 13 1]]]

def irq : Expr := r 13

end KS202

/-- Super Mario Bros. 3 on a KS202. Registers 4 to 7 hold the fifth bits of the program banks and 16
to 23 the pattern banks. A write from $F000 up goes to the chip and to the logic around it. -/
def kaiserMario3 : Board where
  name := "KS202 with 1 KiB pattern banks"
  source := "https://www.nesdev.org/wiki/INES_Mapper_056"
  cpu := [workRam, prg 0x8000 13 (r 1 ||| r 4), prg 0xa000 13 (r 2 ||| r 5),
          prg 0xc000 13 (r 3 ||| r 6), prg 0xe000 13 (15 ||| r 7)]
  ppu := chrSlots fun i ↦ r (16 + i)
  names := switchedNames (r 8)
  power := (List.range 4).map (fun i ↦ set (4 + i) 0x10) ++ [set 8 (.pin .vertical)]
  write := cases (addr >>> 12) (KS202.write ++ [(0xf,
      -- The board leaves the chip's fourth bank open.
      when ((r 9).lessThan 4) [KS202.setBank] :: cases (addr &&& 0xfc00) [
        (0xf000, [.setAt 4 addr 4 (data &&& 0x10)]), (0xf800, [set 8 (data &&& 1)]),
        (0xfc00, [.setAt 16 addr 8 (data &&& 0x7f)])])])
  tick := KS202.tick
  irq := KS202.irq
  alwaysWork := true

/-- Another Super Mario Bros. 3, made of discrete chips. Registers 0 to 7 hold the pattern banks
and 8 to 11 the program banks. The 16-bit counter always runs and stops only at $FFFF. -/
def discreteMario3 : Board where
  name := "Super Mario Bros. 3 (discrete)"
  source := "https://www.nesdev.org/wiki/INES_Mapper_106"
  cpu := workRam :: prgSlots fun i ↦ if i % 3 == 0 then r (8 + i) ||| 16 else r (8 + i)
  ppu := chrSlots fun i ↦ if i < 4 then (r i &&& 0x7e) ||| (i % 2 : Nat) else r i &&& 0x7f
  names := stackedIf (r 12)
  -- The 74LS670 comes up with every bit at 1.
  power := (List.range 4).map (fun i ↦ set (8 + i) 0x1f)
  write := onRom [when ((addr &&& 0xf).lessThan 12)
    [.setAt 0 (addr &&& 0xf) 12 (.pick (addr.bit 3) (data &&& 0x1f) data)]
    (cases (addr &&& 0xf) [
      (12, [set 12 (data &&& 1)]), (13, clear [13, 14]), (14, [set 13 ((r 13).withBits 0 8 data)]),
      (15, [set 13 ((r 13).withBits 8 8 data), set 14 1])])]
  tick := [when ((r 13).isNot 0xffff) [set 13 (r 13 + 1)]]
  irq := (r 14).both ((r 13).is 0xffff)
  alwaysWork := true

/-- Super Gun. The board latches four address lines and ignores the data. -/
def n715021 : Board where
  name := "N715021"
  source := "https://www.nesdev.org/wiki/INES_Mapper_081"
  cpu := [prg 0x8000 14 ((r 0).bits 2 2), prg 0xc000 14 (lastPrg 14)]
  ppu := [chr 0 13 (r 0 &&& 3)]
  names := wiredNames
  write := onRom [set 0 (addr &&& 0xf)]

/-- Magic Dragon. One number selects the pattern bank, and its upper seven bits the program bank. -/
def magicseries : Board where
  name := "Magicseries"
  source := "https://www.nesdev.org/wiki/INES_Mapper_107"
  cpu := [prg 0x8000 15 (r 0 >>> 1)]
  ppu := [chr 0 13 (r 0)]
  names := wiredNames
  write := onRom [set 0 data]

/-- Two pattern banks of 4 KiB. Even addresses select the lower one, odd addresses the upper one. -/
def jy043 : Board where
  name := "JY043"
  source := "https://www.nesdev.org/wiki/INES_Mapper_122"
  cpu := [prg 0x8000 15 0]
  ppu := [chr 0 12 (r 0), chr 0x1000 12 (r 1)]
  names := wiredNames
  write := onRom [.setAt 0 addr 2 (data &&& 7)]

/-- J.Y. Company's fighting games. Registers 0 to 3 hold the pattern banks, 4 and 5 the program
banks, 6 the outer banks. The counter interrupts on the 64th rise of PPU A12. -/
def jy830623C : Board where
  name := "JY830623C and YY840238C"
  source := "https://www.nesdev.org/wiki/INES_Mapper_091"
  cpu := let outer := (r 6).bits 1 2 <<< 4
    [prg 0x8000 13 (outer ||| r 4), prg 0xa000 13 (outer ||| r 5), prg 0xc000 13 (outer ||| 14),
     prg 0xe000 13 (outer ||| 15)]
  ppu := (List.range 4).map fun i ↦ chr (0x800 * i) 11 (((r 6).bit 0 <<< 8) ||| r i)
  names := wiredNames
  reset := clear [6]
  write := cases (addr &&& 0xf003) [
      (0x7000, [set 4 (data &&& 0xf)]), (0x7001, [set 5 (data &&& 0xf)]), (0x7002, clear [7, 8]),
      (0x7003, [set 7 1, set 8 0])] [
    when (hits 0xf000 0x6000) [.setAt 0 addr 4 data], when (hits 0xe000 0x8000) [set 6 (addr &&& 7)]]
  presented := [when (addr.bit 12) [when ((Expr.bit .before 12).not.both (r 7))
    [set 8 (r 8 + 1), when ((r 8).bit 6) [set 7 0]]]]
  irq := (r 8).bit 6

/-- Super Fighter III. The counter goes down by five on every fourth CPU cycle and interrupts when
it reaches zero. -/
def ej006 : Board where
  name := "EJ-006-1"
  source := "https://www.nesdev.org/wiki/INES_Mapper_091"
  cpu := [prg 0x8000 13 (r 4), prg 0xa000 13 (r 5), prg 0xc000 14 (lastPrg 14)]
  ppu := (List.range 4).map fun i ↦ chr (0x800 * i) 11 (r i)
  names := stackedIf (r 6)
  power := [set 6 (Expr.pin .vertical).not]
  write := cases (addr &&& 0xf007) [
      (0x6004, [set 6 1]), (0x6005, [set 6 0]), (0x6006, [set 8 ((r 8).withBits 0 8 data)]),
      (0x6007, [set 8 ((r 8).withBits 8 8 data)]), (0x7000, [set 4 data]), (0x7001, [set 5 data]),
      (0x7006, clear [7, 9, 10]), (0x7007, [set 7 1, set 9 3, set 10 0])] [
    when (hits 0xf004 0x6000) [.setAt 0 addr 4 data]]
  -- The page leaves the first step open. It comes at once here. Later steps leave a wrong line
  -- under each split of the game's player select screen.
  tick := [when (r 7) [set 9 ((r 9 + 1) &&& 3), when (r 9).not [
    when ((r 8).lessThan 6) [set 7 0, set 10 1], set 8 ((r 8 - 5) &&& 0xffff)]]]
  irq := r 10

/-- Crayon Shin-Chan and San Guo Zhi 4. Registers 0 to 2 hold the program banks and 8 to 15 the
pattern banks. The counter loads at once and interrupts after that many scanlines, one less than
the MMC3's. -/
def futureMedia : Board where
  name := "Future Media"
  source := "https://www.nesdev.org/wiki/INES_Mapper_117"
  cpu := [prg 0x8000 13 (r 0), prg 0xa000 13 (r 1), prg 0xc000 13 (r 2), prg 0xe000 13 (lastPrg 13)]
  ppu := chrSlots fun i ↦ r (8 + i)
  names := stackedIf (r 3)
  power := [.send .a12Counter 4 1]
  write := cases (addr &&& 0xf00f) [
      (0x8000, [set 0 data]), (0x8001, [set 1 data]), (0x8002, [set 2 data]),
      (0xc001, [.send .a12Counter 0 (data - 1)]),
      (0xc002, [.send .a12Counter 2 0, when (r 4) [.send .a12Counter 3 0]]),
      (0xc003, [.send .a12Counter 1 0]), (0xd000, [set 3 (data &&& 1)]),
      (0xe000, [set 4 (data &&& 1), .send .a12Counter 2 0, when (r 4) [.send .a12Counter 3 0]])] [
    when (hits 0xf008 0xa000) [.setAt 8 addr 8 data]]
  parts := [.a12Counter]

/-! ## Multicarts with one latch -/

/-- Caltron 6-in-1. Writes at $6000 latch the address. Writes at $8000 select a pattern bank for
the games in the upper half, and there the ROM also drives the bus. -/
def caltron : Board where
  name := "Caltron 6-in-1"
  source := "https://www.nesdev.org/wiki/INES_Mapper_041"
  cpu := [prg 0x8000 15 (r 0 &&& 7)]
  ppu := [chr 0 13 (((r 0).bits 3 2 <<< 2) ||| r 1)]
  names := stackedIf ((r 0).bit 5)
  reset := clear [0, 1]
  write := [when (hits 0xf800 0x6000) [set 0 (addr &&& 0x3f)],
    when ((addr.bit 15).both ((r 0).bit 2)) [set 1 (data &&& 3)]]
  conflicts := true

/-- Rumble Station 15-in-1. The latch at $6000 selects 64 KiB of each ROM and the one at $8000 a
bank inside them. -/
def rumbleStation : Board where
  name := "Rumble Station"
  source := "https://www.nesdev.org/wiki/INES_Mapper_046"
  cpu := [prg 0x8000 15 (((r 0 &&& 0xf) <<< 1) ||| (r 1 &&& 1))]
  ppu := [chr 0 13 (((r 0 >>> 4) <<< 3) ||| (r 1).bits 4 3)]
  names := wiredNames
  reset := clear [0, 1]
  write := [when (addr.bit 15) [set 1 data] [when (hits 0xe000 0x6000) [set 0 data]]]

/-- 11-in-1 Ball Games. Register 0 holds the bank and, in bit 4, its low bit for the larger games.
Register 1 selects NROM-256 games and register 2 the mirroring. The older board decodes its
registers in other places. -/
def ballGames (older : Bool := false) : Board where
  name := "11-in-1 Ball Games"
  source := "https://forums.nesdev.org/viewtopic.php?t=18393"
  cpu :=
    let bank := (r 0 &&& 0xf) <<< 1
    [prg 0x6000 13 (0x23 ||| (Expr.pick (r 1) (r 0 &&& 7) ((r 0 &&& 4) ||| 3) <<< 2)),
     prg 0x8000 14 (.pick (r 1) bank (bank ||| (r 0).bit 4)),
     prg 0xc000 14 (.pick (r 1) (bank ||| 1) (bank ||| 7))]
  -- The board only has RAM for patterns, even if an old image adds 8 KiB of ROM.
  ppu := [⟨0, 13, .bank .chrRam 0⟩]
  legacyChrRam := 8192
  names := stackedIf (if older then ((r 0).bits 2 2).is 3 |>.either ((r 1).both ((r 0).bit 4)) else r 2)
  power := [set 1 1]
  reset := [set 0 0, set 1 1]
  write := [when (hits 0xe000 0x6000) ([set 1 (data.bit 1), set 2 (data.bit 4)] ++
      if older then [set 0 ((r 0).withBits 4 1 (data >>> 4))] else []),
    when (addr.bit 15) [set 0 (if older then .pick (addr.bit 14) (data &&& 0x1f)
      ((r 0 &&& 0x10) ||| (data &&& 0xf)) else data &&& 0x1f)]]

/-- Supervision 16-in-1. The page lists no registers. The cartridge's menu shows them. It copies the
bytes at $7000 of all 16 games while it runs, and compares them with a table that matches the last
8 KiB of each game. It starts a game with bit 4 set, and with bit 5 for the six games that need
horizontal mirroring. The image holds the menu's 32 KiB before the games. -/
def supervision : Board where
  name := "Supervision 16-in-1"
  source := "https://www.nesdev.org/wiki/INES_Mapper_053"
  cpu := let game := ((r 0 &&& 0xf) <<< 3) + 2
    [prg 0x6000 13 ((game <<< 1) + 15), prg 0x8000 14 (.pick ((r 0).bit 4) (game + r 1) 0),
     prg 0xc000 14 (.pick ((r 0).bit 4) (game + 7) 1)]
  names := stackedIf ((r 0).bit 5)
  reset := clear [0, 1]
  write := [when (addr.bit 15) [set 1 (data &&& 7)] [when (hits 0xe000 0x6000) [set 0 (data &&& 0x3f)]]]

/-- The low address byte selects both banks. Mapper 54 is Novel Diamond and 201 the 21-in-1. -/
def novelDiamond : Board where
  name := "Novel Diamond and 21-in-1"
  source := "https://www.nesdev.org/wiki/INES_Mapper_201"
  cpu := [prg 0x8000 15 (r 0)]
  ppu := [chr 0 13 (r 0)]
  names := wiredNames
  write := onRom [set 0 (addr &&& 0xff)]

/-- GK 47-in-1 and its relatives latch the data in two registers. -/
def gk47 : Board where
  name := "GK 47-in-1"
  source := "https://www.nesdev.org/wiki/INES_Mapper_057"
  cpu := halves ((r 1).bits 5 3) ((r 1).bit 4)
  ppu := [chr 0 13 (((r 0).bit 6 <<< 3) ||| ((r 1).bit 2 <<< 2) |||
    .pick ((r 0).bit 7) (r 1 &&& 3) (r 0 &&& 3))]
  names := stackedIf ((r 1).bit 3)
  write := onRom [.setAt 0 (addr.bit 11) 2 data]

/-- Many small menus of NROM and CNROM games share this latch. -/
def wq1806 : Board where
  name := "WQ1806 B"
  source := "https://www.nesdev.org/wiki/INES_Mapper_058"
  cpu := halves (r 0 &&& 7) ((r 0).bit 6).not
  ppu := [chr 0 13 ((r 0).bits 3 3)]
  names := stackedIf ((r 0).bit 7)
  write := onRom [set 0 (addr &&& 0xff)]

/-- The latch can lock itself until reset. It can also put two jumpers on the bus instead of the
ROM, which select a menu. -/
def t3h53 : Board where
  name := "BMC-T3H53"
  source := "https://www.nesdev.org/wiki/INES_Mapper_059"
  cpu := halves ((r 0).bits 4 3) ((r 0).bit 7).not
  ppu := [chr 0 13 (r 0 &&& 7)]
  names := stackedIf ((r 0).bit 3)
  reset := clear [0]
  write := onRom [when ((r 0).bit 9).not [set 0 (addr &&& 0x3ff)]]
  read := [{ condition := (addr.bit 15).both ((r 0).bit 8)
             value := (.openBus &&& 0xfc) ||| (.pin .switches &&& 3) }]

/-- The reset button selects the next of four NROM-128 games. -/
def resetFourInOne : Board where
  name := "Reset Based 4-in-1"
  source := "https://www.nesdev.org/wiki/INES_Mapper_060"
  cpu := [prg 0x8000 14 (r 0), prg 0xc000 14 (r 0)]
  ppu := [chr 0 13 (r 0)]
  names := wiredNames
  reset := [set 0 ((r 0 + 1) &&& 3)]

/-- Three boards share this latch. `wide` adds the low bit of the pattern bank. -/
def ntdec0324 (wide : Bool := false) : Board where
  name := if wide then "NTDEC BS-N032" else "NTDEC 0324 and GS-2017"
  source := "https://www.nesdev.org/wiki/INES_Mapper_061"
  cpu := halves (((r 0 &&& 0xf) <<< 1) ||| (r 0).bit 5) ((r 0).bit 4).not
  ppu := [chr 0 13 (if wide then ((r 0).bits 8 4 <<< 1) ||| (r 0).bit 6 else (r 0).bits 8 4)]
  names := stackedIf ((r 0).bit 7)
  write := onRom [set 0 (addr &&& 0xfff)]

/-- Super 700-in-1 latches the address and two bits of data, the low bits of the pattern bank. -/
def super700 : Board where
  name := "Super 700-in-1"
  source := "https://www.nesdev.org/wiki/INES_Mapper_062"
  cpu := halves (((r 0).bit 6 <<< 6) ||| (r 0).bits 8 6) ((r 0).bit 5).not
  ppu := [chr 0 13 (((r 0 &&& 0x1f) <<< 2) ||| r 1)]
  names := stackedIf ((r 0).bit 7)
  write := onRom [set 0 (addr &&& 0x3fff), set 1 (data &&& 3)]

/-- NTDEC's multicarts with pattern RAM. Latch bit `lock` protects the RAM, and the bank number
lies below it. The menu counts the games by looking for sockets without a ROM. -/
def th2291 (lock : Nat) : Board where
  name := if lock == 10 then "TH2291-3" else "82AB"
  source := "https://www.nesdev.org/wiki/INES_Mapper_063"
  cpu :=
    let bank := (r 0).bits 2 (lock - 2)
    (halves bank ((r 0).bit 1)).map fun w ↦
      { w with source := .pick (bank.lessThan (.banks .prg 14)) w.source .nothing }
  ppu := [⟨0, 13, .bank .chr 0 ((r 0).bit lock).not⟩]
  names := stackedIf ((r 0).bit 0)
  reset := clear [0]
  write := onRom [set 0 (addr &&& 0x7ff)]

/-- T-262 latches the address for the game and the data for the bank inside it. Address bit 13
locks the game until reset. -/
def t262 : Board where
  name := "BMC-T-262"
  source := "https://www.nesdev.org/wiki/NES_2.0_Mapper_265"
  cpu :=
    let outer := ((r 0).bits 8 2 <<< 5) ||| ((r 0).bits 5 2 <<< 3)
    let low := .pick ((r 0).bit 0) (r 1 &&& 6) (r 1)
    let high := .pick ((r 0).bit 7) (.pick ((r 0).bit 0) (r 1 ||| 1) (r 1)) 7
    [prg 0x8000 14 (outer ||| low), prg 0xc000 14 (outer ||| high)]
  names := stackedIf ((r 0).bit 1)
  reset := clear [0, 1]
  write := onRom [when ((r 0).bit 13).not [set 0 (addr &&& 0x3fff)], set 1 (data &&& 7)]

/-- Pegasus Golden Five. The latch at $8000 selects one of five games and can lock itself. The one
at $C000 selects a bank of the game. -/
def goldenFive : Board where
  name := "Pegasus 5 in 1"
  source := "https://www.nesdev.org/wiki/INES_Mapper_104"
  cpu := let game := (r 0 &&& 7) <<< 4
    [prg 0x8000 14 (game ||| r 1), prg 0xc000 14 (game ||| 15)]
  names := wiredNames
  -- A slow capacitor holds the game latch clear after power-on. The menu checks that its write at
  -- cycle 101,077 fails. Nobody measured when the latch wakes up.
  write := onRom [when (Expr.cycle.atLeast 150000) [set 2 1],
    when (addr.bit 14) [set 1 (data &&& 0xf)]
      [when ((r 2).both ((r 0).bit 3).not) [set 0 (data &&& 0xf)]]]

/-! ## Gouder's boards

The Huang-1 chip imitates three chips, each with its own registers, and a supervisor register
selects one. Registers 0 to 10 are those of `MMC3`, with the interrupt enable in 30. Those of
`VRC24` start at 12 and those of `MMC1` at 24. -/
namespace Huang

/-- The supervisor register. -/
def supervisor : Expr := r 11

/-- `mode` is 0 for the VRC2, 1 for the MMC3 and 2 for the MMC1. -/
def prgWindows (mode : Expr) (small : Bool) (wrap : Expr → Expr) : List Window :=
  prgSlots fun slot ↦
    let bank := if small then (r 28).bits 1 3 else r 28 &&& 0xf
    let mmc1 := within 1 slot (MMC1.prgBank (slot >= 2) 0 (lastPrg 14) 24 bank)
    wrap (.pick (mode.is 1) (MMC3.prgBank slot) (.pick mode mmc1 (VRC24.prgBank slot 12)))

def chrWindows (mode : Expr) (wrap : Nat → Expr → Expr) : List Window :=
  chrSlots fun slot ↦ wrap slot (.pick (mode.is 1) (MMC3.chrBank slot)
    (.pick mode (within 2 slot (MMC1.chrBank (slot >= 4) 24)) (VRC24.chrBank slot 12)))

def names (mode : Expr) : List Source :=
  pickNames (mode.is 1) (switchedNames (r 9)) (pickNames mode (MMC1.names 24) (stackedIf (r 14)))

def power : List Action :=
  MMC3.power ++ (List.range 8).map (fun i ↦ set (16 + i) 0xff) ++ set 13 1 :: MMC1.power 24

def write (mode : Expr) : List Action :=
  [when (mode.is 1) (MMC3.write ++ [when (hits 0xe000 0xe000) [set 30 (addr.bit 0)]])
    [when mode (MMC1.port 24) (VRC24.write2 (VRCPins.port ⟨[0], [1]⟩) 12)]]

/-- Only the MMC3 can interrupt, so its counter keeps quiet while another chip is selected. -/
def switched (mode : Expr) : List Action :=
  [when ((mode.is 1).both (r 30)) [.send .a12Counter 3 0] [.send .a12Counter 2 0]]

end Huang

/-- SOMARI-P. Bit 2 of the supervisor at $4100 is the top line of the pattern ROM. On most boards a
switch to the MMC1 also empties its shift register (`clears`). The Huang-2 chip counts the MMC1's
program banks in units of 8 KiB (`small`). -/
def somariP (clears : Bool := true) (small : Bool := false) : Board where
  name := "SOMARI-P"
  source := "https://www.nesdev.org/wiki/INES_Mapper_116"
  cpu := Huang.prgWindows (Huang.supervisor &&& 3) small id
  ppu := Huang.chrWindows (Huang.supervisor &&& 3) fun _ bank ↦
    (bank &&& 0xff) ||| ((r 11).bit 2 <<< 8)
  names := Huang.names (Huang.supervisor &&& 3)
  power := Huang.power ++ [set 11 1]
  write := [when (hits 0xe100 0x4100) ([set 11 (data &&& 7)] ++
      Huang.switched (Huang.supervisor &&& 3) ++
      if clears then [when ((r 11).bit 1) (MMC1.restart 24)] else [])] ++
    Huang.write (Huang.supervisor &&& 3)
  parts := [.a12Counter]

/-- Mario 5-in-1. The reset button selects the next game. The first one has 256 KiB of each ROM and
the others 128 KiB. Register 31 counts them. -/
def marioFiveInOne : Board :=
  let place := fun (shift : Nat) (bank : Expr) ↦
    let game := (1 <<< (17 - shift) : Nat)
    .pick (r 31) (((r 31 + 1) * game) ||| (bank &&& (game - 1 : Nat))) (bank &&& (2 * game - 1 : Nat))
  { somariP with
    name := "SOMARI-P (5-in-1)"
    cpu := Huang.prgWindows (Huang.supervisor &&& 3) false (place 13)
    ppu := Huang.chrWindows (Huang.supervisor &&& 3) fun _ ↦ place 10
    reset := [set 31 ((r 31 + 1) % 5), set 11 1] ++ Huang.switched 1 }

/-- SL-1632 has the supervisor at $A131, where the chip sees the same write. Three of its bits
drive the top line of the pattern ROM, one for each part of the pattern tables. -/
def sl1632 : Board where
  name := "SL-1632"
  source := "https://www.nesdev.org/wiki/INES_Mapper_014"
  -- The page names no work RAM, and the only game has none. A header can still ask for it.
  cpu := ⟨0x6000, 13, .pick ((r 11).bit 1) MMC3.workWindow.source (.bank .work 0)⟩ ::
    Huang.prgWindows ((r 11).bit 1) false id
  ppu := Huang.chrWindows ((r 11).bit 1) fun slot bank ↦
    (bank &&& 0xff) ||| ((r 11).bit (if slot < 4 then 3 else if slot < 6 then 5 else 7) <<< 8)
  names := Huang.names ((r 11).bit 1)
  power := Huang.power
  write := Huang.write ((r 11).bit 1) ++
    [when (addr.is 0xa131) ([set 11 data] ++ Huang.switched ((r 11).bit 1))]
  parts := [.a12Counter]

def boards : List Entry := [
  { mapper := 14, board := sl1632 },
  { mapper := 40, board := ntdec2722 },
  { mapper := 40, submappers := [1], board := ntdec2722 (latch := true) },
  { mapper := 41, board := caltron },
  { mapper := 42, board := marioBaby },
  { mapper := 42, submappers := [2], board := ac08 },
  { mapper := 43, board := tonyI },
  { mapper := 46, board := rumbleStation },
  { mapper := 50, board := n32 },
  { mapper := 51, board := ballGames },
  { mapper := 51, submappers := [1], board := ballGames (older := true) },
  { mapper := 53, board := supervision },
  { mapper := 54, board := novelDiamond },
  { mapper := 55, board := malee },
  { mapper := 56, board := kaiserMario3 },
  { mapper := 57, board := gk47 },
  { mapper := 58, board := wq1806 },
  { mapper := 59, board := t3h53 },
  { mapper := 60, board := resetFourInOne },
  { mapper := 61, board := ntdec0324 },
  { mapper := 61, submappers := [1], board := ntdec0324 (wide := true) },
  { mapper := 62, board := super700 },
  { mapper := 63, board := th2291 10 },
  { mapper := 63, submappers := [1], board := th2291 9 },
  { mapper := 81, board := n715021 },
  { mapper := 91, board := jy830623C },
  { mapper := 91, submappers := [1], board := ej006 },
  { mapper := 103, board := dokiDokiPanic },
  { mapper := 104, board := goldenFive },
  { mapper := 106, board := discreteMario3 },
  { mapper := 107, board := magicseries },
  { mapper := 108, board := manuUnknown },
  { mapper := 108, submappers := [1], board := manu 0xf000 0 },
  { mapper := 108, submappers := [2], board := manu 0xe000 0 },
  { mapper := 108, submappers := [3], board := manu 0x8000 0 },
  { mapper := 108, submappers := [4], board := manu 0x8000 1 },
  { mapper := 116, board := somariP },
  { mapper := 116, submappers := [1], board := somariP (clears := false) },
  { mapper := 116, submappers := [2], board := somariP (small := true) },
  { mapper := 116, submappers := [3], board := marioFiveInOne },
  { mapper := 117, board := futureMedia },
  { mapper := 120, board := lh15 },
  { mapper := 122, board := jy043 },
  { mapper := 125, board := lh32 },
  { mapper := 128, board := t262 },
  { mapper := 129, board := wq1806 }]

end Lemurs.NES.Boards.MulticartsA
