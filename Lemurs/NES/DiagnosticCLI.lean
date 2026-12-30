import Lemurs.Core.Fixture

/-! Manifest validation, bounded image loading and reporting for NES diagnostics. -/
namespace Lemurs.NES.DiagnosticCLI

private def validName (name : String) : Bool :=
  name.endsWith ".nes" && (name.splitOn "/").all fun part ↦
    !part.isEmpty && part != "." && part != ".." &&
      part.toList.all fun c ↦ c.isAlphanum || "-_.".contains c

def parseManifest (source : String) : Option (List (String × String)) := do
  let mut cases := []
  for line in source.lines do
    let [sha, name] := line.toString.splitOn "  " | none
    guard (sha.length == 64 && sha.toList.all fun c ↦ "0123456789abcdef".contains c)
    guard (validName name && !(cases.any fun entry ↦ entry.1 == name))
    cases := (name, sha) :: cases
  return cases

#guard !validName "../test.nes" && !validName "/test.nes" && !validName "a//test.nes"

private def load (path : System.FilePath) (sha : String) : IO ByteArray := do
  let info ← path.metadata
  unless info.type == .file && info.byteSize ≤ 49168 do
    throw <| IO.userError "expected a regular diagnostic file of at most 49168 bytes"
  Lemurs.Fixture.load path "diagnostic" info.byteSize.toNat sha

def cli (command filename : String) (cases : List (String × String))
    (run : String → ByteArray → Nat → IO String)
    (args : List String) : IO UInt32 := do
  let root :: name :: rest := args | do
    IO.eprintln s!"usage: {command} ROOT exact/relative/path.nes [maxFrames]"
    return 2
  let some sha := cases.lookup name | do
    IO.eprintln s!"expected one exact path from {filename}"
    return 2
  let budget := match rest with
    | [] => some 3600
    | [limit] => limit.toNat?
    | _ => none
  let limit := budget.getD 0
  if limit == 0 then
    IO.eprintln "expected one positive frame limit"
    return 2
  try
    let image ← load (System.FilePath.mk root / name) sha
    let result ← run name image limit
    IO.println s!"PASS {name} {result}"
    return 0
  catch e =>
    let reason := match e with
      | .userError msg => msg
      | _ => "failed to read or hash diagnostic"
    IO.println s!"FAIL {name} {reason}"
    return 1

end Lemurs.NES.DiagnosticCLI
