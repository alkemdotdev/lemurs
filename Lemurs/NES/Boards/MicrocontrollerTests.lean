import Lemurs.NES.Boards.Probe
import Lemurs.NES.Console

/-!
# Check the PIC16C54 and the board that carries it

The instruction examples are those of section 10 in the data sheet, with the words of its table
10-2. The sections and figures in the comments belong to the same document.
http://ww1.microchip.com/downloads/en/DeviceDoc/30453E.pdf
-/
namespace Lemurs.NES.Boards.MicrocontrollerTests
open Probe

/-- Little-endian words from $000 up. The last word of the chip jumps to the first one. -/
private def rom (words : List Nat) : ByteArray :=
  let all := words ++ List.replicate (511 - words.length) 0 ++ [0xa00]
  ⟨(all.flatMap fun w ↦ [w.toUInt8, (w >>> 8).toUInt8]).toArray⟩

/-- A chip that is about to run the first of these words. -/
private def chip (words : List Nat) : PIC16C54 := { PIC16C54.withProgram (rom words) with pc := 0 }

/-- Run for whole instruction times with the same levels on the pins. -/
private def run (c : PIC16C54) (times : Nat) (pins : UInt32 := 0) : PIC16C54 :=
  Nat.repeat (·.clock pins) (4 * times) c

private def status (c : PIC16C54) : UInt8 := c.files[3]!

/-! ## Instructions -/

/-- Run one word with `w` and register 8. Return W, the register, and the flags Z, DC and C. -/
private def one (word : Nat) (w reg : UInt8) (carry := false) : List UInt8 :=
  let c := chip [word]
  let files := (c.files.set! 8 reg).set! 3 (if carry then 0x19 else 0x18)
  let c := run { c with w, files } 1
  [c.w, c.files[8]!, status c &&& 7]

-- SUBWF with d = 1, whose C means that nothing was borrowed.
#guard [one 0x0a8 2 3, one 0x0a8 2 2, one 0x0a8 2 1] == [[2, 1, 3], [2, 0, 7], [2, 0xff, 0]]
-- ADDWF, ANDWF, IORWF and XORWF.
#guard [one 0x1c8 0x17 0xc2, one 0x168 0x17 0xc2, one 0x108 0x91 0x13, one 0x1a8 0xb5 0xaf] ==
  [[0xd9, 0xc2, 0], [0x17, 2, 0], [0x93, 0x13, 0], [0xb5, 0x1a, 0]]
-- The digit carry is a carry out of bit 3.
#guard [one 0x1c8 1 0x0f, one 0x1c8 1 0xff] == [[0x10, 0x0f, 2], [0, 0xff, 7]]
-- COMF, DECF to zero, SWAPF, CLRF and CLRW. MOVWF and MOVF.
#guard [one 0x248 0 0x13, one 0x0e8 9 1, one 0x388 0 0xa5, one 0x068 9 0x5a, one 0x040 0x5a 7] ==
  [[0xec, 0x13, 0], [9, 0, 4], [0x5a, 0xa5, 0], [9, 0, 4], [0, 7, 4]]
#guard [one 0x028 0x4f 0xff, one 0x208 1 0] == [[0x4f, 0x4f, 0], [0, 0, 4]]
-- RLF and RRF turn through the carry.
#guard [one 0x348 0 0xe6, one 0x308 0 0xe6, one 0x348 0 1 true, one 0x308 0 2 true] ==
  [[0xcc, 0xe6, 1], [0x73, 0xe6, 0], [3, 1, 0], [0x81, 2, 0]]
-- BCF and BSF of bit 7. INCF wraps to zero, and INCFSZ leaves the flags alone.
#guard [one 0x4e8 0 0xc7, one 0x5e8 0 0x0a, one 0x2a8 9 0xff, one 0x3e8 9 0xff] ==
  [[0, 0x47, 0], [0, 0x8a, 0], [9, 0, 4], [9, 0, 0]]
-- MOVLW, IORLW, ANDLW and XORLW.
#guard [one 0xc5a 1 0, one 0xd35 0x9a 0, one 0xe5f 0xa3 0, one 0xfaf 0xb5 0].map (·.head!) ==
  [0x5a, 0xbf, 3, 0x1a]
-- CLRF STATUS leaves 000u u1uu, and a move cannot reach TO and PD (section 6.3).
#guard status (run { chip [0x063] with files := (Array.replicate 32 0).set! 3 0xfb } 1) == 0x1f
#guard status (run { chip [0x023] with w := 0xff, files := Array.replicate 32 0 } 1) == 0xe7
-- SLEEP sets TO, clears PD and stops the chip. CLRWDT sets both.
#guard let c := run (chip [0x003, 0xc55]) 5; (status c &&& 0x18, c.w, c.pc) == (0x10, 0, 1)
#guard status (run { chip [0x004] with files := Array.replicate 32 0 } 1) == 0x18

