import Lemurs.NES.Boards.Probe

/-! # Bandai, Irem and Jaleco boards against their documentation -/
namespace Lemurs.NES.Boards.Probe

/-- Write eight pattern banks to registers in a row. -/
private def fill (first : Nat) : List (Nat × UInt8) :=
  (List.range 8).map fun i ↦ (first + i, (20 + 3 * i).toUInt8)
private def filled : List Nat := [20, 23, 26, 29, 32, 35, 38, 41]
private def eight (bank : Nat) : List Nat := (List.range 8).map (8 * bank + ·)

private def peek (s : State) (addr : Nat) (openBus : UInt8 := 0xff) : UInt8 :=
  (s.cpuFetch addr openBus).1
private def after (s : State) (cycles : Nat) : State :=
  (List.range cycles).foldl (fun s _ ↦ s.tick) s

/-! ## Bandai FCG and LZ93D50 -/

private def old : Image := { work := 0 }

-- The FCG answers below $8000 and the LZ93D50 above it. Submapper 0 has both.
#guard chrBanks (writes (plug 16 4) (fill 0x6000)) == filled
#guard chrBanks (writes (plug 16 4) (fill 0x7ff0)) == filled
#guard chrBanks (writes (plug 16 4) (fill 0x8000)) == List.replicate 8 0
#guard chrBanks (writes (plug 16 5) (fill 0x8000)) == filled
#guard chrBanks (writes (plug 16 5) (fill 0xfff0)) == filled
#guard chrBanks (writes (plug 16 5) (fill 0x6000)) == List.replicate 8 0
#guard chrBanks (writes (plug 16) (fill 0x6000)) == filled
#guard chrBanks (writes (plug 16) (fill 0x8000)) == filled
#guard chrBanks (writes (plug 159) (fill 0x8000)) == filled
#guard prgBanks (writes (plug 16 4) [(0x6008, 0xf5)]) 16 == [5, 5, 15, 15]
#guard prgBanks (writes (plug 16 5) [(0x8008, 3)]) 16 == [3, 3, 15, 15]
#guard prgBanks (writes (plug 16 5) [(0x8018, 3), (0x8007, 9), (0x800e, 9)]) 16 == [3, 3, 15, 15]
#guard [0, 1, 2, 3].map (fun m ↦ namePages (writes (plug 16 5) [(0x8009, m)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [1, 1, 1, 1]]
#guard [(16, 4), (16, 5), (157, 0), (159, 0)].map (fun (m, s) ↦ cpuAt (plug m s) 0x6000) ==
  [none, none, none, none]

-- Both count to zero. Only the LZ93D50 has a latch.
#guard cyclesToIrq (writes (plug 16 4) [(0x600b, 0x05), (0x600c, 1), (0x600a, 1)]) == some 0x105
#guard cyclesToIrq (writes (plug 16 5) [(0x800b, 0x05), (0x800c, 1), (0x800a, 1)]) == some 0x105
#guard cyclesToIrq (writes (plug 16 4) [(0x600b, 9), (0x600a, 1), (0x600b, 4)]) == some 4
#guard cyclesToIrq (writes (plug 16 5) [(0x800b, 9), (0x800a, 1), (0x800b, 4)]) == some 9
#guard cyclesToIrq (writes (plug 16 5) [(0x800b, 9), (0x800a, 0)]) == none
#guard cyclesToIrq (writes (plug 16 5) [(0x800a, 1)]) == some 0
#guard cyclesToIrq (writes (plug 16 5) [(0x800a, 1), (0x800b, 7), (0x800a, 1)]) == some 7
#guard cyclesToIrq (writes (after (writes (plug 16 4) [(0x600b, 3), (0x600a, 1)]) 3) [(0x600a, 0)])
  == none
-- Submapper 0 lets each chip count in its own way.
#guard cyclesToIrq (writes (plug 16) [(0x800b, 9), (0x600b, 4), (0x600a, 1)]) == some 4
#guard cyclesToIrq (writes (plug 16) [(0x800b, 9), (0x600b, 4), (0x800a, 1)]) == some 9

