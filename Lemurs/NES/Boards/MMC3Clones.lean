import Lemurs.NES.Boards.Nintendo

/-!
# Unlicensed boards that extend an MMC3

Registers 0 to 10 are the MMC3's, as `Boards.Nintendo` lists them. Each board
adds its own from 11 up.
-/
namespace Lemurs.NES.Boards
namespace MMC3Clones
open Syntax MMC3
open Expr (pick)

private def wiki (title : String) : String := "https://www.nesdev.org/wiki/" ++ title

/-- Pattern windows whose line A18 depends on the half of the pattern space. -/
private def chrHalves (high : Nat → Expr) : List Window :=
  chrSlots fun i ↦ chrBank i ||| (high (i / 4) <<< 8)

/-- While `on` is 1, `bank` selects 16 KiB of program for both halves. With
`wide`, A14 replaces its low bit. `wire` adds the lines outside the MMC3. -/
private def override (on bank wide : Expr) (wire : Expr → Expr := id) : List Window :=
  prgSlots fun i ↦ wire (.pick on (quarterBank bank wide i) (prgBank i))

/-- An MMC3A clone with a pattern line A18 for each half of the pattern space.
Reading the same register tells the game its language. -/
def sl5020b : Board :=
  let mine := (addr &&& 0xe100).is 0x4100
  { mmc3 (chip := 1) with
    name := "SL-5020B"
    source := wiki "INES_Mapper_012"
    ppu := chrHalves fun half ↦ (r 11).bit (4 * half)
    write := when mine [set 11 data] :: MMC3.write
    -- All known copies read the value for Chinese text.
    read := [{ condition := mine, value := (.openBus &&& 0xfe) ||| 1 }] }

/-- A protection chip reverses six bits of the data for $8001 and can replace the
banks at $A000, $C000 and $E000. Registers 14 to 16 hold $40 plus that bank. -/
def a9711 : Board :=
  -- Only the A9713 has more than 256 KiB of program. It wires A18 to $5180.
  let large := Expr.lessThan 1 (.banks .prg 18)
  let bank := fun i e ↦ prg (0x8000 + 0x2000 * i) 13 ((e &&& 0x1f) ||| (r 17 <<< 5))
  let replaced := fun i own ↦ bank i (.pick (r own) (r own) (prgBank i))
  let use := fun own ↦ [set own (r 12 ||| 0x40)]
  { mmc3 with
    name := "Kasheng A9711 and A9713"
    source := wiki "INES_Mapper_121"
    cpu := [workWindow, bank 0 (prgBank 0), replaced 1 16, replaced 2 15, replaced 3 14]
    ppu := chrHalves fun half ↦ .pick large (r 17) half
    write := [
      when ((addr &&& 0xf000).is 0x5000) [set 11 (data &&& 3)],
      when ((addr &&& 0xf180).is 0x5180) [set 17 (data.bit 7)],
      when ((addr &&& 0xe003).is 0x8003)
        ([set 13 (data &&& 0x3f), set 8 data] ++ cases (data &&& 0x3f) [
          (0x26, use 14), (0x28, use 15), (0x2a, use 16), (0x2c, [when (r 12) (use 14)]),
          (0x2f, []), (0x20, use 14), (0x29, use 14), (0x2b, use 14), (0x3c, use 14),
          (0x3f, use 14)] (clear [14, 15, 16]))
        (when ((addr &&& 0xe001).is 0x8001) (set 12 (data.wires [0, 1, 2, 3, 4, 5]) ::
          cases (r 13) [(0x26, use 14), (0x28, use 15), (0x2a, use 16)]) :: MMC3.write)]
    read := [{
      condition := (addr &&& 0xf000).is 0x5000
      value := Expr.const 0x00428383 >>> (r 11 * 8) }] }

/-- The MMC3's index lines are crossed, and $5800 can replace its program banks. -/
def h2288 : Board := { mmc3 with
  name := "Kasheng H2288"
  source := wiki "INES_Mapper_123"
  -- The page draws bank bit 1 at D4. The boot code of Earthworm Jim 2 needs D3.
  cpu := workWindow :: override ((r 11).bit 6) ((r 11).wires [5, 2, 3, 0]) ((r 11).bit 1)
  write := [
    when ((addr &&& 0xf800).is 0x5800) [set 11 data],
    when ((addr &&& 0xe001).is 0x8000)
      [set 8 ((data &&& 0xf8) ||| lookup [0, 3, 1, 5, 6, 7, 2, 4] data)] MMC3.write] }