/-! ## The program counter -/

-- A reset starts at $1FF, and a NOP there goes on at $000 (section 6.1).
#guard ((PIC16C54.withProgram (rom [0xc5a])).pc, (run (.withProgram ((rom [0xc5a]).set! 1023 0)) 2).w) ==
  (0x1ff, 0x5a)
-- A skip that skips, GOTO, CALL and RETLW take two instruction times, anything else one.
private def times (words : List Nat) : Option Nat :=
  (List.range 12).find? fun n ↦ (run (chip words) n).w == 0x77
#guard times [0, 0xc77] == some 2
-- PD is 1 after a reset, so BTFSC PD goes on and BTFSS PD skips.
#guard [times [0x663, 0xc77], times [0x763, 0, 0xc77]] == [some 2, some 3]
#guard [times [0xa03, 0, 0, 0xc77], times [0x903, 0, 0, 0x877]] == [some 3, some 3]
-- CALL and a write to PCL clear bit 8, GOTO sets all nine (section 6.5).
#guard (run { chip [] with pc := 0x1f0, program := .replicate 512 0x955 } 1).pc == 0x55
#guard (run { chip [] with pc := 0x1f0, program := .replicate 512 0x022, w := 0x55 } 1).pc == 0x55
#guard (run { chip [] with program := .replicate 512 0xb55 } 1).pc == 0x155
-- ADDWF PCL counts from the next word, which makes a table.
#guard (run (chip [0xc02, 0x1e2, 0x810, 0x811, 0x812]) 5).w == 0x12
-- The third CALL in a row pushes the first return address out of the stack, and then RETLW keeps
-- returning to the older of the last two (section 6.6).
#guard let c := run (chip [0x901, 0x902, 0x903]) 6; (c.stack1, c.stack2) == (3, 2)
#guard let c := run { chip [0x800] with stack1 := 0, stack2 := 0x33 } 2; (c.pc, c.stack1) == (0, 0x33)

/-! ## Registers -/

-- Example 6-2 clears $10 to $1F through INDF.
#guard let c := chip [0xc10, 0x024, 0x060, 0x2a4, 0x684, 0xa02, 0xa06]
  let c := run { c with files := (Array.replicate 32 0xaa).set! 3 0x18 } 120
  c.files.extract 7 32 == Array.replicate 9 0xaa ++ Array.replicate 16 0
-- FSR has 5 bits and the others read as 1. INDF behind itself reads as 0 (section 6.7).
#guard (run (chip [0x064, 0x204]) 2).w == 0xe0
#guard let c := run (chip [0xc5a, 0x020, 0x200]) 3; (c.w, status c &&& 4) == (0, 4)
-- Figure 8-3: the timer rests for two instructions after a write. Figure 8-4 halves its speed.
private def timer (option : Nat) : List UInt8 :=
  let c := chip ([0xc00 + option, 0x002, 0xc50, 0x021] ++ List.replicate 6 0x201)
  (List.range 6).map fun i ↦ (run c (5 + i)).w
#guard timer 0x08 == [0x50, 0x50, 0x50, 0x51, 0x52, 0x53]
#guard timer 0x00 == [0x50, 0x50, 0x50, 0x50, 0x51, 0x51]
-- It follows its unconnected pin after a reset.
#guard (run (chip [0xc50, 0x021, 0, 0, 0, 0, 0, 0, 0x201]) 9).w == 0x50

/-! ## Pins -/

-- Every pin is an input at first. TRIS 0 drives it with the latch (section 7.4).
#guard (run (chip []) 1).ask 0 == 0xfff
#guard (run (chip [0xc05, 0x025, 0xc08, 0x005]) 4).ask 0 == 0xffd
#guard (run (chip [0xcc3, 0x026, 0xc0f, 0x006]) 4).ask 0 == 0xcff
-- A read sees the pins, and RA4 to RA7 as 0. A driven pin shows its latch.
#guard [0x205, 0x206].map (fun word ↦ (run (chip [word]) 1 0xa5b).w) == [0x0b, 0xa5]
#guard (run (chip [0xc0a, 0x025, 0xc0c, 0x005, 0x205]) 5 0xff5).w == 0x06
-- BSF writes the levels of the other pins back into their latches (section 7.6.1).
#guard (run (chip [0x526]) 1 0xa50).files[6]! == 0xa7
-- The chip samples in the second clock and moves its pins with the fourth (section 3.1).
private def sampled (levels : List UInt32) : UInt8 := (levels.foldl PIC16C54.clock (chip [0x206])).w
#guard [[0x110, 0x220, 0x330, 0x440], [0, 0x220, 0, 0]].map sampled == [0x22, 0x22]
#guard (List.range 5).map (fun n ↦ ((List.replicate n 0).foldl PIC16C54.clock (chip [0x005])).ask 0) ==
  [0xfff, 0xfff, 0xfff, 0xfff, 0xff0]