-- Famicom Jump II switches 256 KiB at once and has RAM but no pattern banks.
private def jump : Image := { prg := 512, chr := 0, chrRam := 8 }
#guard prgBanks (writes (plug 153 0 jump) [(0x8008, 5)]) 16 == [5, 5, 15, 15]
#guard prgBanks (writes (plug 153 0 jump)
  [(0x8000, 1), (0x8001, 1), (0x8002, 1), (0x8003, 1), (0x8008, 5)]) 16 == [21, 21, 31, 31]
#guard prgBanks (writes (plug 153 0 jump) [(0x8004, 1)]) 16 == [0, 0, 15, 15]
#guard chrBanks (writes (plug 153 0 jump) (fill 0x8000)) == eight 0
#guard ppuAt (plug 153 0 jump) 0 == some (.chrRam, 0)
#guard cpuAt (plug 153 0 jump) 0x6000 == none
#guard cpuAt (writes (plug 153 0 jump) [(0x800d, 0x20)]) 0x7fff == some (.work, 7)
#guard cpuAt (writes (plug 153 0 jump) [(0x800d, 0xdf)]) 0x6000 == none

/-! ## Serial EEPROMs -/

/-- What a program does on the two wires. A byte goes out with the highest bit
first. -/
private inductive Step where
  | start | stop | send (byte : Nat) | bits (byte count : Nat) | read (acknowledge : Bool)

/-- The console with the clock that it drives. Datach's second chip listens to
$8000, all others to $800D. -/
private structure Bus where
  state : State
  second : Bool := false
  heard : List Nat := []

/-- Put levels on both wires. -/
private def Bus.put (b : Bus) (clock : Bool) (level : UInt8) : Bus :=
  let serial := fun (s : State) ↦ s.cpuWrite 0x800d (level ||| if clock && !b.second then 0x20 else 0)
  let other := fun (s : State) ↦ if b.second then s.cpuWrite 0x8000 (if clock then 8 else 0) else s
  -- The data moves while the clock is low.
  { b with state := if clock then other (serial b.state) else serial (other b.state) }

/-- One clock. Look at the line while it is high. -/
private def Bus.clock (b : Bus) (level : UInt8) : Bus × Nat :=
  let b := (b.put false level).put true level
  (b.put false level, (peek b.state 0x6000 >>> 4).toNat &&& 1)

private def Bus.byte (b : Bus) (levels : List UInt8) : Bus × Nat :=
  levels.foldl (init := (b, 0)) fun (b, n) level ↦ let (b, bit) := b.clock level; (b, 2 * n + bit)

private def levels (byte count : Nat) : List UInt8 :=
  (List.range count).map fun i ↦ if byte.testBit (7 - i) then 0x40 else 0

private def Bus.step (b : Bus) : Step → Bus
  | .start => (((b.put false 0x40).put true 0x40).put true 0).put false 0
  | .stop => ((b.put false 0).put true 0).put true 0x40
  | .bits byte count => (b.byte (levels byte count)).1
  | .send byte =>
    let (b, bit) := (b.byte (levels byte 8)).1.clock 0x80
    { b with heard := b.heard ++ [bit] }
  | .read acknowledge =>
    let (b, n) := b.byte (.replicate 8 0x80)
    { (b.clock (if acknowledge then 0 else 0x40)).1 with heard := b.heard ++ [n] }

/-- The acknowledges, zero if the chip answered, and the bytes that arrive. -/
private def hear (s : State) (steps : List Step) (second : Bool := false) : List Nat :=
  (steps.foldl Bus.step { state := s, second }).heard

private def reads (count : Nat) : List Step :=
  (List.range count).map fun i ↦ .read (i + 1 < count)
/-- A random read of an X24C02. -/
private def read2 (address count : Nat) : List Step :=
  [.start, .send 0xa0, .send address, .start, .send 0xa1] ++ reads count ++ [.stop]
private def write2 (address : Nat) (bytes : List Nat) : List Step :=
  [.start, .send 0xa0, .send address] ++ bytes.map .send ++ [.stop]
/-- The X24C01 has no device address. -/
private def read1 (address count : Nat) : List Step :=
  [.start, .send (2 * address + 1)] ++ reads count ++ [.stop]
private def write1 (address : Nat) (bytes : List Nat) : List Step :=
  [.start, .send (2 * address)] ++ bytes.map .send ++ [.stop]

-- Write a page, then read past its end. An erased byte is $FF.
#guard hear (plug 16 5) (write2 0x10 [0x12, 0x34, 0x56, 0x78] ++ read2 0x10 5) ==
  [0, 0, 0, 0, 0, 0] ++ [0, 0, 0] ++ [0x12, 0x34, 0x56, 0x78, 0xff]
