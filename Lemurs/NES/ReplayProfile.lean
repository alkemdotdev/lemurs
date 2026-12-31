import Lean.Data.Json

/-! Host measurements are separate from the emulated clocks. No inputs,
    image contents, RAM, paths or wall-clock timestamps are written. -/
namespace Lemurs.NES.ReplayProfile

def batchSize := 120

structure Batch where
  first : Nat
  last : Nat
  advance_ns : Nat
  judge_ns : Nat
  deriving Lean.ToJson, Inhabited

structure Data where
  completed : Array Batch := #[]
  partialBatch : Option Batch := none
  deriving Inhabited

def record (s : Data) (picture advance judge : Nat) : Data :=
  let b := s.partialBatch.getD ⟨picture, picture, 0, 0⟩
  let b := { b with last := picture, advance_ns := b.advance_ns + advance,
                    judge_ns := b.judge_ns + judge }
  if picture - b.first + 1 == batchSize then
    ⟨s.completed.push b, none⟩
  else { s with partialBatch := some b }

def batches (s : Data) : Array Batch :=
  match s.partialBatch with
  | some b => s.completed.push b
  | none => s.completed

def save (file : System.FilePath) (engine recording : String) (headless : Bool)
    (s : Data) : IO Unit := do
  let rows := batches s
  let some last := rows.back? | throw <| IO.userError "profile contains no observations"
  let result := Lean.Json.mkObj [
    ("version", .num 1), ("engine", .str engine), ("recording", .str recording),
    ("headless", Lean.toJson headless), ("pictures", Lean.toJson last.last), ("batch_size", Lean.toJson batchSize),
    ("batches", Lean.toJson rows)]
  IO.FS.withFile file .writeNew fun h ↦ h.putStrLn result.compress

#guard Id.run do
  let mut s : Data := {}
  for i in [1:122] do s := record s i 2 3
  let rows := batches s
  return rows.size == 2 && rows[0]!.first == 1 && rows[0]!.advance_ns == 240 &&
    rows[0]!.judge_ns == 360 && rows[1]!.first == 121 && rows[1]!.last == 121

end Lemurs.NES.ReplayProfile