/-! ## The board -/

/-- The cartridge with this program in the chip. -/
private def cart (words : List Nat) : State :=
  State.powerOn { plug 355 0 { prg := 32, chr := 0, chrRam := 8, work := 0 } with disk := rom words }

/-- W after the chip read port A or port B with one address on the CPU's bus. -/
private def seen (word addr : Nat) : UInt8 :=
  (Nat.repeat (·.tick addr) 12 (cart [word])).parts.pic.w

-- The page's table. RA1 to RA3 are A6 to A4, and the console pulls RA0 up.
#guard [0, 0x40, 0x20, 0x10].map (seen 0x205) == [1, 3, 5, 9]
-- RB0 to RB7 are A12, A7, A10, A11, A9, A8, A13 and A14.
#guard [0x1000, 0x80, 0x400, 0x800, 0x200, 0x100, 0x2000, 0x4000].map (seen 0x206) ==
  [1, 2, 4, 8, 0x10, 0x20, 0x40, 0x80]
-- A15 and the low four lines lead nowhere.
#guard [0x205, 0x206].map (seen · 0x800f) == [1, 0]
-- 3D Block waits in loops from $E180 up, where port B reads $E2.
#guard seen 0x206 0xe180 == 0xe2

-- The GOTO at $1FF takes eight cycles. MOVLW $0E and TRIS 5 then pull the line low.
private def interrupts := cart [0xc0e, 0x005, 0xc0f, 0x005]
#guard cyclesToIrq interrupts == some 16
#guard (List.range 26).filter (fun n ↦ (Nat.repeat State.tick n interrupts).irq) ==
  (List.range 8).map (· + 16)
-- Reset does not reach the chip.
#guard (Nat.repeat State.tick 16 interrupts).softReset.irq
-- It is NROM with pattern RAM otherwise.
#guard prgBanks (writes (cart []) [(0x8000, 1), (0x4800, 0x32), (0xe180, 7)]) == [0, 1, 2, 3]
#guard (cart []).ppuMap[0]! != 0 && cyclesToIrq (cart []) 2000 == none

/-! ## The console -/

/-- The chip collects port A in its register 8 while the console runs these accesses. -/
private def collected (run : Console.Devices → Console.Devices) (getFirst := true) : UInt8 :=
  let bus := (Console.powerWith (cart [0x205, 0x128, 0xa00]) { getFirst }).bus
  (run bus).ppu.cart.parts.pic.files[8]!

private def reads (addr : Nat) := Nat.repeat (fun s ↦ (Console.cpuRead s addr).2) 32
-- The seven cycles of a reset only touch $00FF, $01xx and the vector, which all raise A4 to A6.
-- The chip has just started then and sees none of them.
#guard [0x8000, 0x8010, 0x2020, 0x0040].map (fun a ↦ collected (reads a)) == [1, 9, 5, 3]
#guard collected (Nat.repeat (Console.cpuWrite · 0x0070 0) 32) == 15
-- The chip looks at every fourth cycle. During a sprite transfer it meets only the writes to
-- $2004, or only the reads if the DMA unit starts on the other half of its clock.
private def transfer (s : Console.Devices) := reads 0x8000 { s with oamPage := some 2 }
#guard [true, false].map (collected transfer ·) == [1, 15]

/-! ## The loader -/

private def image (extra : Nat) (byte14 : UInt8) : ByteArray :=
  ⟨#[0x4e, 0x45, 0x53, 0x1a, 2, 0, 0x31, 0x68, 1, 0, 0, 7, 0, 0, byte14, 1]⟩ ++
    ⟨Array.replicate 32768 0⟩ ++ (rom [0xc0e, 0x005]).extract 0 extra

private def problem (rom : ByteArray) : String :=
  match Cartridge.parse rom with | .ok _ => "" | .error e => e

#guard match Cartridge.parse (image 1024 1) with
  | .ok s => cyclesToIrq s == some 16
  | .error _ => false
-- Without its program the chip would stay silent and the game would hang.
#guard problem (image 1024 0) == "3D-BLOCK needs an extra ROM, and byte 14 of the header announces none"
#guard problem (image 0 1) ==
  "byte 14 of the header announces another ROM, but the file ends after CHR ROM"

end Lemurs.NES.Boards.MicrocontrollerTests
