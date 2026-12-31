import Lean.Data.Json
import Lemurs.Core.Fixture

namespace Lemurs.NES.Games.SMB1.ReplayIO

-- The Rust identifier reads this same game-owned file.
structure Revision where
  name : String
  mapper : Nat
  file_sha256 : String
  payload_sha256 : String
  deriving Lean.FromJson

def revision (text : String) : Except String Revision := do
  let manifest ← Lean.Json.parse text
  let r ← Lean.fromJson? (α := Revision) manifest
  unless r.mapper == 0 do throw "the World 1-1 replay needs a mapper 0 cartridge"
  for sha in [r.file_sha256, r.payload_sha256] do
    unless sha.length == 64 && sha.toList.all (fun c ↦ "0123456789abcdef".contains c) do
      throw "invalid SHA-256 in cartridge.json"
  return r

-- Both Lake entry points run at the workspace root. Read the game-owned
-- identity on every invocation, even if this imported module was cached.
private def manifestPath : System.FilePath := "Lemurs/NES/Games/SMB1/cartridge.json"

def loadImage (path : String) : IO (Revision × ByteArray) := do
  unless (← (System.FilePath.mk path).metadata).type == .file do
    throw <| IO.userError "expected a regular cartridge file"
  let manifest ← IO.FS.readFile manifestPath
  let id ← IO.ofExcept (revision manifest)
  let rom ← Lemurs.Fixture.load path id.name 40976 id.file_sha256
  -- The World image has a 16-byte iNES header and no trainer.
  Lemurs.Fixture.verify (rom.extract 16 rom.size) "PRG and CHR" id.payload_sha256
  return (id, rom)

/-- Give the first failing byte when local reference streams are available. -/
def compareRow (name : String) (actual expected : ByteArray) : Except String Unit := do
  if actual == expected then return
  unless actual.size == expected.size do throw s!"{name} length mismatch"
  for i in [:actual.size] do
    if actual[i]! != expected[i]! then
      let pos := if name == "RAM" then s!"${i.toUInt16.toBitVec.toHex}"
                 else s!"({i % 256}, {i / 256})"
      throw s!"{name} {pos} expected {expected[i]!}, got {actual[i]!}"

#guard (compareRow "RAM" ⟨#[0, 1]⟩ ⟨#[0, 1]⟩).isOk
#guard !(compareRow "RAM" ⟨#[0, 1]⟩ ⟨#[0, 2]⟩).isOk
#guard !(compareRow "pixel" ⟨#[0]⟩ ⟨#[0, 1]⟩).isOk

-- Lake prepends its own LLVM search paths. Keep the caller's other entries
-- so a Rust compiler built for another LLVM version finds its own libraries.
def cargoEnv : IO (Array (String × Option String)) := do
  let some root ← IO.getEnv "LEAN_SYSROOT" | return #[]
  let lib := System.FilePath.mk root / "lib"
  let mut env := #[]
  for key in ["DYLD_LIBRARY_PATH", "LD_LIBRARY_PATH"] do
    if let some raw ← IO.getEnv key then
      let rest := (System.SearchPath.parse raw).filter fun p ↦ p != lib && p != lib / "lean"
      env := env.push (key, if rest.isEmpty then none else some (System.SearchPath.toString rest))
  return env

end Lemurs.NES.Games.SMB1.ReplayIO
