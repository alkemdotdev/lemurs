import Lean.Data.Json

/-! First observed differences over a complete prefix of the World 1-1 comparison.
    Frame 1 follows the first input. These are observations, never finish times. -/
namespace Lemurs.NES.Games.SMB1.Opening
open Lean

structure Sample where
  frame : Nat
  neutral : Nat
  right : Nat
  pixels : Nat
  ram : Nat
  deriving Inhabited, BEq

def samples (csv : String) : Except String (Array Sample) := do
  let header :: lines := csv.trimAscii.toString.splitOn "\n" | throw "missing comparison"
  unless header == "frame,neutralX_px,rightX_px,differentPixels_px,differentRamBytes_B" &&
         lines.length == 365 do throw "expected the 365-frame opening comparison"
  let mut rows := #[]
  for line in lines do
    let [some f, some n, some r, some p, some b] := (line.splitOn ",").map String.toNat?
      | throw "expected five unsigned decimal fields"
    unless f == rows.size + 1 && n <= 65535 && r <= 65535 && p <= 61440 && b <= 2048 do
      throw s!"bad frame number or value near frame {rows.size + 1}"
    rows := rows.push (Sample.mk f n r p b)
  return rows

structure Change where
  field : String
  frame : Nat
  deriving ToJson, BEq

structure Report where
  version : Nat := 1
  changes : List Change
  neutralX : Nat
  rightX : Nat
  deriving ToJson, BEq

/-- Limit the search before looking for changes. A later change must not leak into a prefix. -/
def report (rows : Array Sample) (frames : Nat) : Option Report := do
  guard (frames > 0 && frames ≤ rows.size)
  let window := rows.extract 0 frames
  let last ← window.back?
  let first := fun (field : String) (changed : Sample → Bool) ↦
    (window.find? changed).map fun row ↦ Change.mk field row.frame
  let events := [first "ram" (·.ram != 0), first "screen" (·.pixels != 0),
                 first "x" (fun row ↦ row.neutral != row.right)]
  return { changes := events.filterMap id, neutralX := last.neutral, rightX := last.right }

private def exampleRows : Array Sample := #[⟨1,40,40,0,1⟩, ⟨2,40,41,3,4⟩]
#guard (report #[] 1).isNone && (report exampleRows 0).isNone && (report exampleRows 3).isNone
#guard (report exampleRows 1).map Report.changes == some [⟨"ram",1⟩]
#guard (report exampleRows 2).map Report.changes == some [⟨"ram",1⟩,⟨"screen",2⟩,⟨"x",2⟩]

private structure Request where
  version : Nat
  frames : Nat
  deriving FromJson

def check (rows : Array Sample) (line : String) : Except String Report := do
  let j ← Json.parse line
  let obj ← j.getObj?
  unless obj.size == 2 do throw "expected version and frames"
  let request : Request ← fromJson? j
  unless request.version == 1 do throw "unsupported request version"
  let some result := report rows request.frames | throw s!"frames must be in 1..{rows.size}"
  return result

#guard (check exampleRows r#"{"version":1,"frames":1}"#).isOk
#guard !(check exampleRows r#"{"version":2,"frames":1}"#).isOk
#guard !(check exampleRows r#"{"version":1,"frames":1,"extra":true}"#).isOk

end Lemurs.NES.Games.SMB1.Opening
