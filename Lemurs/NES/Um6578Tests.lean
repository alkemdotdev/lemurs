import Lemurs.NES.Console
import Lemurs.NES.Boards.Probe

/-!
# Check the registers and the pictures of a UM6578

Each value comes from https://www.nesdev.org/wiki/UM6576/UM6578 or from the list of
registers that `Um6578.lean` cites as S. All programs and patterns are synthetic.
-/
namespace Lemurs.NES.Um6578Tests
open Console
open Um6578 (chip)

/-- A console whose program is a loop at $8000, after the program unlocked the chip. Byte
`i` of the ROM is its 4 KiB bank number, apart from the loop. -/
private def start (patternRam := 32) : Console.State :=
  let bank := fun n : Nat ↦ (⟨Array.replicate 4096 n.toUInt8⟩ : ByteArray)
  let prg := (List.range 64).foldl (fun rom n ↦ rom ++ bank n) .empty
  -- STA $4031, STX $4031, JMP $8006
  let code := [0x8d, 0x31, 0x40, 0x8e, 0x31, 0x40, 0x4c, 0x06, 0x80]
  let prg := code.zipIdx.foldl (fun rom (b, i) ↦ rom.set! i b) prg
  let prg := (prg.set! 0x7ffc 0).set! 0x7ffd 0x80
  let board := (Boards.find 405 0).getD default
  let zeros := fun n ↦ (⟨Array.replicate n 0⟩ : ByteArray)
  let s := power <| Cartridge.withRegion (region := .ntsc) <| Boards.State.powerOn {
    board, console := .um6578, prg, wram := zeros 8192, chrRam := zeros (1024 * patternRam)
    ciram := zeros 2048, inner := zeros board.innerBytes }
  Nat.repeat step 3 { s with cpu.a := 0x65, cpu.x := 0x76 }

private def s0 := start
#guard Um6578.enhanced s0.bus.ppu.cart

/-- Single cycles on the bus of the enhanced mode. -/
private def write (s : Devices) (a : Nat) (v : UInt8) : Devices := @cpuWrite enhanced s a v
private def writes (s : Devices) (list : List (Nat × UInt8)) : Devices :=
  list.foldl (fun s (a, v) ↦ write s a v) s
private def read (s : Devices) (a : Nat) : UInt8 := (@cpuRead enhanced s a).1
/-- Pass some cycles in the loop of the program. -/
private def wait (s : Console.State) (cycles : Nat) : Console.State := Id.run do
  let mut s := s
  let stop := s.bus.cycles + cycles
  for _ in [:cycles] do
    if s.bus.cycles ≥ stop then return s
    s := step s
  return s
private def on (s : Console.State) (list : List (Nat × UInt8)) : Console.State :=
  { s with bus := writes s.bus list }
private def d0 := s0.bus

/-! ## Memory -/

-- 8 KiB of RAM without mirrors, 2 KiB at $5000 and 8 KiB at $6000.
private def marked := writes d0 [(0x0123, 1), (0x0923, 2), (0x1123, 3), (0x1923, 4), (0x5123, 5),
  (0x6123, 6), (0x1fff, 7), (0x57ff, 8)]
#guard [0x0123, 0x0923, 0x1123, 0x1923, 0x5123, 0x6123, 0x1fff, 0x57ff].map (read marked) ==
  [1, 2, 3, 4, 5, 6, 7, 8]
-- The video RAM did not change, and neither did the first page.
#guard (marked.ppu.cart.inner.extract 0 10240).toList.all (· == 0) && marked.ram[0x7ff]! == 0
-- Before the program unlocks the chip, the usual 2 KiB repeat.
private def locked := (power (Cartridge.withRegion d0.ppu.cart.softReset .ntsc)).bus
#guard !Um6578.enhanced locked.ppu.cart
#guard (cpuRead (cpuWrite locked 0x0923 9) 0x0123).1 == 9

/-- Write through $2006 and $2007, and read back with the usual delay of one read. -/
private def upload (s : Devices) (a : Nat) (v : UInt8) : Devices :=
  writes s [(0x2006, (a >>> 8).toUInt8), (0x2006, a.toUInt8), (0, 0), (0x2007, v)]
private def download (s : Devices) (a : Nat) : UInt8 :=
  let s := writes s [(0x2006, (a >>> 8).toUInt8), (0x2006, a.toUInt8), (0, 0)]
  read (@cpuRead enhanced s 0x2007).2 0x2007
