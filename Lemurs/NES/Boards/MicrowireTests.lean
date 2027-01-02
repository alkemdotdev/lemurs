import Lemurs.NES.Boards.Microwire
import Lemurs.NES.Boards.State

/-!
# Talk to a serial EEPROM

A test board drives the chip from $5200, with select in bit 2, the clock in bit
1 and data in bit 0. It reads the output at $5500.
-/
namespace Lemurs.NES.Boards.MicrowireTests
open Syntax

private def board (chip : Microwire) : Board where
  name := "EEPROM"
  source := ""
  cpu := []
  names := sideBySide
  power := chip.power
  write := [when (addr.is 0x5200) (chip.drive (data.bit 2) (data.bit 1) (data.bit 0))]
  read := [⟨addr.is 0x5500, chip.output, []⟩]

private def small : Microwire := { first := 10, offset := 0x100 }
private def wide : Microwire := { first := 3, word := 16, addressBits := 8 }

/-- Each byte of work RAM holds its own number. -/
private def plug (chip : Microwire) (size : Nat) : State :=
  .powerOn { board := board chip, prg := ⟨#[0]⟩, ciram := ⟨Array.replicate 2048 0⟩
             wram := ⟨(Array.range size).map Nat.toUInt8⟩ }

private def pins (s : State) (v : Nat) : State := s.cpuWrite 0x5200 v.toUInt8
private def output (s : State) : Nat := (s.cpuFetch 0x5500 0).1.toNat

/-- Clock `count` bits of `value` into the chip, highest first. -/
private def give (s : State) (value count : Nat) : State :=
  (List.range count).foldl (init := s) fun s i ↦
    let bit := if value.testBit (count - 1 - i) then 1 else 0
    pins (pins s (4 + bit)) (6 + bit)

/-- Clock `count` bits out of the chip. -/
private def takeBits (s : State) (count : Nat) : Nat × State :=
  (List.range count).foldl (init := (0, s)) fun (n, s) _ ↦
    let s := pins (pins s 4) 6
    (2 * n + output s, s)

/-- Deselect the chip, then send a start bit and an instruction. -/
private def order (s : State) (code address bits : Nat) : State :=
  give (pins (pins s 0) 4) ((4 + code) <<< bits ||| address) (bits + 3)

private def read8 (s : State) (address : Nat) : Nat := (takeBits (order s 2 address 9) 8).1
private def read16 (s : State) (address : Nat) : Nat := (takeBits (order s 2 address 8) 16).1
private def write8 (s : State) (address value : Nat) : State := give (order s 1 address 9) value 8
private def write16 (s : State) (address value : Nat) : State := give (order s 1 address 8) value 16
private def unlock8 (s : State) : State := order s 0 0x180 9

private def s8 : State := plug small 0x300
private def s16 : State := plug wide 0x100

-- A read starts with one extra 0 after the address. An idle chip answers 1.
#guard output s8 == 1
#guard output (order s8 2 0x1ff 9) == 0
#guard output (pins (order s8 2 0x1ff 9) 0) == 1
-- Cells start at the offset, here $100, so address $0A5 holds $A5.
#guard read8 s8 0x0a5 == 0xa5
#guard read8 s8 0x1c3 == 0xc3
-- The next word follows without another instruction, and the last one wraps.
#guard (takeBits (order s8 2 0x041 9) 24).1 == 0x414243
#guard (takeBits (order s8 2 0x1ff 9) 16).1 == 0xff00
-- A write needs the unlock instruction. The lock instruction ends it.
#guard read8 (write8 s8 0x012 0x9c) 0x012 == 0x12
#guard read8 (write8 (unlock8 s8) 0x012 0x9c) 0x012 == 0x9c
#guard read8 (write8 (unlock8 s8) 0x012 0x9c) 0x013 == 0x13
#guard read8 (write8 (order (unlock8 s8) 0 0 9) 0x012 0x9c) 0x012 == 0x12
-- Seven bits of eight write nothing.
#guard read8 (give (order (unlock8 s8) 1 0x012 9) 0x4e 7) 0x012 == 0x12
-- Erase one word, erase all of them and write all of them.
#guard read8 (order s8 3 0x012 9) 0x012 == 0x12
#guard read8 (order (unlock8 s8) 3 0x012 9) 0x012 == 0xff
#guard read8 (order (unlock8 s8) 3 0x012 9) 0x011 == 0x11
#guard [0, 0x1fe].map (read8 (order (unlock8 s8) 0 0x100 9)) == [0xff, 0xff]
#guard [0, 0x1fe].map (read8 (give (order (unlock8 s8) 0 0x080 9) 0x3c 8)) == [0x3c, 0x3c]
-- Work RAM outside the cells keeps its bytes.
#guard (order (unlock8 s8) 0 0x100 9).wram[0xff]! == 0xff
#guard (give (order (unlock8 s8) 0 0x080 9) 0x3c 8).wram[0x07]! == 0x07
-- The clock counts only while the chip is selected.
#guard output ((List.range 30).foldl (fun s _ ↦ pins (pins s 1) 3) s8) == 1
-- Leading zeros before the start bit do not count.
#guard (takeBits (give (give (pins s8 4) 0 5) 0xca5 12) 8).1 == 0xa5
-- Words of 16 bits store the high byte first. Address bit 7 of a 93C56 is not connected.
#guard read16 s16 0x21 == 0x4243
#guard read16 s16 0xa1 == 0x4243
#guard read16 (write16 s16 0x21 0xbeef) 0x21 == 0x4243
#guard read16 (write16 (order s16 0 0xc0 8) 0x21 0xbeef) 0x21 == 0xbeef
#guard read16 (order (order s16 0 0xc0 8) 3 0x21 8) 0x21 == 0xffff
#guard (takeBits (order s16 2 0x7f 8) 32).1 == 0xfeff0001

end Lemurs.NES.Boards.MicrowireTests
