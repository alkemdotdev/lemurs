import Lemurs.Core.Fixture
import Lean.CoreM
import Lean.Util.CollectAxioms
import Lean.Util.Sorry

/-! Run from the repository root after building the model and CPU imports.
Only the temporary module contains commercial cartridge data. -/
open Lean System

private def game : FilePath := "Lemurs/NES/Games/KungFu"

private structure Cartridge where
  mapper : Nat
  file_sha256 : String
  payload_sha256 : String
  deriving FromJson

private def loadCartridge (image : FilePath) : IO ByteArray := do
  let json ← IO.FS.readFile (game / "cartridge.json")
  let id ← IO.ofExcept <| (Json.parse json).bind (fromJson? (α := Cartridge))
  unless id.mapper == 0 do throw <| IO.userError "expected mapper 0"
  let rom ← Lemurs.Fixture.load image "Kung Fu (USA)" 40976 id.file_sha256
  let payload := rom.extract 16 rom.size
  Lemurs.Fixture.verify payload "PRG and CHR" id.payload_sha256
  return payload

/-- Keep the caller's filename out of filesystem diagnostics. -/
private def cartridgeFailure (err : IO.Error) : String :=
  match err with
  | .userError msg =>
    if msg.startsWith "expected 40976" then "expected a 40,976-byte Kung Fu (USA) image"
    else if msg.startsWith "Kung Fu (USA) SHA-256" then "Kung Fu (USA) file SHA-256 mismatch"
    else if msg.startsWith "PRG and CHR SHA-256" then "PRG and CHR SHA-256 mismatch"
    else "check cartridge.json, mapper 0 and shasum"
  | _ => "cannot read cartridge.json or the Kung Fu (USA) image"

/-- NROM-256 maps the first 32 KiB of the payload at $8000. Keep each
replacement on its original line for diagnostics against the template. -/
private def specialize (payload : ByteArray) (template : String) : Except String String := do
  let mut source := template
  for (name, start, stop) in [("WALK", 0xa6d1, 0xa6e3), ("SIDE", 0xba0f, 0xba36),
      ("GAP", 0xb9da, 0xba09), ("GATE", 0xa696, 0xa6d1), ("LIMITS", 0x9ba7, 0x9bae),
      ("STAIRS", 0xa6f6, 0xa708), ("EDGES", 0x9b7a, 0x9b7d), ("PROBE", 0xa7e9, 0xa7f5),
      ("D_DISPATCH", 0x87b5, 0x87e0), ("D_POLL", 0x9019, 0x9023), ("D_FRESH", 0xa587, 0xa590),
      ("P_LOOP", 0xa6e3, 0xa6f6), ("P_BODY", 0xa797, 0xa826), ("P_TABLE", 0x9b6e, 0x9b80)] do
    let marker := "REPLACE_" ++ name
    unless source.contains marker do throw s!"missing {marker} in Proof.lean.inc"
    let bytes := payload.extract (start - 0x8000) (stop - 0x8000)
    source := source.replace marker (toString bytes.data.toList)
  if source.contains "REPLACE_" then throw "unrecognized placeholder in Proof.lean.inc"
  return source

/-- Restrict diagnostics to known strings. Goals, filenames and error messages
can all contain private data. -/
private def checkCompiler (result : IO.Process.Output) (lines : Array (String × Nat)) :
    Except String Unit := do
  for line in result.stdout.splitOn "\n" do
    if line.isEmpty then continue
    let .ok json := Json.parse line | throw "unexpected Lean output"
    let .ok (pos : Position) := json.getObjValAs? Position "pos" | throw "missing Lean position"
    let msg := (json.getObjValAs? String "data").toOption.getD ""
    let labels := ["declaration uses `sorry`", "type mismatch", "unsolved goals",
      "unexpected token", "unknown identifier", "unknown module", "object file",
      "kernel", "maximum recursion depth", "timeout", "tactic", "unused"]
    let reason := (labels.find? (msg.toLower.contains ·)).getD "Lean diagnostic"
    let (file, first) := (lines.find? (fun p => p.2 ≤ pos.line)).getD ("Proof", 1)
    throw s!"{file}.lean.inc:{pos.line + 1 - first}:{pos.column}: {reason}"
  unless result.exitCode == 0 && result.stderr.isEmpty do
    throw s!"Lean compilation failed (status {result.exitCode})"

