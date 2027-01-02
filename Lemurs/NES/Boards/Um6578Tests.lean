import Lemurs.NES.Boards.Probe

/-!
# Check the boards around the UM6578

The values come from https://www.nesdev.org/wiki/UM6576/UM6578 and the pages of mappers
405, 600, 601 and 602.
-/
namespace Lemurs.NES.Boards.Um6578Tests
open Probe

private def read (s : State) (addr : Nat) : UInt8 := (s.cpuFetch addr 0x40).1

/-- Write some values, each at its own CPU cycle. -/
private def timed (s : State) (accesses : List (Nat × UInt8 × Nat)) : State :=
  accesses.foldl (fun s (addr, v, cycle) ↦ s.cpuWrite addr v cycle.toUInt32) s

/-- STA $4031 and STX $4031 write 4 cycles apart. -/
private def unlock (s : State) : State := timed s [(0x4031, 0x65, 100), (0x4031, 0x76, 104)]
private def isOpen (s : State) : Bool := s.regs[Um6578.enhanced]! != 0

private def banks (s : State) : List Nat :=
  (List.range 8).map fun i ↦
    match cpuAt s (0x8000 + 0x1000 * i) with | some (.prg, kib) => kib / 4 | _ => 999

/-! ## The lock -/

private def chip := plug 405 0 { prg := 1024, chr := 0, chrRam := 32 }
#guard isOpen (unlock chip) && !isOpen chip
-- "No LDA in-between." An LDA # takes two more cycles.
#guard !isOpen (timed chip [(0x4031, 0x65, 100), (0x4031, 0x76, 106)])
-- The wrong order, another byte between them, and a neighbor of the register.
#guard !isOpen (timed chip [(0x4031, 0x76, 100), (0x4031, 0x65, 104)])
#guard !isOpen (timed chip [(0x4031, 0x65, 100), (0x4031, 0, 102), (0x4031, 0x76, 104)])
#guard !isOpen (timed chip [(0x4030, 0x65, 100), (0x4030, 0x76, 104)])
-- A program can try again. Only the reset pin locks the chip.
#guard isOpen (unlock (timed chip [(0x4031, 0x65, 1), (0x4031, 0x76, 50)]))
#guard isOpen (timed (unlock chip) [(0x4031, 0, 200)]) && !isOpen (unlock chip).softReset

/-! ## Program banks -/

-- The power-on values of $4040 to $4047.
#guard banks chip == [0, 1, 2, 3, 4, 5, 6, 7]
private def moved := (List.range 8).map fun i ↦ (0x4040 + i, (0xf0 - 16 * i).toUInt8)
#guard banks (writes (unlock chip) moved) == [0xf0, 0xe0, 0xd0, 0xc0, 0xb0, 0xa0, 0x90, 0x80]
-- "These bank registers are readable as well."
#guard (List.range 8).map (fun i ↦ read (writes (unlock chip) moved) (0x4040 + i)) ==
  [0xf0, 0xe0, 0xd0, 0xc0, 0xb0, 0xa0, 0x90, 0x80]
-- A locked chip has no such registers.
#guard (banks (writes chip moved), read chip 0x4041) == ([0, 1, 2, 3, 4, 5, 6, 7], 0x40)
#guard read (unlock chip) 0x4048 == 0x40
#guard banks (writes (unlock chip) moved).softReset == [0, 1, 2, 3, 4, 5, 6, 7]

/-! ## RAM -/

-- 2 KiB at $5000 in the enhanced mode, and the optional chip at $6000.
#guard (cpuAt chip 0x5000, cpuAt (unlock chip) 0x5000, cpuAt (unlock chip) 0x5800) ==
  (none, some (.inner, 16), none)
#guard cpuAt chip 0x7fff == some (.work, 7)

-- A famiclone sees two pages with mirrors, here one above the other.
private def shown (s : State) := [0, 0x1fff, 0x2000, 0x2400, 0x2800, 0x3c00].map (ppuAt s)
#guard shown chip == [some (.inner, 0), some (.inner, 7), some (.inner, 8), some (.inner, 8),
  some (.inner, 9), some (.inner, 9)]
#guard (shown (plug 405 0 { vertical := true }))[3]! == some (.inner, 9)
-- The enhanced mode has 10 KiB in a row and nothing above.
#guard shown (unlock chip) == [some (.inner, 0), some (.inner, 7), some (.inner, 8),
  some (.inner, 9), none, none]