/-- Which wire selects the second megabyte of program on a TEC9719 board. -/
inductive Chips where
  /-- One chip takes lines A20 and A21. -/
  | one
  /-- A21 selects one of two chips of 1 MiB. -/
  | byA21
  /-- Bit 2 of $6001 selects one of two chips of 1 MiB. -/
  | byMode

/-- A multicart chip that also acts as an UNROM, ANROM or NROM board. Registers
11 to 14 are $6000 to $6003, and 15 is the last write to $A000. `swapped` crosses
two outer pattern lines, and `inverted` turns the interrupt latch around. -/
def tec9719 (swapped inverted : Bool) (chips : Chips) : Board :=
  let (outer, misc, tiles, mode) := (r 11, r 12, r 13, r 14)
  let (shifted, a20, a21) := (mode.bit 3, outer.bit 4, (outer.bit 5).not)
  let line20 : Expr := match chips with
    | .one => (a21 <<< 1) ||| a20
    | .byA21 => a21
    | .byMode => misc.bit 2
  let inner := fun (i : Nat) ↦
    let (own, first, low) := (prgBank i, prgBank 0, (i : Expr))
    let byMode := fun zero one two three ↦
      pick (mode.bit 1) (pick (mode.bit 0) three two) (pick (mode.bit 0) one zero)
    let nrom128 := (first &&& 0xfe) ||| (i % 2 : Nat)
    -- UNROM and ANROM shift the chip's bank numbers by one and two lines.
    pick shifted
      (byMode (((own >>> 1) <<< 2) ||| (own &&& 3))
        (if i < 2 then (first <<< 1) ||| low else own)
        (if i < 2 then (own <<< 2) ||| (own &&& 3) else own) ((first <<< 2) ||| low))
      (byMode own nrom128 nrom128 ((first &&& 0xfc) ||| low))
  let bank := fun (i : Nat) ↦
    pick (outer.bit 6) ((inner i &&& 0xf) ||| (outer.bit 0 <<< 4)) (inner i &&& 0x1f) |||
      (outer.bits 1 2 <<< 5) ||| (line20 <<< 7)
  let (a18, a19) := if swapped then (a21, a20) else (a20, a21)
  let tile := fun (i : Nat) ↦
    pick (mode.bit 4) (((tiles &&& 0xf) <<< 3) ||| (i : Expr)) (chrBank i &&& 0x7f) |||
      (pick (outer.bit 7) (outer.bit 3) ((chrBank i).bit 7) <<< 7) |||
      (a18 <<< 8) ||| (a19 <<< 9) ||| (outer.bit 2 <<< 10)
  -- Bits 4 to 6 of $6002 lock bits 1 to 3. Bit 7 locks the upper half, itself included.
  let kept := ((tiles >>> 3) &&& 0xe) ||| (tiles.bit 7 * 0xf0)
  let unlocked := fun i ↦ when (mode.bit 7) [] [set i data]
  let asserted := (r 10).bit 7
  { mmc3 with
    name := "TEC9719"
    source := wiki "NES_2.0_Mapper_534"
    cpu := workRam :: prgSlots bank
    ppu := chrSlots tile
    names := pickNames (mode.bit 5) (single ((r 6).bit 4))
      (pickNames ((misc.bit 1).both ((r 15).bit 1)) (single ((r 15).bit 0)) (switchedNames (r 9)))
    reset := clear [11, 12, 13, 14]
    write := [
      when ((Expr.addrIn 0x6000 0x7fff).both asserted) (cases (addr &&& 3) [
        (0, [unlocked 11]), (1, [unlocked 12]),
        (2, [set 13 ((tiles &&& kept) ||| (data &&& (kept ^^^ 0xff)))]), (3, [unlocked 14])]),
      -- The shifted modes only reach odd registers, and modes D and F only $8001.
      when (addr.atLeast 0x8000) (
        [set 16 (pick shifted (pick ((mode &&& 5).is 5) 1 (port ||| 1)) port),
         when ((r 16).is 2) [set 15 data]] ++
        send (r 16) (if inverted then pick ((r 16).is 4) (data ^^^ 0xff) data else data))]
    -- The menu reads a solder pad on line A0 of the program ROM.
    read := [rewired (misc.bit 0) ((List.range 4).map bank) (padLines 1)] }

