import Lemurs.NES.Console

/-! Private pipe to `difftest console`. The only inputs are a step limit
and a cartridge on stdin. Both controllers stay released. -/
open Lemurs.NES

namespace Lemurs.NES.Instructions

-- JSON arrays in declaration order of the Rust State and Boundary structs.
private def emit (s : Console.State) (entry : Bool) : IO Unit := do
  let c := s.cpu
  let p := s.bus.ppu
  IO.println s!"[[{c.pc},{c.sp},{c.a},{c.x},{c.y},{c.p}],{s.bus.cycles},{p.scanline},{p.dot},{p.latch},{entry}]"

private def advance (s : Console.State) : IO Console.State := do
  let next := Console.step s
  if next.jammed then throw (IO.userError s!"CPU jam at cycle {next.bus.cycles}")
  if next.bus.fault then throw (IO.userError s!"DMA fault at cycle {next.bus.cycles}")
  return next

def trace (rom : ByteArray) (steps : Nat) : IO Unit := do
  let mut s ← IO.ofExcept (Console.load rom)
  emit s false
  for _ in [:steps] do
    -- TetaNES clock_instr includes interrupt service after the opcode.
    -- Only Lean's own poll can request its separate interrupt entry.
    if (Bus.selected s.poll).isSome then
      throw (IO.userError s!"consecutive interrupt entries at cycle {s.bus.cycles}")
    s ← advance s
    let entry := (Bus.selected s.poll).isSome
    if entry then s ← advance s
    emit s entry

end Lemurs.NES.Instructions

def main (args : List String) : IO Unit := do
  let [limit] := args | throw (IO.userError "use cargo lemurs difftest console")
  let some steps := limit.toNat? | throw (IO.userError "expected instruction count")
  Instructions.trace (← (← IO.getStdin).readBinToEnd) steps
