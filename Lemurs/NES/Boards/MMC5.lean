import Lemurs.NES.Boards.Nintendo

/-!
# The MMC5

The chip follows every PPU read. Three reads of one name table address end a
line, and the read after them starts the next one. From there the chip counts
reads, so it knows which tile the PPU fetches and whether it fetches sprites. It
uses that to swap pattern banks between sprites and background, to give each
tile its own bank and palette, and to draw a second picture beside the first.

A low level on pin 92 would disable this. The model keeps the pin high.
Nintendo's boards wire CHR A0 to A2 to the PPU ("CL mode"), so the split region
shares the PPU's fine scroll. The MMC5A's timer and pins are not modeled. The chip
also ends its frame when the program reads $2002 in the vertical blank. That read
never reaches this model, and the quiet PPU has ended the frame by then.
-/
namespace Lemurs.NES.Boards
open Syntax

namespace MMC5

/-! ## Registers -/

def prgMode := 0
/-- `3 - $5101`. Each step halves the pattern banks, down to 1 KiB at zero. -/
def chrShift := 1
/-- $5102 and $5103. The values 2 and 1 together unlock the RAM. -/
def keys := 2
def ramMode := 4
def nameMap := 5
def fillTile := 6
/-- The attribute byte with the color from $5107 in all four quarters. -/
def fillColors := 7
/-- $5113 to $5117. -/
def prgBanks := 8
def chrHigh := 13
def splitMode := 14
def splitScroll := 15
/-- $5120 to $512B with all ten bits. Sprites use the first eight. -/
def chrBanks := 16
def splitBank := 28
def irqLine := 29
def irqOn := 30
def factors := 31
/-- $2000 bit 5, for sprites of 8 pixels × 16 pixels. -/
def tall := 33
/-- $2001 shows the background or the sprites. -/
def shows := 34
/-- The program wrote $5128 to $512B last. Sprites of 8 lines keep this at 0. -/
def lastSet := 35
def pcmMode := 36
def pcmZero := 37
/-- Some name table or pattern byte may have to come from the chip. -/
def special := 38
/-- The pattern windows show the background set, $5128 to $512B. -/
def backSet := 39

/-! The line detector. -/

def lastRead := 40
/-- Reads in a row that repeated a name table address. -/
def repeats := 41
def inFrame := 42
def line := 43
def pending := 44
/-- Four times the tile that the PPU fetches, plus the number of the read. The
34 tiles of a line start at dot 321 of the line before. Sprites follow at 136. -/
def place := 45
/-- CPU cycles left until the chip notices that the PPU stopped reading. -/
def quiet := 46
/-- The PPU fetches background tiles. -/
def back := 47
def splitLine := 48
/-- The byte of extended RAM that belongs to the current tile. -/
def extra := 49

/-! ## Program memory -/

/-- Work RAM. Bit 2 of the bank selects the second of two chips. A board with a
single chip of up to 32 KiB leaves the bus open there. 64 KiB stand for two
chips, and a single chip of 128 KiB uses bit 2 and bit 3 as address lines. -/
def ram (bank : Expr) : Source :=
  let size : Expr := .banks .work 13
  let chip := fun n ↦ Source.bank .work n (((r keys).is 2).both ((r (keys + 1)).is 1))
  .pick (size.is 2) (chip (bank.bit 2))
    (.pick ((size.lessThan 8).both (bank.bit 2)) .nothing (chip (bank &&& 15)))

/-- The bank in one of the four 8 KiB windows from $8000 up. Bit 7 selects ROM. -/
def prgBank (slot : Nat) : Expr :=
  let all := (r (prgBanks + 4) &&& 0xfc) ||| (slot : Expr)
  let half := (r (prgBanks + slot / 2 * 2 + 2) &&& 0xfe) ||| ((slot % 2 : Nat) : Expr)
  .pick ((r prgMode).atLeast ((3 - slot / 2 : Nat) : Expr)) (r (prgBanks + slot + 1))
    (.pick (r prgMode) half all)

