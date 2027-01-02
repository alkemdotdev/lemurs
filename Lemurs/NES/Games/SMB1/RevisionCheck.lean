import Lemurs.NES.Games.SMB1.Catalog

/-! Check full-game rules against the reviewed run ledger and exercise the
    stage executable with two synthetic cartridge identities. -/

private def manifest (bytes : ByteArray) : IO String := do
  let file ← Lemurs.Fixture.sha256 bytes
  let payload ← Lemurs.Fixture.sha256 (bytes.extract 16 bytes.size)
  return "{\"name\":\"fixture\",\"mapper\":0,\"file_sha256\":\"" ++ file ++
    "\",\"payload_sha256\":\"" ++ payload ++ "\"}"

open Lemurs.NES.Games.SMB1

/-- Check the same catalog that local full-game grading reads, without a ROM. -/
private def checkCatalog : IO Unit := do
  let some (.table _ playback) := (← FullGame.loadManifest).find? `replay
    | throw <| IO.userError "missing replay table"
  let some (.boolean _ true) := playback.find? `unique_inputs
    | throw <| IO.userError "digest-only replay requires unique_inputs = true"
  let catalog ← FullGame.loadCatalog
  for run in catalog.runs do
    if let some ref := run.replay then
      -- A digest must still select exactly one reviewed row after a submission.
      let _ ← IO.ofExcept (FullGame.lookup catalog ref.inputSha256)
  for metric in catalog.metrics do
    let best ← IO.ofExcept (FullGame.leader catalog metric.id)
    IO.println s!"{metric.id}: {best.id}, {best.frames} frames"

/-- Change a single field on the actual Any% rule and require the
    grader to identify the conflicting field before emulation. -/
private def checkRuleConflicts : IO Unit := do
  let some (.table _ categories) := (← FullGame.loadManifest).find? `categories
    | throw <| IO.userError "missing categories"
  let some (.table _ any) := categories.find? `any
    | throw <| IO.userError "missing categories.any"
  let reject := fun (key : Lean.Name) (value : Lake.Toml.Value) => do
    match FullGame.Metric.fromToml "any" (any.insert key value) with
    | .ok _ => throw <| IO.userError s!"accepted a conflicting {key}"
    | .error why =>
      unless why.contains key.toString do throw <| IO.userError s!"expected {key}, got {why}"
  reject `rule_version (.integer .missing 2)
  for (key, value) in [(`clock,"movie"), (`timing,"PAL"), (`score_unit,"ms"),
      (`direction,"max"), (`revision,"other"), (`grader,"stage")] do
    reject key (.string .missing value)

def main : IO Unit := do
  checkCatalog
  checkRuleConflicts
  let exe := (← IO.currentDir) / ".lake/build/bin/smb1-stage"
  IO.FS.withTempDir fun root => do
    let game := root / "Lemurs/NES/Games/SMB1"
    IO.FS.createDirAll game
    let first := ByteArray.mk (Array.replicate 40976 0)
    let second := first.set! 16 1
    IO.FS.writeBinFile (root / "image") first
    IO.FS.writeBinFile (root / "pads") ⟨#[0]⟩
    let expect := fun (message : String) => do
      let result ← IO.Process.output {
        cmd := exe.toString, args := #["image", "pads"], cwd := some root
      }
      unless result.exitCode == 1 && result.stdout.isEmpty && result.stderr.contains message do
        throw <| IO.userError s!"expected {message}, got exit {result.exitCode}: {result.stderr}"
    IO.FS.writeFile (game / "cartridge.json") (← manifest first)
    expect "missing Start"
    IO.FS.writeFile (game / "cartridge.json") (← manifest second)
    expect "SHA-256 mismatch"
    IO.FS.writeBinFile (root / "image") second
    expect "missing Start"