-- A 24C02 is no RAM at $6000. `plug` counts in KiB, so cut the chip by hand.
private def work (bytes : Nat) : State :=
  State.remap { chip with wram := ⟨Array.replicate bytes 0⟩ }
#guard [0, 256, 8192, 8448].map (fun n ↦ (cpuAt (work n) 0x6000).isSome) ==
  [false, false, true, true]

/-! ## Line A20 -/

-- Mapper 600: bit 1 of $4016 switches the entire range.
private def abl := unlock (plug 600 0 { prg := 2048, chr := 0, chrRam := 32 })
#guard ([0, 1, 2, 3, 5] : List UInt8).map (fun v ↦ (banks (writes abl [(0x4016, v)]))[7]!) ==
  [7, 7, 0x107, 0x107, 7]
#guard banks (writes abl [(0x4016, 2), (0x4040, 0xff)]) ==
  [0x1ff, 0x101, 0x102, 0x103, 0x104, 0x105, 0x106, 0x107]
#guard (banks (writes abl [(0x4026, 0xff)]))[0]! == 0

-- Mapper 601: bit 7 of $4026, whose lines start high.
private def gear := plug 601 0 { prg := 2048, chr := 0, chrRam := 32 }
#guard (banks gear)[7]! == 0x107
#guard ([0x80, 0x7f, 0xff] : List UInt8).map (fun v ↦ (banks (writes (unlock gear) [(0x4026, v)]))[7]!) ==
  [0x107, 7, 0x107]
#guard (banks (writes (unlock gear) [(0x4016, 2), (0x4026, 0)]))[7]! == 7
-- Mapper 405 has no such line.
#guard banks (writes (unlock chip) [(0x4016, 2), (0x4026, 0xff)]) == [0, 1, 2, 3, 4, 5, 6, 7]

/-! ## The SB-2000 -/

private def subor := unlock (plug 602 0 { prg := 512, chr := 0, chrRam := 256, work := 512 })
-- Banks $00 to $7F are ROM and $80 to $FF are DRAM.
private def half := writes subor [(0x4040, 0x7f), (0x4041, 0x80), (0x4042, 0xff)]
#guard [0x8000, 0x9000, 0xafff].map (cpuAt half) ==
  [some (.prg, 508), some (.work, 0), some (.work, 511)]
#guard (read (writes half [(0x9000, 0x5a)]) 0x9000, read (writes half [(0x8000, 0x5a)]) 0x8000) ==
  (0x5a, 508 &&& 0xff)
-- $4300 chooses one of eight banks of 32 KiB. The UM6576 lacks the RAM at $5000.
#guard ([0, 5, 0xff] : List UInt8).map (fun v ↦ (writes subor [(0x4300, v)]).regs[Um6578.patternBank]!) == [0, 5, 7]
#guard (cpuAt subor 0x5000, cpuAt subor 0x6000) == (none, none)
-- Only $55 to $4301 resets the chip. The banks stay, so that a loaded game can run.
private def asks (s : State) : Bool := s.regs[Um6578.wantsReset]! != 0
private def again := writes half [(0x4301, 0x55)]
#guard (asks half, asks (writes half [(0x4301, 0x54)]), asks again) == (false, false, true)
#guard (asks again.softReset, isOpen again.softReset, banks again.softReset == banks half) ==
  (false, false, true)
#guard (banks half.softReset)[0]! == 0
#guard read subor 0x4302 &&& 0x80 == 0x80

/-! ## The header -/

private def header (mapper : Nat) (kind detail : UInt8) : ByteArray :=
  ⟨#[0x4e, 0x45, 0x53, 0x1a, 2, 0, (mapper &&& 15).toUInt8 <<< 4,
     (mapper &&& 0xf0).toUInt8 ||| 8 ||| kind, (mapper >>> 8).toUInt8, 0, 7, 9, 0, detail, 0, 0]⟩ ++
  ⟨Array.replicate 32768 0⟩
private def kind (mapper : Nat) (kind detail : UInt8) : Option ConsoleKind :=
  (Cartridge.parse (header mapper kind detail)).toOption.map (·.console)

#guard [405, 600, 601, 602].map (kind · 3 11) == List.replicate 4 (some .um6578)
-- Nothing else can run these programs, so a header may leave out the console.
#guard kind 405 0 0 == some .um6578
-- A contradiction, and consoles that we cannot build.
#guard [kind 405 3 5, kind 405 1 0, kind 0 3 11, kind 0 3 5] == [none, none, none, none]
#guard kind 0 0 0 == some .standard

end Lemurs.NES.Boards.Um6578Tests