-- A page write wraps inside its four bytes and a read wraps at the end of the chip.
#guard hear (plug 16 5) (write2 0x12 [1, 2, 3, 4, 5] ++ read2 0x10 5) ==
  [0, 0, 0, 0, 0, 0, 0] ++ [0, 0, 0] ++ [3, 4, 5, 2, 0xff]
#guard hear (plug 16 5) (write2 0xff [7] ++ write2 0 [8] ++ read2 0xff 2) ==
  [0, 0, 0] ++ [0, 0, 0] ++ [0, 0, 0] ++ [7, 8]
-- A read without a word address goes on after the last one.
#guard hear (plug 16 5) (write2 0x20 [1, 2, 3] ++ read2 0x20 1 ++ [.start, .send 0xa1] ++ reads 2) ==
  [0, 0, 0, 0, 0] ++ [0, 0, 0, 1] ++ [0, 2, 3]
-- Nobody answers to another device address or device type.
#guard hear (plug 16 5) ([.start, .send 0xa2, .send 0, .send 5, .stop, .start, .send 0xb0, .stop]
  ++ read2 0 1) == [1, 1, 1, 1] ++ [0, 0, 0, 0xff]
-- Only a stop after an acknowledge programs the page.
#guard hear (plug 16 5) ([.start, .send 0xa0, .send 0, .send 5] ++ read2 0 1) ==
  [0, 0, 0] ++ [0, 0, 0, 0xff]
#guard hear (plug 16 5) ([.start, .send 0xa0, .send 0, .send 5, .bits 0 3, .stop] ++ read2 0 1) ==
  [0, 0, 0] ++ [0, 0, 0, 0xff]
-- After a missing acknowledge the chip sends nothing more.
#guard hear (plug 16 5) (write2 0 [0, 0] ++ [.start, .send 0xa0, .send 0, .start, .send 0xa1,
  .read false, .read false]) == [0, 0, 0, 0] ++ [0, 0, 0] ++ [0, 0xff]

-- The X24C01 takes its word address at once. To it, $A0 is address $50.
#guard hear (plug 159) (write1 0x10 [0x12, 0x34] ++ read1 0x10 3) ==
  [0, 0, 0] ++ [0, 0x12, 0x34, 0xff]
#guard hear (plug 159) (write1 0x7e [1, 2, 3] ++ read1 0x7c 5) ==
  [0, 0, 0, 0] ++ [0, 3, 0xff, 1, 2, 0xff]
#guard hear (plug 159) ([.start, .send 0xa0, .send 0x10, .stop] ++ read1 0x50 1) ==
  [0, 0] ++ [0, 0x10]
#guard hear (plug 16 1) (write1 1 [9] ++ read1 1 1) == [0, 0, 0, 9]

-- An image without the chip hears nothing. Submapper 0 always has an X24C02.
#guard hear (plug 16 5 old) (read2 0 1) == [1, 1, 1, 0xff]
#guard hear (plug 16 0 old) (read2 0 1) == [0, 0, 0, 0xff]
#guard peek (plug 16 5) 0x7fff 0x6f == 0x7f
#guard peek (plug 16 4) 0x7fff 0x6f == 0x6f
#guard peek (writes (plug 16 5) [(0x800d, 0)]) 0x6000 0xff == 0xef

-- Datach's two chips share the data line. The image decides about the second one.
private def battleRush : Image := { chr := 0, chrRam := 8, work := 1 }
#guard hear (plug 157 0 battleRush) (write1 2 [0x77] ++ read1 2 1) true == [0, 0, 0, 0x77]
#guard hear (plug 157 0 battleRush) (write2 2 [0x55] ++ read2 2 1) == [0, 0, 0, 0, 0, 0, 0x55]
#guard hear (plug 157 0 { battleRush with work := 0 }) (read1 2 1) true == [1, 0xff]
#guard hear ((write1 2 [0x77]).foldl Bus.step
  { state := plug 157 0 battleRush, second := true }).state (read2 2 1) == [0, 0, 0, 0xff]