private def audit (required : List Name) : CoreM (Except String Nat) := do
  let env ← getEnv
  let some idx := env.getModuleIdx? `KungFuLocal | return .error "proof module missing"
  let mut checked := 0
  let mut missing := required
  for c in env.header.moduleData[idx.toNat]!.constants do
    if env.getModuleIdxFor? c.name != some idx then return .error "duplicate declaration"
    if c.isAxiom then return .error "unexpected axiom in proof module"
    if c.type.hasSorry || (c.value? (allowOpaque := true)).any Expr.hasSorry then
      return .error "proof module contains sorryAx"
    unless c.isTheorem do continue
    checked := checked + 1
    missing := missing.erase c.name
    for ax in ← collectAxioms c.name do
      unless [`propext, `Quot.sound, `Classical.choice].contains ax do
        return .error "theorem depends on an unexpected axiom"
  if let name :: _ := missing then return .error s!"missing theorem {name}"
  return .ok checked

/-- As in infra/ProofAudit.lean, import private declarations without running
initializers. Only the audit result escapes the imported environment. -/
private unsafe def verify (dir : FilePath) (source : String) (required : List Name)
    (lines : Array (String × Nat)) :
    IO (Except String Nat) := do
  let file := dir / "KungFuLocal.lean"
  IO.FS.writeFile file source
  let result ← IO.Process.output { cmd := "lean", args := #["--json", s!"--root={dir}",
    "-o", (file.withExtension "olean").toString, file.toString] }
  if let .error msg := checkCompiler result lines then return .error msg
  searchPathRef.modify (dir :: ·)
  let checked ← withImportModules #[{module := `KungFuLocal}] {} fun env => do
    let (n, _) ← (audit required).toIO {fileName := "", fileMap := default} {env}
    return n
  if let .error _ := checked then return checked
  let path := SearchPath.toString (← searchPathRef.get)
  let replay ← IO.Process.output {
    cmd := "leanchecker", args := #["--fresh", "KungFuLocal"], env := #[("LEAN_PATH", some path)] }
  unless replay.exitCode == 0 do return .error "fresh kernel replay failed"
  return checked

unsafe def main (args : List String) : IO UInt32 := do
  let fail := fun (msg : String) => do IO.eprintln msg; pure (1 : UInt32)
  let [image] := args | return ← fail "expected one argument, the Kung Fu (USA) iNES file"
  let payload ← try loadCartridge image catch err => return ← fail (cartridgeFailure err)
  let mut parts := #[]
  for name in ["Proof", "Dispatch", "Pixel"] do
    let text ← try IO.FS.readFile (game / "Decomp" / (name ++ ".lean.inc")) catch _ =>
      return ← fail s!"cannot read {name}.lean.inc from the repository root"
    parts := parts.push text
  let close := "end Lemurs.NES.Games.KungFu.Decomp"
  let [body, tail] := parts[0]!.splitOn close | return ← fail "missing proof namespace"
  let next := body ++ parts[1]! ++ "\n"
  let template := next ++ parts[2]! ++ "\n" ++ close ++ tail
  let lines := #[("Pixel", (next.splitOn "\n").length), ("Dispatch", (body.splitOn "\n").length)]
  let source ← match specialize payload template with
    | .error msg => return ← fail msg
    | .ok source => pure source
  let names := [`distance_exact, `side_exact, `walk_exact, `gate_cached, `gate_exact, `request_exact,
    `probe_exact, `stairs_exact, `exit_join, `Dispatch.save_exact, `Dispatch.compare_exact,
    `Dispatch.dispatch_exact, `Dispatch.poll_exact, `Dispatch.attack_exact, `Dispatch.fresh_exact,
    `Pixel.world_exact, `Pixel.pixel_exact, `Pixel.loop_exact, `Pixel.camera_exact,
    `Pixel.walk_to_stairs]
  let required := names.map (`Lemurs.NES.Games.KungFu.Decomp ++ ·)
  let result ← try IO.FS.withTempDir fun dir => verify dir source required lines catch _ =>
    return ← fail "private proof check failed, check the Lean toolchain, imports and temporary directory"
  let count ← match result with
    | .error msg => return ← fail msg
    | .ok count => pure count
  IO.println s!"Kung Fu (USA) file and payload verified. Audited {count} theorem declarations."
  IO.println "Lean's kernel replayed the proofs and their imports from an empty environment."
  IO.println s!"Required theorems: {names}"
  return 0