def prgWindow (slot : Nat) : Window :=
  let bank := prgBank slot
  ⟨0x8000 + 0x2000 * slot, 13, .pick (bank.bit 7) (.bank .prg (bank &&& 0x7f)) (ram bank)⟩

/-! ## Pattern memory -/

/-- The bank in one of the eight 1 KiB windows. A larger bank takes the register
of its last window, and the PPU drives the low address lines. -/
def chrBank (slot : Nat) : Expr :=
  let low := ((1 : Expr) <<< r chrShift) - 1
  let last := (slot : Expr) ||| low
  let bank := .pick (r backSet) (.regAt (chrBanks + 8) last 4) (.regAt chrBanks last 8)
  (bank - (bank &&& low)) ||| ((slot : Expr) &&& low)

/-- A write stores ten bits. Larger banks shift $5130 out at the top. -/
def chrValue : Expr :=
  ((((r chrHigh <<< 8) ||| data) <<< r chrShift) ||| data.bit 0) &&& 0x3ff

/-- While the PPU draws, the fetches choose the set. Otherwise $2007 reaches the
set that the program wrote last. Sprites of 8 pixels × 8 pixels leave $5128 to
$512B unused. -/
def chooseSet : Action :=
  set backSet ((r tall).both (.pick (r quiet) ((r shows).both (r back)) (r lastSet)))

/-! ## Name tables -/

/-- What $5105 selects for one of the four tables. Extended RAM answers in its
modes 0 and 1. The chip supplies the bytes of the other cases itself. -/
def nameSource (i : Nat) : Source :=
  let choice := (r nameMap).bits (2 * i) 2
  .pick (choice.lessThan 2) (page choice)
    (.pick ((choice.is 2).both ((r ramMode).lessThan 2)) (.bank .inner 0) .nothing)

def chooseSpecial : Action :=
  let odd := r nameMap &&& 0x55
  let high := (r nameMap >>> 1) &&& 0x55
  let fills := (high &&& odd).isNot 0
  let blanks := (high.isNot 0).both ((r ramMode).atLeast 2)
  let splits := ((r splitMode).bit 7).both ((r ramMode).lessThan 2)
  set special ((fills.either blanks).either (((r ramMode).is 1).either splits))

/-- The chip replaces bytes of the background while the PPU draws. The page does
not say what happens before line 0, when the PPU already fetches two tiles. Two
of three reference emulators replace them too. -/
def replaces : Expr := (((r quiet).isNot 0).both (r shows)).both (r back)

def tile : Expr := r place >>> 2
/-- 0 for the name, 1 for the attributes, 2 and 3 for the patterns. -/
def step : Expr := r place &&& 3
/-- Two bits in all four quarters of an attribute byte. -/
def spread (color : Expr) : Expr := (color &&& 3) * 0x55

def inSplit : Expr :=
  ((r splitMode).bit 7).both ((r ramMode).lessThan 2)
    |>.both ((tile.lessThan (r splitMode &&& 31)).isNot ((r splitMode).bit 6))

/-- The split region reads its names and colors from extended RAM, at the same
column of the screen and at its own line. -/
def splitByte : Expr :=
  let column := tile &&& 31
  let y := r splitLine
  let colors : Expr := .peek .inner ((0x3c0 ||| ((y >>> 5) <<< 3)) ||| (column >>> 2))
  let corner := (y.bit 4 <<< 2) ||| (column &&& 2)
  .pick (step.is 0) (.peek .inner (((y >>> 3) <<< 5) ||| column))
    (.pick (step.is 1) (spread (colors >>> corner))
      (.peek .chr ((r splitBank <<< 12) ||| (addr &&& 0xfff))))

/-- Each tile's own palette and 4 KiB bank. $5130 acts at once here. -/
def extraByte : Expr :=
  .pick (step.is 1) (spread (r extra >>> 6))
    (.peek .chr ((((r chrHigh <<< 6) ||| (r extra &&& 63)) <<< 12) ||| (addr &&& 0xfff)))