-- The barcode scanner rests at zero.
#guard peek (plug 157) 0x6000 0xff == 0xf7
#guard chrBanks (writes (plug 157 0 battleRush) (fill 0x8000)) == eight 0
#guard prgBanks (writes (plug 157 0 battleRush) [(0x8008, 2)]) 16 == [2, 2, 15, 15]

/-! ## Bandai boards of simple logic -/

/-- Write to a board with bus conflicts. A program ROM of $FF lets any value pass. -/
private def latch (mapper submapper : Nat) (value : UInt8) (image : Image := {}) : State :=
  let s := plug mapper submapper image
  State.cpuWrite { s with prg := ⟨.replicate s.prg.size 0xff⟩ } 0x8000 value

#guard prgBanks (latch 70 0 0x52) 16 == [5, 5, 15, 15]
#guard chrBanks (latch 70 0 0x52) == eight 2
#guard namePages (latch 70 0 0x80) == [0, 0, 1, 1]
#guard namePages (latch 70 0 0x80 { vertical := true }) == [0, 1, 0, 1]
#guard prgBanks (latch 152 0 0xd3) 16 == [5, 5, 15, 15]
#guard chrBanks (latch 152 0 0xd3) == eight 3
#guard namePages (latch 152 0 0xd3) == [1, 1, 1, 1]
#guard namePages (latch 152 0 0x53) == [0, 0, 0, 0]
-- A bus conflict with a zero byte leaves bank 0.
#guard chrBanks (writes (plug 70) [(0x8000, 0x52)]) == eight 0

private def tablet : Image := { chr := 0, chrRam := 32 }
private def four (bank : Nat) : List Nat := (List.range 4).map (4 * bank + ·)
private def show_ (s : State) (addresses : List Nat) : State :=
  addresses.zipIdx.foldl (fun s (a, i) ↦ s.observe a (2 * i)) s
#guard prgBanks (latch 96 0 2 tablet) 32 == [2, 2, 2, 2]
#guard chrBanks (latch 96 0 0 tablet) == four 0 ++ four 3
#guard chrBanks (latch 96 0 4 tablet) == four 4 ++ four 7
#guard chrBanks (show_ (latch 96 0 4 tablet) [0x0000, 0x2200]) == four 6 ++ four 7
-- The attribute fetch that follows a name fetch does not count, nor does $3100.
#guard chrBanks (show_ (latch 96 0 0 tablet) [0x0000, 0x2100, 0x23c0]) == four 1 ++ four 3
#guard chrBanks (show_ (latch 96 0 0 tablet) [0x0000, 0x2100, 0x1000, 0x2f00]) == four 3 ++ four 3
#guard chrBanks (show_ (latch 96 0 0 tablet) [0x0000, 0x3100]) == four 0 ++ four 3
#guard chrBanks (show_ (latch 96 0 0 tablet) [0x3000, 0x2100]) == four 1 ++ four 3
#guard ppuAt (latch 96 0 0 tablet) 0 == some (.chrRam, 0)
#guard namePages (latch 96 0 0 tablet) == [0, 1, 0, 1]

/-! ## Irem -/

#guard chrBanks (writes (plug 32) (fill 0xb000)) == filled
#guard prgBanks (writes (plug 32) [(0x8000, 5), (0xafff, 7)]) == [5, 7, 30, 31]
#guard prgBanks (writes (plug 32) [(0x8000, 5), (0xa000, 7), (0x9000, 2)]) == [30, 7, 5, 31]
#guard [0, 1].map (fun m ↦ namePages (writes (plug 32) [(0x9000, m)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1]]
#guard cpuAt (plug 32) 0x6000 == some (.work, 0)
-- Major League ignores $9000 and always shows the second page.
#guard prgBanks (writes (plug 32 1) [(0x8000, 5), (0xa000, 7), (0x9000, 3)]) == [5, 7, 30, 31]
#guard namePages (writes (plug 32 1) [(0x9000, 0)]) == [1, 1, 1, 1]

#guard prgBanks (plug 65) == [0, 1, 30, 31]
#guard chrBanks (writes (plug 65) (fill 0xb000)) == filled
#guard prgBanks (writes (plug 65) [(0x8000, 5), (0xa000, 7)]) == [5, 7, 30, 31]
#guard prgBanks (writes (plug 65) [(0x8000, 5), (0xa000, 7), (0x9000, 0x80)]) == [30, 7, 5, 31]
#guard prgBanks (writes (plug 65) [(0xc000, 9), (0xe000, 9)]) == [0, 1, 30, 31]
#guard [0x00, 0x80, 0x40, 0xc0].map (fun m ↦ namePages (writes (plug 65) [(0x9001, m)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1], [0, 0, 0, 0], [0, 0, 0, 0]]
private def h3001Irq : List (Nat × UInt8) :=
  [(0x9005, 0x01), (0x9006, 0x02), (0x9004, 0), (0x9003, 0x80)]
