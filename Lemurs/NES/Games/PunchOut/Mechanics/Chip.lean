import Lemurs.Hardware.MOS6502.Step

/-! Call one routine of the cartridge on the shared 6502. Work RAM and the MMC2
    program banks are real. Picture, sound and palette registers ignore writes. -/
namespace Lemurs.NES.Games.PunchOut.Mechanics.Chip
open Lemurs.Hardware.MOS6502

structure Memory where
  /-- The 128 KiB program without the 16-byte header. -/
  program : ByteArray
  ram : ByteArray
  /-- The 8 KiB bank at `$8000`. The last three banks stay at `$A000`–`$FFFF`. -/
  bank : Nat
  /-- Buttons in the order of the controller's shift register, A first in bit 0. -/
  pad : Nat := 0
  shift : Nat := 0
  /-- Bit 6 of `$2002` flips on each read, because the program waits for both values
      when it splits the picture at sprite 0. -/
  hit : Bool := false

instance : Inhabited Memory := ⟨⟨.empty, .empty, 0, 0, 0, false⟩⟩

def Memory.peek (m : Memory) (a : Nat) : UInt8 :=
  if a < 0x2000 then m.ram.get! (a % 2048)
  else if a ≥ 0xa000 then m.program.get! (0x10000 + a)
  else if a ≥ 0x8000 then m.program.get! (m.bank * 8192 + a - 0x8000)
  else 0

private def read (m : Memory) (a : UInt16) : UInt8 × Memory :=
  if a == 0x4016 then ((m.shift &&& 1).toUInt8, { m with shift := m.shift >>> 1 })
  else if a == 0x2002 then (if m.hit then 0xc0 else 0x80, { m with hit := !m.hit })
  else (m.peek a.toNat, m)

private def write (m : Memory) (a : UInt16) (v : UInt8) : Memory :=
  if a < 0x2000 then { m with ram := m.ram.set! (a.toNat % 2048) v }
  else if a == 0x4016 then { m with shift := m.pad }
  else if 0xa000 ≤ a && a < 0xb000 then { m with bank := v.toNat % 16 }
  else m

def bus : Bus Memory := ⟨read, write⟩

/-- Returning here ends the call. No code lives at this address. -/
def stop : UInt16 := 0x5000

def run (fuel : Nat) (m : Machine Memory) : Option (Machine Memory) := Id.run do
  let mut m := m
  for _ in [0:fuel] do
    if m.cpu.pc == stop then return some m
    if m.jammed then return none
    m := step .nes bus m
  return none

/-- Call a subroutine as JSR would. -/
def call (m : Memory) (pc : Nat) (a : Nat := 0) (carry : Bool := false) : Option (Machine Memory) :=
  let ram := (m.ram.set! 0x1ff 0x4f).set! 0x1fe 0xff
  run 100000 ⟨⟨pc.toUInt16, a.toUInt8, 0, 0, 0x24 ||| carry.toUInt8, 0xfd⟩, { m with ram }, false⟩

/-- Deliver the picture interrupt at `$A008`. Its RTI pops a status byte and the stop address. -/
def picture (m : Memory) (pad : Nat) : Option Memory :=
  let ram := ((m.ram.set! 0x1ff 0x50).set! 0x1fe 0x00).set! 0x1fd 0x24
  (run 100000 ⟨⟨0xa008, 0, 0, 0, 0x24, 0xfc⟩, { m with ram, pad }, false⟩).map (·.bus)

/-- Program a cartridge word by word. Tests use it to run public code. -/
def ofProgram (bytes : List (Nat × List Nat)) : Memory := Id.run do
  let mut program := ByteArray.mk (Array.replicate 131072 0)
  for (address, code) in bytes do
    for (v, i) in code.zipIdx do program := program.set! (0x10000 + address + i) v.toUInt8
  return ⟨program, ⟨Array.replicate 2048 0⟩, 0, 0, 0, false⟩

-- LDA #7, STA $10, RTS, then a picture that reads one button and returns.
#guard ((call (ofProgram [(0xc000, [0xa9, 7, 0x85, 0x10, 0x60])]) 0xc000).map
  fun m ↦ m.bus.ram.get! 0x10) == some 7
#guard ((picture (ofProgram [(0xa008, [0x8d, 0x16, 0x40, 0xad, 0x16, 0x40, 0x85, 0x10, 0x40])]) 1).map
  fun m ↦ m.ram.get! 0x10) == some 1

end Lemurs.NES.Games.PunchOut.Mechanics.Chip