def supply : List Reply :=
  let choice := (r nameMap >>> (((addr >>> 10) &&& 3) <<< 1)) &&& 3
  let ofNames := addr.atLeast 0x2000
  [{ condition := (r special).not, value := .mapped },
   { condition := replaces.both inSplit, value := splitByte },
   { condition := (replaces.both ((r ramMode).is 1)).both (step.isNot 0), value := extraByte },
   { condition := ofNames.both (choice.is 3)
     value := .pick ((addr &&& 0x3c0).is 0x3c0) (r fillColors) (r fillTile) },
   { condition := ofNames.both ((choice.is 2).both ((r ramMode).atLeast 2)), value := 0 }]

/-! ## Lines -/

/-- Forget the last address and wait for the first tile after the two that the
PPU fetches ahead. -/
def lose : List Action :=
  [set inFrame 0, set lastRead 0, set repeats 0, set place 8, set back 1, chooseSet]

def leaveFrame : List Action := [set pending 0, set line 0] ++ lose

/-- The compare value 0 never matches, because the count has just gone up. -/
def startLine : List Action :=
  [set lastRead addr, set repeats 0, set place 10, set back 1,
   when (r inFrame)
     [set line (r line + 1), when ((r line).is (r irqLine)) [set pending 1],
      when ((r line).is 240) leaveFrame]
     [set inFrame 1, set line 0, set pending 0, set splitLine (r splitScroll)],
   chooseSet]

/-- The split region has its own line count. It skips the attributes as the PPU
does, unless $5201 starts below them. -/
def nextSplitLine : Expr :=
  .pick (r inFrame) (.pick ((r splitLine).is 239) 0 ((r splitLine + 1) &&& 0xff)) (r splitScroll)

/-- Count one read. The second of the two idle reads at the end of a line
repeats an address. The next line then starts at the third tile. -/
def followRead : List Action :=
  [when (r quiet).not [set quiet 4, chooseSet],
   set quiet 4,
   when ((r repeats).is 2) startLine [
     when (((r ramMode).is 1).both (step.is 0)) [set extra (.peek .inner (addr &&& 0x3ff))],
     when ((addr.is (r lastRead)).both ((addr >>> 12).is 2))
       [set repeats (r repeats + 1), when ((r place).is 9) [set place 7]]
       [set lastRead addr, set repeats 0],
     set place (r place + 1),
     when ((r place).is 136) [set back 0, chooseSet],
     when ((r place).is 168) [set place 0, set back 1, chooseSet, set splitLine nextSplitLine]]]

/-! ## The CPU's side -/

/-- The sound chip keeps its level on a zero, and the program can ask for an
interrupt instead. -/
def sample (value : Expr) : List Action :=
  [set pcmZero value.not, when value [.send .mmc5Sound 0x5011 value]]

def write : List Action :=
  [when (addr.lessThan 0x5000)
    (cases addr [
      (0x2000, [set tall (data.bit 5), set lastSet ((r lastSet).both (r tall)), chooseSet]),
      -- Turning the picture off ends the frame but keeps a pending interrupt.
      (0x2001, [when (data &&& 0x18) [when (r shows).not leaveFrame] lose,
        set shows ((data &&& 0x18).isNot 0), chooseSet]),
      (0x4014, leaveFrame)])
    [when (addr.lessThan 0x5c00) (
      [when ((addr &&& 0xfff0).is 0x5120)
        [when ((addr &&& 15).lessThan 12)
          [.setAt chrBanks (addr &&& 15) 12 chrValue,
           set lastSet ((addr.bit 3).both (r tall)), chooseSet]]
        (cases addr [
          (0x5010, [set pcmMode data]),
          (0x5011, [when ((r pcmMode).bit 0).not (sample data)]),
          (0x5100, [set prgMode (data &&& 3)]),
          (0x5101, [set chrShift (3 - (data &&& 3))]),
          (0x5102, [set keys (data &&& 3)]),
          (0x5103, [set (keys + 1) (data &&& 3)]),
          (0x5104, [set ramMode (data &&& 3), chooseSpecial]),
          (0x5105, [set nameMap data, chooseSpecial]),
          (0x5106, [set fillTile data]),
          (0x5107, [set fillColors (spread data)]),
          (0x5117, [set (prgBanks + 4) (data ||| 0x80)]),
          (0x5130, [set chrHigh (data &&& 3)]),
          (0x5200, [set splitMode data, chooseSpecial]),
          (0x5201, [set splitScroll data]),
          (0x5202, [set splitBank data]),
          (0x5203, [set irqLine data]),
          (0x5204, [set irqOn (data.bit 7)]),
          (0x5205, [set factors data]),
          (0x5206, [set (factors + 1) data])]
          [when (Expr.addrIn 0x5113 0x5116) [.setAt prgBanks (addr - 0x5113) 4 data]
            [when ((addr.lessThan 0x5008).either (addr.is 0x5015)) [.send .mmc5Sound addr data]]])])
      -- Modes 0 and 1 accept bytes only while the PPU draws.
      [when ((addr.lessThan 0x6000).both
          (.pick ((r ramMode).lessThan 2) (r inFrame) ((r ramMode).is 2)))
        [.poke .inner addr data]]]]