-- Video RAM at $0000 to $27FF and $8000 to $FFFF, and nothing between them.
#guard [0, 0x1fff, 0x27ff, 0x8000, 0xffff].map (fun a ↦ download (upload d0 a 0xa5) a) ==
  List.replicate 5 0xa5
#guard [0x2800, 0x3f00, 0x7fff].map (fun a ↦ download (upload d0 a 0xa5) a) == [0, 0, 0xff]
-- Without the optional chip nothing answers at $8000 either.
#guard download (upload (start 0).bus 0x8001 0xa5) 0x8001 == 1

/-! ## Palette -/

-- 64 entries of 6 bits, and none of them repeats another one.
private def painted := writes d0 ((List.range 64).map fun i ↦ (0x2040 + i, (i + 0x40).toUInt8))
#guard (List.range 64).map (fun i ↦ (read painted (0x2040 + i)).toNat) == List.range 64
#guard read (write painted 0x2080 9) 0x2040 == 0

/-! ## Background -/

-- Four tables of 2 KiB from $0000, or one at $2000. A word takes 2 bytes, a row 64 bytes.
private def name (select : UInt8) (nt y x : Nat) : Nat :=
  Um6578.nameAddress select (nt <<< 10 ||| y <<< 5 ||| x)
#guard [name 0 0 0 0, name 0 0 0 1, name 0 0 1 0, name 0 1 0 0, name 0 2 0 0, name 0 3 31 31] ==
  [0, 2, 64, 0x800, 0x1000, 0x1ffe]
#guard [name 1 0 0 0, name 1 1 0 0, name 1 3 31 31] == [0x2000, 0x2000, 0x27fe]
-- Row 31 is the last one, and the next table follows.
#guard [29, 30, 31].map (fun y ↦ Um6578.incY (0x7000 ||| y <<< 5)) == [30 <<< 5, 31 <<< 5, 0x800]

/-- Row 0 of tile $802 at $8020 has the planes $0F, $33, $55 and $FF. -/
private def tile := [(0x8020, 0x0f), (0x8028, 0x33), (0x8030, 0x55), (0x8038, 0xff)].foldl
  (fun s (a, v) ↦ upload s a v) d0
private def row (select : UInt8) (word : Nat) : List Nat :=
  let s := upload (upload tile 0 word.toUInt8) 1 (word >>> 8).toUInt8
  let lanes := Um6578.pixels s.ppu.cart select 0
  (List.range 8).map fun i ↦ ((lanes >>> (56 - 8 * i).toUInt64) &&& 0xff).toNat
-- Two planes: bit 0 from $0F and bit 1 from $33. The four attribute bits choose a palette.
#guard row 0 0x3802 == [0, 0, 0x8e, 0x8e, 0x8d, 0x8d, 0x8f, 0x8f]
-- Four planes add bits 2 and 3. The top two bits choose one of four palettes.
#guard row 0x80 0x4802 == [0x98, 0x9c, 0x9a, 0x9e, 0x99, 0x9d, 0x9b, 0x9f]
-- "Bit 0 of the tile number is ignored."
#guard row 0x80 0x4803 == row 0x80 0x4802 && row 0 0x3803 != row 0 0x3802

/-! ## A picture -/

/-- Tile $802 in the second column of row 0, a sprite with tile 1 from $2010, and colors
that name their entry. Then the chip draws two pictures. The name table shares its first
bytes with row 2 and row 3 of tile 0, so look at the sprite on a line that shows row 4. -/
private def picture (select mask : UInt8) : ByteArray :=
  let s := [(0x2010, 0xff), (2, 2), (3, 0x48)].foldl (fun s (a, v) ↦ upload s a v) tile
  let s := writes s ((List.range 64).map fun i ↦ (0x2040 + i, i.toUInt8))
  let sprite := [0xff, 1, 2, 100].map fun v : UInt8 ↦ (0x2004, v)
  let s := writes s ([(0x2003, 0)] ++ sprite ++ [(0x2003, 4), (0x2004, 11), (0x2004, 1), (0x2004, 2),
    (0x2004, 100), (0x2008, select), (0x2005, 0), (0x2005, 0), (0x2000, 0x08), (0x2001, mask)])
  match (runFrame { s0 with bus := s } 0 0).bind (runFrame · 0 0) with
  | .ok s => s.bus.ppu.pixels.framebuffer
  | .error _ => .empty