/-- An MMC3 clone for multicarts that can also act as an NROM or CNROM board.
Registers 11 to 13 are $6000 to $6002. -/
def t4a54a : Board :=
  let (mode, outer) := (r 11, r 12)
  let nrom := outer.bit 7
  let inner := fun (i : Nat) ↦ pick nrom (pick (outer.bit 3)
    ((prgBank 0 &&& 0xfe) ||| (i % 2 : Nat)) ((prgBank 0 &&& 0xfc) ||| (i : Expr))) (prgBank i)
  let bank := fun (i : Nat) ↦
    pick (outer.bit 2) ((inner i &&& 0xf) ||| (outer.bit 0 <<< 4)) (inner i &&& 0x1f) |||
      (outer.bit 1 <<< 5) ||| (mode.bit 4 <<< 6)
  let tile := fun (i : Nat) ↦
    let own := pick (mode.bit 3) ((r 13 <<< 3) ||| (i : Expr)) (chrBank i)
    -- The size bit is $6001.6. The text for $6002 on the page says $6000.6.
    pick (outer.bit 6) ((own &&& 0x7f) ||| (outer.bit 4 <<< 7)) (own &&& 0xff) |||
      (outer.bit 5 <<< 8) ||| (mode.bit 5 <<< 9)
  let unlocked := fun (acts : List Action) ↦ when (mode.bit 7) [] acts
  { mmc3 with
    name := "T4A54A"
    source := wiki "INES_Mapper_134"
    cpu := workWindow :: prgSlots bank
    ppu := chrSlots tile
    reset := clear [11, 12, 13]
    write := when (Expr.addrIn 0x6000 0x7fff) (cases (addr &&& 3) [
      (0, [unlocked [set 11 data]]), (1, [unlocked [set 12 data]]),
      (2, [when (mode.bit 7) [set 13 ((r 13 &&& 0xfc) ||| (data &&& 3))] [set 13 data]])]) ::
      -- NROM mode holds the chip's A13 and A14 low. No image shows whether writes see that.
      onRom (send (pick nrom (port &&& 1) port) data)
    read := [{ condition := (addr.atLeast 0x8000).both (mode.bit 6), value := .pin .switches }]
    alwaysWork := false }

/-- MMC3 registers with the MMC2's pattern latches. Reading tile $FD or $FE
selects one of two 4 KiB banks for its half. Bank 0 is RAM. All 16 bytes of a
tile reach the latch, because the games read $1FD0 and $1FE0 through $2007. -/
def fireEmblem : Board :=
  let half := fun start bank ↦ ⟨start, 12, .pick (bank >>> 2)
    (.bank .chr (bank >>> 2)) (.bank .chrRam 0)⟩
  { mmc3 with
    name := "MMC3 with MMC2 latches"
    source := wiki "INES_Mapper_165"
    ppu := [half 0 (pick (r 11) (r 1) (r 0)), half 0x1000 (pick (r 12) (r 4) (r 2))]
    fetched := cases (addr &&& 0x3ff0) [(0x0fd0, [set 11 0]), (0x0fe0, [set 11 1]),
      (0x1fd0, [set 12 0]), (0x1fe0, [set 12 1])]
    legacyChrRam := 4096 }

/-- $5000 can replace the program banks. A12 selects one half of 512 KiB of patterns. -/
def a98402 : Board := { mmc3 with
  name := "Kasheng A98402"
  source := wiki "INES_Mapper_187"
  cpu := workWindow :: override ((r 11).bit 7) ((r 11).bits 1 4) ((r 11).bit 5)
  ppu := chrHalves fun half ↦ half
  write := when ((addr &&& 0xf001).is 0x5000) [set 11 data] :: MMC3.write
  -- The one known reader only needs bit 7.
  read := [{ condition := (addr &&& 0xf000).is 0x5000, value := 0x80 }] }

/-- Every write from $4020 to $7FFF selects 32 KiB of program. The variants put the
number in either half of the byte, so the halves are combined. -/
def txc22017 : Board := { mmc3 with
  name := "TXC 01-22017-000"
  source := wiki "INES_Mapper_189"
  cpu := [prg 0x8000 15 (r 11)]
  write := when (Expr.addrIn 0x4020 0x7fff) [set 11 ((data >>> 4) ||| (data &&& 0xf))] ::
    MMC3.write
  alwaysWork := false }