#guard cyclesToIrq (writes (plug 65) h3001Irq) == some 0x102
-- The latch alone does not count. The counter stops at zero instead of wrapping.
#guard cyclesToIrq (writes (plug 65) [(0x9006, 2), (0x9003, 0x80)]) == none
#guard cyclesToIrq (writes (plug 65) [(0x9006, 2), (0x9004, 0), (0x9003, 0x7f)]) == none
#guard cyclesToIrq (writes (after (writes (plug 65) h3001Irq) 0x102) [(0x9003, 0x80)]) 70000 == none
#guard cyclesToIrq (writes (after (writes (plug 65) h3001Irq) 0x102) [(0x9004, 0)]) == some 0x102

#guard prgBanks (writes (plug 97) [(0xbfff, 0x85)]) 16 == [15, 15, 5, 5]
#guard prgBanks (writes (plug 97) [(0xc000, 0x85)]) 16 == [15, 15, 0, 0]
#guard [0x80, 0].map (fun m ↦ namePages (writes (plug 97) [(0x8000, m)])) ==
  [[0, 1, 0, 1], [0, 0, 1, 1]]

private def napoleon : Image := { prg := 128, chr := 32, chrRam := 8, fourScreen := true }
#guard prgBanks (latch 77 0 0x52 napoleon) 32 == [2, 2, 2, 2]
#guard (List.range 12).map (fun i ↦ ppuAt (latch 77 0 0x52 napoleon) (0x400 * i)) ==
  [(.chr, 10), (.chr, 11), (.chrRam, 2), (.chrRam, 3), (.chrRam, 4), (.chrRam, 5), (.chrRam, 6),
   (.chrRam, 7), (.chrRam, 0), (.chrRam, 1), (.names, 0), (.names, 1)].map some
-- From $3000 up only the low address byte is on the bus, and a write goes nowhere.
#guard [0x3012, 0x3812].map (latch 77 0 0x52 napoleon).ppuRead == [0x12, 0x12]
#guard ((latch 77 0 0x52 napoleon).ppuWrite 0x3000 0x99).ppuRead 0x2000 == 0

/-! ## Mapper 78 -/

#guard prgBanks (latch 78 1 0x35) 16 == [5, 5, 15, 15]
#guard chrBanks (latch 78 3 0x35) == eight 3
#guard [0, 8].map (fun m ↦ namePages (latch 78 1 m)) == [[0, 0, 0, 0], [1, 1, 1, 1]]
#guard [0, 8].map (fun m ↦ namePages (latch 78 3 m)) == [[0, 0, 1, 1], [0, 1, 0, 1]]
#guard namePages (latch 78 0 8) == [1, 1, 1, 1]
#guard namePages (latch 78 0 8 { fourScreen := true }) == [0, 1, 0, 1]

/-! ## Jaleco -/

#guard prgBanks (writes (plug 18) [(0x8000, 5), (0x8001, 1), (0x8002, 6), (0x9000, 7), (0x9001, 1)])
  == [21, 6, 23, 31]
#guard prgBanks (writes (plug 18 0 { prg := 512 }) [(0x8001, 0xff), (0x9ffc, 9)]) == [48, 0, 9, 63]
-- Two nibbles at two addresses for each of the eight pattern banks.
#guard chrBanks (writes (plug 18) ((List.range 8).flatMap fun i ↦
    let a := 0xa000 + 0x1000 * (i / 2) + 2 * (i % 2)
    let n := 20 + 3 * i
    [(a, (n % 16).toUInt8), (a + 1, (n / 16).toUInt8)])) == filled
#guard [0, 1, 2, 3].map (fun m ↦ namePages (writes (plug 18) [(0xf002, m)])) ==
  [[0, 0, 1, 1], [0, 1, 0, 1], [0, 0, 0, 0], [1, 1, 1, 1]]
