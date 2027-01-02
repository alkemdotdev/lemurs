import Lake.Toml.Load
import Lemurs.NES.Games.SMB1.FullGame

/-! Bind published runs to the rules this grader actually implements.
    Read both files on every invocation, including direct Lake runs. -/
namespace Lemurs.NES.Games.SMB1.FullGame
open Lake.Toml

private def table (parent : Table) (key : Lean.Name) : Except String Table := do
  let some (.table _ t) := parent.find? key | throw s!"expected table [{key}]"
  return t

private def expect (t : Table) (key : Lean.Name) (expected : String) : Except String Unit := do
  let some value := t.find? key | throw s!"missing {key}"
  if let .string _ s := value then
    if s == expected then return
  throw s!"expected {key} = \"{expected}\", got {value}"

def Metric.fromToml (id : String) (t : Table) : Except String Metric := do
  let clock := (← route id).clock
  let some (.integer _ n) := t.find? `rule_version | throw "expected integer rule_version"
  unless n == ruleVersion do throw s!"expected rule_version = {ruleVersion}, got {n}"
  expect t `grader "full-game"
  expect t `revision revisionId
  expect t `timing videoStandard
  expect t `clock clock.id
  expect t `score_unit "frames"
  expect t `unit "ms"
  expect t `direction "min"
  return ⟨id, clock⟩

private def readRules (manifest : Table) : Except String (Array Metric) := do
  expect (← table manifest `revisions) `world "cartridge.json"
  let grader ← table (← table manifest `graders) `«full-game»
  expect grader `runner "lake"
  expect grader `target "nes-smb1"
  let categories ← table manifest `categories
  if categories.items.isEmpty then throw "missing full-game categories"
  categories.items.mapM fun (name, value) => do
    let .str .anonymous id := name | throw s!"expected a category slug, got {name}"
    let .table _ t := value | throw s!"expected table [categories.{id}]"
    (Metric.fromToml id t).mapError (s!"[categories.{id}] {·}")

private def dir : System.FilePath := "Lemurs/NES/Games/SMB1"

def loadManifest : IO Table := do
  let path := dir / "game.toml"
  let input := Lean.Parser.mkInputContext (← IO.FS.readFile path) path.toString
  match ← (loadToml input).toBaseIO with
    | .ok t => pure t
    | .error errors => do
      let messages ← errors.toList.mapM (·.toString)
      throw <| IO.userError ("\n".intercalate messages)

def loadCatalog : IO Catalog := do
  let manifest ← loadManifest
  let metrics ← IO.ofExcept <| (readRules manifest).mapError (s!"{dir}/game.toml: {·}")
  let ledger := dir / "runs.json"
  let json := Lean.Json.parse (← IO.FS.readFile ledger)
  let listings := json.bind (·.getObjValAs? (Array Listing) "runs")
  let runs ← IO.ofExcept <| listings.mapError (s!"{ledger}: {·}")
  for run in runs do
    unless metrics.any (·.id == run.metric) do
      throw <| IO.userError s!"{ledger}: {run.id} refers to unknown category {run.metric}"
  return ⟨metrics, runs⟩

end Lemurs.NES.Games.SMB1.FullGame
