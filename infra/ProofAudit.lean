import Lean.CoreM
import Lean.Util.CollectAxioms
import Lean.Util.Sorry

/-! Run from the repository root with `lake env lean --run infra/ProofAudit.lean`. -/
open Lean System

private def run (cmd : String) (args : Array String)
    (env : Array (String × Option String) := #[]) : IO Unit := do
  let child ← IO.Process.spawn { cmd, args, env }
  let status ← child.wait
  unless status == 0 do throw <| IO.userError s!"{cmd} failed with status {status}"

/-- Start from sources, never an old build tree or a list of known theorems. -/
private def sources : IO (Array Name) := do
  let files ← IO.Process.run { cmd := "git", args := #[
    "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--",
    "Lemurs.lean", "Lemurs/*.lean", "benchmarks/*.lean"] }
  let mut modules := #[]
  for file in files.splitOn "\x00" do
    if file.isEmpty then continue
    let parts := ((FilePath.mk file).withExtension "").components
    let mod := parts.foldl Name.str Name.anonymous
    unless mod.toString == String.intercalate "." parts do
      throw <| IO.userError s!"expected a Lean module path, got {file}"
    modules := modules.push mod
  unless modules.contains `Lemurs do throw <| IO.userError "missing Lemurs.lean"
  return modules

/-- Executables define the same global name and cannot share one environment. -/
private def hasMain (mod : Name) : IO Bool := do
  let (data, _) ← readModuleData (← findOLean mod)
  return data.constNames.contains `main

private def audit (modules : Array Name) : CoreM Nat := do
  let env ← getEnv
  let mut checked := 0
  let mut unexpected : Nat := 0
  for mod in modules do
    let some idx := env.getModuleIdx? mod | throwError "audit omitted module {mod}"
    for c in env.header.moduleData[idx.toNat]!.constants do
      -- Lean can merge declarations with the same name and type across roots.
      -- Check the actual module entry before looking up dependencies by name.
      if c.isAxiom then
        IO.eprintln s!"{mod}: declared unexpected axiom {c.name}"
        unexpected := unexpected + 1
      let some owner := env.getModuleIdxFor? c.name |
        throwError "{mod}: missing declaration {c.name}"
      if owner != idx then
        let other := env.header.modules[owner.toNat]!.module
        IO.eprintln s!"{mod}: duplicate declaration {c.name} in {other}"
        unexpected := unexpected + 1
        continue
      unless c.isTheorem do
        if c.type.hasSorry || (c.value? (allowOpaque := true)).any Expr.hasSorry then
          IO.eprintln s!"{mod}: {c.name} contains sorryAx"
          unexpected := unexpected + 1
        continue
      checked := checked + 1
      for ax in ← collectAxioms c.name do
        unless [`propext, `Quot.sound, `Classical.choice].contains ax do
          IO.eprintln s!"{mod}: {c.name} depends on unexpected axiom {ax}"
          unexpected := unexpected + 1
  if unexpected > 0 then throwError "found {unexpected} declaration audit failures"
  return checked

/-- Load private declarations without running module initializers or trusting cached axiom lists.
Only a count may escape the lifetime of the imported environment. -/
private unsafe def inspectRoot (root : Name) (modules : Array Name) : IO Nat :=
  withImportModules #[{module := root}] {} fun env => do
    let (n, _) ← (audit modules).toIO {fileName := "", fileMap := default} {env}
    return n

unsafe def main : IO Unit := do
  let modules ← sources
  -- Anonymous examples disappear after elaboration. Catch their warnings at build time.
  run "lake" (#["--quiet", "--wfail", "build"] ++ modules.map toString)
  let programs ← modules.filterM hasMain
  let shared := modules.filter (!programs.contains ·)
  IO.FS.withTempDir fun dir => do
    let source := dir / "ProofRoot.lean"
    let imports := shared.map fun m => toString ({module := m, isExported := false} : Import)
    IO.FS.writeFile source (String.intercalate "\n" imports.toList ++ "\n")
    run "lean" #[s!"--root={dir}", "-o", (source.withExtension "olean").toString, source.toString]
    searchPathRef.modify (dir :: ·)
    let mut count ← inspectRoot `ProofRoot shared
    for program in programs do
      count := count + (← inspectRoot program #[program])
    if count == 0 then throw <| IO.userError "empty Lean theorem inventory"
    IO.println s!"Checked axioms of {count} theorem declarations in {modules.size} modules."
    let path := SearchPath.toString (← searchPathRef.get)
    run "leanchecker" #["--fresh", "-v", "ProofRoot"] #[("LEAN_PATH", some path)]
    if !programs.isEmpty then run "leanchecker" (#["-v"] ++ programs.map toString)
    IO.println s!"Fresh replay covered {shared.size} shared modules."
    IO.println s!"Replayed {programs.size} programs against their imports."