/-- An MMC3 that sees pattern address A11 as its A10, which doubles each bank.
`a11` says what its own A11 sees in each 2 KiB. -/
def doubled (a11 : Nat → Nat) : Board := { mmc3 with
  name := "MMC3 with 2 KiB and 4 KiB pattern banks"
  source := wiki "INES_Mapper_197"
  ppu := (List.range 4).map fun i ↦
    chr (0x800 * i) 11 (chrBank (i / 2 * 4 + a11 (i % 2) * 2 + i % 2)) }

/-- The 2-in-1 adds an outer register on the work RAM's wires. -/
def doubledTwoInOne : Board := { doubled fun _ ↦ 0 with
  cpu := prgWindows fun n ↦
    pick ((r 11).bit 3) ((n &&& 0xf) ||| ((r 11).bit 0 <<< 4)) (n &&& 0x1f)
  write := when ramWrite [set 11 data] ::
    MMC3.write
  alwaysWork := false }

/-- $5007 selects how the chip's registers are scrambled. Registers 11 to 13 are
$5000, $5001 and $5007. `wide` extends both outer banks to three bits. -/
def sugarSoftec (wide : Bool) : Board :=
  let (mode, outer, pattern) := (r 11, r 12, r 13)
  let (prgHigh, chrHigh) := if wide then (outer.wires [3, 1, 0], outer.bits 1 3)
    else (outer.bits 0 2, outer.bits 2 2)
  let split := mode.bit 6
  let inner := fun (shift : Nat) (line bank : Expr) ↦
    pick split (bank &&& ((1 <<< shift - 1 : Nat) : Expr) ||| (line <<< shift))
      (bank &&& ((1 <<< (shift + 1) - 1 : Nat) : Expr))
  let scrambled := fun (tables : List (Nat × List Nat)) e ↦
    tables.foldr (fun (n, digits) rest ↦ pick (pattern.is n) (lookup digits e) rest) e
  { mmc3 with
    name := if wide then "UNL-8237A" else "UNL-8237"
    source := wiki "INES_Mapper_215"
    cpu := workWindow :: override (mode.bit 7) (mode &&& 0xf) (mode.bit 5) fun n ↦
      inner 4 (outer.bit 4) n ||| (prgHigh <<< 5)
    ppu := chrWindows fun n ↦ inner 7 (outer.bit 5) n ||| (chrHigh <<< 8)
    power := MMC3.power ++ [set 12 0xf]
    reset := [set 11 0, set 12 0xf, set 13 0]
    write := cases (addr &&& 0xf007) [(0x5000, [set 11 data]), (0x5001, [set 12 data]),
        (0x5007, [set 13 (data &&& 7)])] ++ [
      when (addr.atLeast 0x8000) (
        set 14 (scrambled [(1, [3, 2, 0, 4, 1, 5, 6, 7]), (3, [5, 0, 1, 2, 3, 7, 6, 4]),
          (4, [3, 1, 0, 4, 2, 5, 6, 7])] port) ::
        send (r 14) (pick (r 14) data ((data &&& 0xf8) ||| scrambled [
          (1, [0, 2, 6, 1, 7, 3, 4, 5]), (2, [0, 5, 4, 1, 7, 2, 6, 3]),
          (3, [0, 6, 3, 7, 5, 2, 4, 1]), (4, [0, 2, 5, 3, 6, 1, 7, 4])] (data &&& 7))))] }