private def at_ (p : ByteArray) (x y count : Nat) : List Nat :=
  (List.range count).map fun i ↦ p[256 * y + x + i]!.toNat

private def deep := picture 0x88 0x1e
-- 16 colors from palette 1, then color 0 behind the empty tile 0.
#guard at_ deep 8 0 9 == [0x18, 0x1c, 0x1a, 0x1e, 0x19, 0x1d, 0x1b, 0x1f, 0]
-- The sprite pattern lies at $2000 by bits 2 and 3 of $2008, although $2000 says $1000.
-- Its palette 2 starts at color 24. A sprite shows one line below its Y.
#guard at_ deep 99 12 10 == [0, 25, 25, 25, 25, 25, 25, 25, 25, 0]
#guard at_ (picture 0x80 0x1e) 99 12 10 == List.replicate 10 0
-- Both layers have their own switch.
#guard (at_ (picture 0x88 0x10) 8 0 8, at_ (picture 0x88 0x08) 100 12 8) ==
  (List.replicate 8 0, List.replicate 8 0)

/-! ## Interrupts -/

private def timer (control preset : UInt8) (mask : UInt8 := 0x7f) : Console.State :=
  on s0 [(0x4032, mask), (0x4035, preset), (0x4034, control)]
private def line (s : Console.State) : Bool := s.bus.irq
/-- CPU cycles from the write to $4034 until bit 7 of $4033 rises. -/
private def period (s : Console.State) (limit : Nat := 3000) : Nat := Id.run do
  let mut d := s.bus
  for i in [:limit] do
    if (chip d.ppu).pending != 0 then return i
    d := (@cpuRead enhanced d 0).2
  return limit

-- (P + 1) × (preset + 1) clocks of the CPU. The write itself ends with the first one.
#guard [(0x80, 0), (0x80, 9), (0x83, 9), (0x87, 255)].map (fun (c, n) ↦ period (timer c n) + 1) ==
  [1, 10, 40, 2048]
-- Bit 7 starts the timer, and $4036 counts down.
#guard period (timer 0x40 0) == 3000
#guard (read (timer 0x00 77).bus 0x4036, read (timer 0x80 77).bus 0x4036) == (77, 76)
-- Without bit 6 the timer stops, which clears bit 7. With it the count starts again.
#guard [0x80, 0xc0].map (fun c ↦
  let d := (wait (timer c 9) 24).bus; ((chip d.ppu).timer.control, (chip d.ppu).timer.count != 0)) ==
  [(0x00, false), (0xc0, true)]
-- Lines take 341 dots. Two clocks are at most three lines away, and more than one.
private def lines := period (timer 0xe0 1)
#guard 341 / 3 < lines && lines ≤ 2 * 341 / 3 + 1

-- A 1 in $4032 blocks the line, and a 1 also acknowledges. $4033 shows who asks.
private def rung := wait (timer 0x80 0) 8
#guard (read rung.bus 0x4033, line rung) == (0x80, true)
#guard (read (wait (timer 0x80 0 0xff) 8).bus 0x4033, line (wait (timer 0x80 0 0xff) 8)) == (0, false)
#guard line (wait (on rung [(0x4032, 0x7f)]) 8) && !line (wait (on rung [(0x4032, 0x80)]) 8)
-- The mask does not hold back a request for later.
#guard !line (wait (on (wait (timer 0x80 0 0xff) 8) [(0x4032, 0x7f)]) 8)

/-! ## Transfers -/

private def order (source target length : Nat) (page control : UInt8) (timing : UInt8 := 0x80) :
    List (Nat × UInt8) :=
  [(0x4020, timing), (0x4049, page), (0x404a, source.toUInt8), (0x404b, (source >>> 8).toUInt8),
   (0x404c, target.toUInt8), (0x404d, (target >>> 8).toUInt8), (0x404e, length.toUInt8),
   (0x404f, (length >>> 8).toUInt8), (0x4048, control)]
private def send (source target length : Nat) (page control : UInt8) (timing : UInt8 := 0x80) :
    Console.State := on s0 (order source target length page control timing)

-- All registers read back, and bit 7 of $4048 tells that the transfer runs.
#guard (List.range 8).map (fun i ↦ read (send 0x1234 0x5678 0x1abc 0x1f 0xc0).bus (0x4048 + i)) ==
  [0xc0, 0x1f, 0x34, 0x12, 0x78, 0x56, 0xbc, 0x1a]

