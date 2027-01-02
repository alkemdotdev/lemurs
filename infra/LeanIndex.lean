import Lean.Server.References
import Lean.DeclarationRange

/-! Generate the website's source index with the same elaborated references as the Lean editor.
    From the repository root run
    `lake env lean --run infra/LeanIndex.lean > site/src/lib/lean-index.json`.
    The website build reads the checked-in index and the original Lean files directly. -/

open Lean Lean.Server System
namespace LeanIndex

private structure Decl where
  raw : String
  kind : String
  line : Nat
  stop : Nat
  first : Nat
  last : Nat

private structure Source where
  path : String
  data : Ilean
  decls : Array Decl

private def sources : IO (Array String) := do
  let files ← IO.Process.run { cmd := "git", args := #[
    "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--",
    "Lemurs.lean", "Lemurs/*.lean", "benchmarks/*.lean"] }
  let paths := (files.splitOn "\x00").toArray.filter (!·.isEmpty) |>.qsort
  unless paths.contains "Lemurs.lean" do throw <| IO.userError "missing Lemurs.lean"
  let modules := paths.map fun path => (path.dropEnd 5).toString.replace "/" "."
  let result ← IO.Process.output { cmd := "lake", args := #["--quiet", "--wfail", "build"] ++ modules }
  unless result.exitCode == 0 do throw <| IO.userError (result.stdout ++ result.stderr)
  return paths

-- The compiler already chose the binding and its position. Only the keyword
-- (notably def versus abbrev) needs to come from the spelling in the file.
private def keyword (text : FileMap) (binder : Lsp.Range) : Option String := do
  let first := text.lspPosToUtf8Pos ⟨binder.start.line, 0⟩
  let start := text.lspPosToUtf8Pos binder.start
  let stop := text.lspPosToUtf8Pos binder.end
  -- Lean uses the instance keyword as the binder for an unnamed instance.
  if String.Pos.Raw.extract text.source start stop == "instance" then return "instance"
  let before := (String.Pos.Raw.extract text.source first start).trimAsciiEnd.toString
  let word := (before.takeEndWhile Char.isAlpha).toString
  guard (["def", "abbrev", "theorem", "opaque", "structure", "inductive", "class",
    "instance", "axiom"].contains word)
  return word

-- An untyped constant such as `def limit := 4096` has a definition in the
-- .ilean file but no enclosed references, so its range may exist only in
-- the .olean file. Load each executable independently (they all define main).
-- Only the numeric end lines leave the lifetime of the imported environment.
private unsafe def missingEnds (mod : Name) (names : Array String) : IO (Array Nat) := do
  if names.isEmpty then return #[]
  withImportModules #[{module := mod}] {} fun env => do
    let act : CoreM (Array Nat) := names.mapM fun n => do
      let some r ← findDeclarationRangesCore? n.toName | throwError "missing range for {n}"
      return r.range.endPos.line
    return (← act.toIO {fileName := "", fileMap := default} {env}).1

private unsafe def readSource (path : String) : IO Source := do
  let data ← Ilean.load ((".lake/build/lib/lean" / FilePath.mk path).withExtension "ilean")
  let text := FileMap.ofString (← IO.FS.readFile path)
  let mut decls := #[]
  for (key, refs) in data.references do
    let .const _ raw := key | continue
    let some loc := refs.definition? | continue
    let some kind := keyword text loc.range | continue
    let stop := (data.decls.get? raw).map (·.rangeEndPosLine + 1) |>.getD 0
    let d : Decl := {
      raw, kind, stop, line := loc.startPosLine + 1
      first := loc.startPosCharacter, last := loc.endPosCharacter
    }
    decls := decls.push d
  let missing := (decls.filter (·.stop == 0)).map (·.raw)
  let ends ← missingEnds data.module missing
  decls := decls.map fun d => match missing.idxOf? d.raw with
    | some i => {d with stop := ends[i]!}
    | none => d
  return {path, data, decls := decls.qsort (·.line < ·.line)}

private abbrev Symbols := Std.HashMap (String × String) String

private def visible (raw : String) := (privateToUserName raw.toName).toString

private def names (files : Array Source) : IO Symbols := do
  let mut counts : Std.TreeMap String Nat := ∅
  for f in files do
    for d in f.decls do
      let n := visible d.raw
      counts := counts.insert n (counts.getD n 0 + 1)
  let mut result : Symbols := ∅
  let mut seen : Std.TreeSet String := ∅
  for f in files do
    let m := f.data.module.toString
    for d in f.decls do
      let n := visible d.raw
      -- Separate entry points and private helpers that share the same user name.
      let target := if counts.get! n == 1 then n else m ++ "." ++ n.toName.getString!
      if seen.contains target then throw <| IO.userError s!"duplicate identifier {target}"
      result := result.insert (m, d.raw) target
      seen := seen.insert target
  return result

attribute [local instance] lexOrd
private abbrev Links := Std.TreeMap (Nat × Nat × Nat) String

private def encode (file : Source) (symbols : Symbols) : IO String := do
  let m := file.data.module.toString
  let mut links : Links := ∅
  let mut uses : Std.TreeMap String (Std.TreeSet String) := ∅
  -- Exact UTF-16 columns match JavaScript's slice, including after a Lean arrow.
  for (ident, refs) in file.data.references do
    let .const owner raw := ident | continue
    let some target := symbols.get? (owner, raw) | continue
    for loc in refs.usages do
      if loc.startPosLine != loc.endPosLine || loc.startPosCharacter ≥ loc.endPosCharacter then continue
      let line := loc.startPosLine + 1
      links := links.insert (line, loc.startPosCharacter, loc.endPosCharacter) target
      if let some parent := file.decls.find? (fun d => d.line ≤ line && line ≤ d.stop) then
        if symbols.get! (m, parent.raw) != target then
          uses := uses.insert parent.raw ((uses.getD parent.raw ∅).insert target)
  let mut decls := #[]
  let mut stop := 0
  for d in file.decls do
    let name := symbols.get! (m, d.raw)
    if d.line ≤ stop || d.stop < d.line then throw <| IO.userError s!"bad range for {name}"
    stop := d.stop
    links := links.insert (d.line, d.first, d.last) name
    decls := decls.push <| Json.mkObj [
      ("name", toJson name), ("line", toJson d.line), ("end", toJson d.stop),
      ("kind", toJson d.kind), ("uses", toJson (uses.getD d.raw ∅).toList)]
  let mut tokens := #[]
  let mut last := (0, 0)
  for ((line, first, limit), target) in links do
    if line == last.1 && first < last.2 then continue
    last := (line, limit)
    tokens := tokens.push <| Json.arr #[toJson line, toJson first, toJson limit, toJson target]
  return (Json.mkObj [("path", toJson file.path),
    ("imports", toJson (file.data.directImports.map (·.module)).toList.eraseDups),
    ("declarations", Json.arr decls), ("links", Json.arr tokens)]).compress

end LeanIndex

open LeanIndex in
unsafe def main : IO Unit := do
  let files ← (← sources).mapM readSource
  let symbols ← names files
  let modules ← files.mapM (encode · symbols)
  IO.println ("{\"modules\":[\n" ++ String.intercalate ",\n" modules.toList ++ "\n]}")