def read : List Reply :=
  let product := r factors * r (factors + 1)
  [{ condition := addr.is 0x5204, value := (r pending <<< 7) ||| (r inFrame <<< 6)
     actions := [set pending 0] },
   { condition := addr.is 0x5205, value := product &&& 0xff },
   { condition := addr.is 0x5206, value := product >>> 8 },
   -- Bit 0 reads 1 on the later MMC5A.
   { condition := addr.is 0x5010, value := (r pcmMode &&& 0x80) * r pcmZero
     actions := [set pcmZero 0] },
   { condition := addr.is 0x5015, value := .ask .mmc5Sound addr },
   { condition := (Expr.addrIn 0x5c00 0x5fff).both ((r ramMode).atLeast 2)
     value := .peek .inner addr },
   -- The CPU fetches the NMI vector here.
   { condition := (addr &&& 0xfffe).is 0xfffa, value := .mapped, actions := leaveFrame },
   { condition := ((r pcmMode).bit 0).both (Expr.addrIn 0x8000 0xbfff), value := .mapped
     actions := sample .mapped }]

/-- The chip notices a reset by the gap in the CPU's clock. -/
def reset : List Action :=
  [set prgMode 3, set keys 1, set (keys + 1) 2, set ramMode 3, set (prgBanks + 4) 0xff,
   set chrHigh 0, set splitMode 0, set splitScroll 0, set irqOn 0, set pcmMode 0, set pcmZero 0,
   chooseSpecial]

end MMC5

/-- Program and pattern banks of four sizes, RAM in program space, 1 KiB of
extended RAM for a third name table or for each tile's colors, a split screen, a
line interrupt, a multiplier and sound. -/
def mmc5 : Board where
  name := "ExROM (MMC5)"
  source := "https://www.nesdev.org/wiki/MMC5"
  cpu := ⟨0x6000, 13, MMC5.ram (r MMC5.prgBanks)⟩ :: (List.range 4).map MMC5.prgWindow
  ppu := (List.range 8).map fun i ↦ chr (0x400 * i) 10 (MMC5.chrBank i)
  names := (List.range 4).map MMC5.nameSource
  power := MMC5.reset
  reset := MMC5.reset
  write := MMC5.write
  writesFrom := 0x2000
  read := MMC5.read
  tick := [when (r MMC5.quiet)
    [set MMC5.quiet (r MMC5.quiet - 1), when (r MMC5.quiet).not MMC5.lose]]
  irq := ((r MMC5.irqOn).both (r MMC5.pending)).either (((r MMC5.pcmMode).bit 7).both (r MMC5.pcmZero))
  fetched := MMC5.followRead
  supply := MMC5.supply
  parts := [.mmc5Sound]
  innerBytes := 1024
  -- Two chips of 32 KiB suit every game whose header names no size.
  legacyWork := 0x10000

def MMC5.boards : List Entry := [{ mapper := 5, board := mmc5 }]

end Lemurs.NES.Boards