private def video (s : Console.State) (a : Nat) : UInt8 := Um6578.videoRead s.bus.ppu.cart a
-- The length counts one byte less than the transfer moves. Page 3 of the program space
-- starts at 96 KiB, so the source $9000 lies in bank 25.
private def sent := wait (send 0x9000 0x8100 3 3 0xc0) 20
#guard [0x80ff, 0x8100, 0x8103, 0x8104].map (video sent) == [0, 25, 25, 0]
#guard read sent.bus 0x4048 == 0x40
-- Lines A15 to A19 come from five bits. Small ROMs repeat, and the banks have no say.
#guard video (wait (on (send 0x8000 0x8100 0 0 0) (order 0x8000 0x8100 0 0x21 0xc0 ++ [(0x4040, 9)])) 8)
  0x8100 == 8
-- "Bit 15 of the length is ignored."
#guard !(chip (wait (send 0x9000 0x8100 0x8003 3 0xc0) 20).bus.ppu).transfer.running

-- From the CPU's RAM to the palette, as the color test does it.
private def colors := wait (on (on s0 [(0x0400, 0x11), (0x0401, 0x22)]) (order 0x0400 0x2040 1 0 0xe0)) 12
#guard [0x2040, 0x2041, 0x2042].map (read colors.bus) == [0x11, 0x22, 0]
-- Without bit 7 of $4020, bits 5 and 6 of $4048 count as 0. The copy goes to video RAM.
private def plain := wait (on (on s0 [(0x0400, 0x11)]) (order 0x0400 0x2040 0 0 0xe0 (timing := 0))) 12
#guard (read plain.bus 0x2040, video plain 0x2040) == (0, 0x11)

/-- CPU cycles until the first instruction after this many bytes ends. -/
private def cost (control : UInt8) (length : Nat) : Nat :=
  let s := send 0x8000 0x8000 (length - 1) 0 control
  (step s).bus.cycles - s.bus.cycles
-- The jump in the loop takes 3 cycles. At full speed every byte adds one before it.
-- At half speed the two take turns.
#guard [1, 2, 100].map (cost 0xc0) == [4, 5, 103]
#guard [1, 2, 100].map (cost 0x80) == [4, 5, 6]

-- While the chip renders, a copy to video RAM waits for the vertical blank. The CPU goes
-- on, and a copy to the CPU's bus does not wait.
private def busy := wait (on s0 [(0x2001, 0x1e)]) 20
private def later := on busy (order 0x8000 0x8100 9 1 0xc0)
#guard (step later).bus.cycles - later.bus.cycles == 3
#guard match runFrame later 0 0 with
  | .ok s =>
    (chip s.bus.ppu).transfer.running && !(chip (wait s 400).bus.ppu).transfer.running &&
      video (wait s 400) 0x8109 == 8
  | .error _ => false
#guard (step (on busy (order 0x8000 0x0400 9 1 0xe0))).bus.ram[0x409]! == 8

/-! ## Sound and reset -/

-- $4003 changes the period without a new start of the sequencer and the envelope.
private def note (chips : Chipset) : APU.Channels.Pulse :=
  let s := { d0 with
    apu.channels.pulse1 := { phase := 5, period := 0x0ff, timer := 9, envelope.control := 0x1f } }
  (@cpuWrite chips s 0x4003 2).apu.channels.pulse1
#guard ((note enhanced).period, (note enhanced).phase, (note enhanced).envelope.start) ==
  (0x2ff, 5, false)
#guard ((note ordinary).period, (note ordinary).phase, (note ordinary).envelope.start) ==
  (0x2ff, 0, true)

-- The reset button locks the chip, clears its registers and runs the program again.
private def reset := softReset (on s0 [(0x2008, 0x88), (0x4034, 0xc0), (0x4041, 9), (0x0900, 7)])
#guard !Um6578.enhanced reset.bus.ppu.cart && reset.cpu.pc == 0x8000
#guard ((chip reset.bus.ppu).select, (chip reset.bus.ppu).timer.control) == (0, 0)
#guard reset.bus.ppu.cart.regs[1]! == 1
private def reopened := Nat.repeat step 3 { reset with cpu.a := 0x65, cpu.x := 0x76 }
#guard read reopened.bus 0x0900 == 7

end Lemurs.NES.Um6578Tests
