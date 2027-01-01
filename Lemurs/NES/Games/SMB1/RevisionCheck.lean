import Lemurs.NES.Games.SMB1.FullGame

/-! Exercise one already-built stage executable against two synthetic
    identities. Only the manifest changes between the first two calls. -/

private def manifest (bytes : ByteArray) : IO String := do
  let file ← Lemurs.Fixture.sha256 bytes
  let payload ← Lemurs.Fixture.sha256 (bytes.extract 16 bytes.size)
  return "{\"name\":\"fixture\",\"mapper\":0,\"file_sha256\":\"" ++ file ++
    "\",\"payload_sha256\":\"" ++ payload ++ "\"}"

open Lemurs.NES.Games.SMB1

/-- Check the same catalog that local full-game grading reads, without a ROM. -/
private def checkCatalog : IO Unit := do
  let source ← IO.FS.readFile "Lemurs/NES/Games/SMB1/runs.json"
  let json ← IO.ofExcept (Lean.Json.parse source)
  let catalog ← IO.ofExcept (Lean.fromJson? (α := FullGame.Catalog) json)
  for metric in catalog.metrics do
    let best ← IO.ofExcept (FullGame.leader catalog metric.id)
    IO.println s!"{metric.id}: {best.id}, {best.frames} frames"

def main : IO Unit := do
  checkCatalog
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