#guard cpuAt (plug 18) 0x6000 == none
#guard cpuAt (writes (plug 18) [(0x9002, 1)]) 0x6000 == some (.work, 0)
#guard [1, 3].map (fun v ↦ peek (writes (plug 18) [(0x9002, v), (0x6000, 0x5a)]) 0x6000) == [0, 0x5a]
/-- Count down from $1232, the example on the page. -/
private def count18 (control : UInt8) : State := writes (plug 18)
  [(0xe000, 2), (0xe001, 3), (0xe002, 2), (0xe003, 1), (0xf000, 0), (0xf001, control)]
#guard [1, 3, 5, 9, 15].map (fun v ↦ cyclesToIrq (count18 v)) ==
  [some 0x1233, some 0x233, some 0x33, some 3, some 3]
#guard (after (count18 9) 3).regs[13]! == 0x123f
#guard cyclesToIrq (count18 8) == none
#guard cyclesToIrq (writes (after (count18 9) 3) [(0xf000, 0)]) == some 3
-- $F001 acknowledges but does not reload. The four bits wrap after 16 cycles.
#guard cyclesToIrq (writes (after (count18 9) 3) [(0xf001, 9)]) == some 16

private def strobes (mapper : Nat) (values : List UInt8) : State :=
  let s := plug mapper
  values.foldl (fun s v ↦ s.cpuWrite 0x8000 v) { s with prg := ⟨.replicate s.prg.size 0xff⟩ }
#guard prgBanks (strobes 72 [0x85, 0x03]) 16 == [5, 5, 15, 15]
#guard chrBanks (strobes 72 [0x45, 0x03]) == eight 5
#guard prgBanks (strobes 72 [0xc5]) 16 == [5, 5, 15, 15] && chrBanks (strobes 72 [0xc5]) == eight 5
-- A bank loads on the rising edge only.
#guard prgBanks (strobes 72 [0x85, 0x86]) 16 == [5, 5, 15, 15]
#guard prgBanks (strobes 72 [0x85, 0x06, 0x86]) 16 == [6, 6, 15, 15]
#guard prgBanks (strobes 92 [0x8b, 0x00]) 16 == [0, 0, 11, 11]

#guard prgBanks (writes (plug 86) [(0x6000, 0x72)]) 32 == [3, 3, 3, 3]
#guard chrBanks (writes (plug 86) [(0x6fff, 0x72)]) == eight 6
#guard chrBanks (writes (plug 86) [(0xe000, 0x72)]) == eight 6
#guard chrBanks (writes (plug 86) [(0x7000, 0x72), (0xf000, 0x72), (0x8000, 0x72)]) == eight 0
#guard cpuAt (plug 86) 0x6000 == none

-- LH12 has the same banks. $5000 and $7000 only reach the chip that speaks.
#guard let s := writes (plug 86 1) [(0x6000, 0x72), (0x5000, 0x90), (0x7000, 0x31)]
  (prgBanks s 32, chrBanks s) == ([3, 3, 3, 3], eight 6)
-- Byte 14 announces the recorded speech. Without it in the file the game plays in silence.
private def lh12 (mapper : UInt8) (extra : Nat) : ByteArray :=
  ⟨#[0x4e, 0x45, 0x53, 0x1a, 2, 1, mapper <<< 4 ||| 1, mapper &&& 0xf0 ||| 8, 0x10, 0, 0, 0, 0, 0, 1, 1]⟩ ++
    ⟨Array.replicate (32768 + 8192 + extra) 0⟩
#guard [0, 0x8000].map (fun extra ↦ (Cartridge.parse (lh12 86 extra)).toOption.map (·.disk.size)) ==
  [some 0, some 0x8000]
-- A board without a speech chip still refuses the ROM.
#guard (Cartridge.parse (lh12 87 0)).toOption.isNone

#guard [0, 1, 2, 3].map (fun v ↦ chrBanks (writes (plug 87) [(0x6000, v)])) ==
  [eight 0, eight 2, eight 1, eight 3]
#guard [1, 2, 7].map (fun v ↦ chrBanks (writes (plug 101) [(0x7fff, v)])) ==
  [eight 1, eight 2, eight 7]
#guard chrBanks (writes (plug 87) [(0x8000, 1)]) == eight 0
#guard prgBanks (plug 87 0 { prg := 16 }) == [0, 1, 0, 1]

end Lemurs.NES.Boards.Probe