/-- $8002 switches to a second set of bank registers with their own numbers and
reversed data. Registers 16 to 23 hold those pattern banks, 24 to 27 the
program banks, 12 the upper bits of the next pattern bank and 13 the outer bank. -/
def a9461 : Board :=
  let (extended, index) := (r 11, r 8 &&& 0x3f)
  let setExtended := [
    when ((index.atLeast 0x23).both (index.lessThan 0x27))
      [.setAt 24 (6 - (index &&& 7)) 4 (data.wires [2, 3, 4, 5])],
    when ((index.atLeast 8).both (index.lessThan 0x20)) [when (index.bit 0)
      [when (index.bit 4) [.setAt 20 (index >>> 2) 4 ((data >>> 1) ||| r 12)]
        [.setAt 16 (index >>> 1) 4 ((data >>> 1) ||| index.bit 1 ||| r 12)]]
      [set 12 ((data &&& 7) <<< 4)]]]
  { mmc3 with
    name := "Kasheng A9461"
    source := wiki "INES_Mapper_219"
    cpu := workWindow :: (List.range 4).map fun i ↦ prg (0x8000 + 0x2000 * i) 13
      ((pick extended (r (24 + i)) (prgBank i) &&& 0xf) ||| (r 13 <<< 4))
    ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10
      ((pick extended (r (16 + i)) (chrBank i) &&& 0x7f) ||| (r 13 <<< 7))
    -- Toy Story selects the second set first, so that set also starts at the fixed banks.
    power := MMC3.power ++ [set 13 3, set 25 1, set 26 0xe, set 27 0xf]
    write := cases (addr &&& 0xd003) [(0x5002, [set 13 ((r 13).withBits 0 1 data)]),
        (0x5003, [set 13 ((r 13).withBits 1 1 (data.bit 5))])] ++ [
      when ((addr &&& 0xe003).is 0x8002) [set 11 (data.bit 5), set 8 data]
        [when (((addr &&& 0xe001).is 0x8001).both extended) setExtended MMC3.write]] }

/-- An MMC3A clone with a small protection table. The page names no registers. The
game writes 0 to 3 to $4345 and $5D82 and waits for this table in the low bits.
Both addresses fit the decoder of mappers 12 and 116, which use the same chip. -/
def contraFighter : Board :=
  let mine := (addr &&& 0xe100).is 0x4100
  { mmc3 (chip := 1) with
    name := "Contra Fighter"
    source := wiki "INES_Mapper_238", evidence := .program
    write := when mine [set 11 (data &&& 3)] :: MMC3.write
    read := [{ condition := mine, value := lookup [0, 2, 2, 3] (r 11) }] }

/-- The registers take their value from address lines A0 to A7, and A10 replaces A0.
Queen Bee V adds a multiplexer on program line A13. It only matters while bit 6
of the bank select is set, and neither game sets it. -/
def nitra : Board := { mmc3 with
  name := "Nitra"
  source := wiki "INES_Mapper_250"
  write := onRom (send (addr.wires [14, 13, 10]) (addr &&& 0xff)) }

/-- Work RAM answers scrambled with the value of $A001 until the first write to $8000. -/
def pikachuY2K : Board := { mmc3 with
  name := "Pikachu Y2K"
  source := wiki "INES_Mapper_254"
  reset := [set 11 0]
  write := when ((addr &&& 0xe001).is 0x8000) [set 11 1] :: MMC3.write
  read := [{
    condition := (Expr.addrIn 0x6000 0x7fff).both ((r 10).bit 7 |>.both (r 11).not)
    value := .mapped ^^^ r 10 }] }

end MMC3Clones

open MMC3Clones in
def MMC3Clones.boards : List Entry := [
  { mapper := 12, board := sl5020b },
  { mapper := 121, board := a9711 },
  { mapper := 123, board := h2288 },
  { mapper := 126, board := tec9719 true false .one },
  { mapper := 126, submappers := [1], board := tec9719 true false .byA21 },
  { mapper := 126, submappers := [2], board := tec9719 true false .byMode },
  { mapper := 134, board := t4a54a },
  { mapper := 165, board := fireEmblem },
  { mapper := 187, board := a98402 },
  { mapper := 189, board := txc22017 },
  { mapper := 197, board := doubled fun _ ↦ 0 },
  { mapper := 197, submappers := [1], board := doubled fun _ ↦ 1 },
  { mapper := 197, submappers := [2], board := doubled id },
  { mapper := 197, submappers := [3], board := doubledTwoInOne },
  { mapper := 215, board := sugarSoftec false },
  { mapper := 215, submappers := [1], board := sugarSoftec true },
  { mapper := 219, board := a9461 },
  { mapper := 238, board := contraFighter },
  { mapper := 250, board := nitra },
  { mapper := 254, board := pikachuY2K },
  { mapper := 422, board := tec9719 false false .one },
  { mapper := 422, submappers := [1], board := tec9719 false false .byA21 },
  { mapper := 422, submappers := [2], board := tec9719 false false .byMode },
  { mapper := 534, board := tec9719 false true .one },
  { mapper := 534, submappers := [1], board := tec9719 false true .byA21 },
  { mapper := 534, submappers := [2], board := tec9719 false true .byMode }]

end Lemurs.NES.Boards
