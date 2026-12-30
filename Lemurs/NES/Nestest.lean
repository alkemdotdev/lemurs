import Lemurs.Core.Fixture
import Lemurs.Hardware.MOS6502.Step

/-! Compare the shared 2A03 executor with Kevin Horton's automation run. See Nestest.md. -/
namespace Lemurs.NES.Nestest
open Lemurs.Hardware.MOS6502

private def romSHA := "f67d55fd6b3cf0bad1cc85f1df0d739c65b53e79cecb7fea8f77ec0eadab0004"
private def logSHA := "442c4dd5539c7e88b3fd73c7b732a7eadbd22b47c2cd9e58397ef147f64f6f8f"

private structure Memory where
  prg : ByteArray
  ram : ByteArray := ByteArray.mk (Array.replicate 2048 0)
  cycles : Nat := 7
  audioWrites : Nat := 0
  fault : Option String := none

private def peek (m : Memory) (addr : UInt16) : Option UInt8 :=
  if addr < 0x2000 then m.ram[addr.toNat % 2048]?
  else if addr ≥ 0x8000 then m.prg[addr.toNat % 16384]?
  else none

private def reject (m : Memory) (op : String) (addr : UInt16) : Memory :=
  if m.fault.isSome then m
  else { m with fault := some s!"unsupported {op} at ${addr.toBitVec.toHex}, cycle {m.cycles}" }

/-- Only the five write-only effects of the audio epilogue are in scope. -/
private def audio : Array UInt16 := #[0x4015, 0x4004, 0x4005, 0x4006, 0x4007]

private def nrom : Bus Memory where
  read m addr :=
    let next := { m with cycles := m.cycles + 1 }
    match peek m addr with
    | some value => (value, next)
    | none => (0, reject next "read" addr)
  write m addr value :=
    let next := { m with cycles := m.cycles + 1 }
    if addr < 0x2000 then { next with ram := m.ram.set! (addr.toNat % 2048) value }
    else if audio[m.audioWrites]? == some addr then
      { next with audioWrites := m.audioWrites + 1 }
    else reject next "write" addr

/-- The pinned ASCII log has fixed columns. Compare the complete status byte, including
its convention for the two nonphysical bits. Skip disassembly, memory annotations and PPU. -/
private def checkRow (m : Machine Memory) (line : String.Slice) : Except String Unit := do
  let r := m.cpu
  let some op := peek m.bus r.pc | throw s!"unsupported fetch at ${r.pc.toBitVec.toHex}"
  let hex := fun v : UInt8 ↦ v.toBitVec.toHex
  let regs := s!"A:{hex r.a} X:{hex r.x} Y:{hex r.y} P:{hex r.p} SP:{hex r.sp}"
  let actual := s!"{r.pc.toBitVec.toHex}  {hex op} {regs} CYC:{m.bus.cycles}".toUpper
  let expected := s!"{line.take 8} {(line.drop 48).take 25} {line.drop 86}"
  unless actual == expected do
    throw s!"expected {expected}, got {actual}"

private def run (prg : ByteArray) (log : String) : Except String Nat := do
  let mut m : Machine Memory := {
    cpu := { pc := 0xc000, a := 0, x := 0, y := 0, p := 0x24, sp := 0xfd }
    bus := { prg }
  }
  let mut rows := 0
  for line in log.lines do
    rows := rows + 1
    if let .error reason := checkRow m line then throw s!"row {rows}: {reason}"
    m := step .nes nrom m
    if let some fault := m.bus.fault then throw s!"row {rows}: {fault}"
    if m.jammed then throw s!"row {rows}: CPU jammed"
  unless rows == 8991 do throw s!"expected 8991 rows, got {rows}"
  unless m.bus.audioWrites == audio.size do throw "incomplete audio epilogue"
  let a := m.bus.ram[2]!
  let b := m.bus.ram[3]!
  unless a == 0 && b == 0 do throw s!"failure codes $02={a.toBitVec.toHex}, $03={b.toBitVec.toHex}"
  return rows

-- A synthetic NOP distinguishes the pre-step state from a changed flag, opcode or clock.
#guard
  let spaces := fun n ↦ String.ofList (List.replicate n ' ')
  let line := "8000  EA" ++ spaces 40 ++ "A:01 X:02 Y:03 P:25 SP:FC" ++ spaces 13 ++ "CYC:9"
  let check := fun (op p : UInt8) (cycles : Nat) ↦
    (checkRow { cpu := ⟨0x8000, 1, 2, 3, p, 0xfc⟩, bus := { prg := ByteArray.mk #[op], cycles } }
      line.toSlice).isOk
  check 0xea 0x25 9 && !check 0xea 0x24 9 && !check 0xea 0x25 8 && !check 0xaa 0x25 9

-- Check both mirrors and fail closed on device reads or writes outside the fixture's map.
#guard
  let m : Memory := { prg := ByteArray.mk #[0xea] }
  let n := nrom.write m 0x1fff 0x56
  (peek n 0x07ff == some 0x56 && peek n 0x8000 == some 0xea && peek n 0xc000 == some 0xea &&
    n.cycles == 8 && (nrom.read n 0x4015).2.fault.isSome && (nrom.write n 0x8000 0).fault.isSome &&
    (nrom.write n 0x4015 0).audioWrites == 1 && (nrom.write n 0x4004 0).fault.isSome)

def cli (args : List String) : IO UInt32 := do
  let [romPath, logPath] := args | do
    IO.eprintln "usage: nestest nestest.nes nestest.log"
    return 2
  try
    let image ← Lemurs.Fixture.load romPath "nestest.nes" 24592 romSHA
    let bytes ← Lemurs.Fixture.load logPath "nestest.log" 859167 logSHA
    let some log := String.fromUTF8? bytes | throw <| IO.userError "invalid UTF-8 log"
    let rows ← IO.ofExcept (run (image.extract 16 (16 + 16384)) log)
    IO.println s!"nestest matched {rows} rows (PC, opcode, A, X, Y, P, SP, CYC), $02=$03=00"
    return 0
  catch e =>
    IO.eprintln e
    return 1

end Lemurs.NES.Nestest

def main := Lemurs.NES.Nestest.cli
