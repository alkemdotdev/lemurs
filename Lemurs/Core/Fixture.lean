import Std

namespace Lemurs.Fixture

/-- Hash an in-memory stream, including any header or line endings. -/
def sha256 (bytes : ByteArray) : IO String := do
  let child ← do
    let (input, child) ← (← IO.Process.spawn {
      cmd := "shasum", args := #["-a", "256"], stdin := .piped, stdout := .piped
    }).takeStdin
    input.write bytes
    input.flush
    pure child
  let output ← child.stdout.readToEnd
  unless (← child.wait) == 0 do
    throw <| IO.userError "shasum failed"
  let digest := (output.take 64).toString
  unless digest.length == 64 && digest.toList.all (fun c => "0123456789abcdef".contains c)
      && output.trimAscii == s!"{digest}  -" do
    throw <| IO.userError "invalid shasum output"
  return digest

def verify (bytes : ByteArray) (name sha : String) : IO Unit := do
  unless (← sha256 bytes) == sha do
    throw <| IO.userError s!"{name} SHA-256 mismatch, expected {sha}"

/-- Hash the same bounded buffer that the checker consumes, including header or line endings. -/
def load (path : System.FilePath) (name : String) (size : Nat) (sha : String) :
    IO ByteArray := do
  let bytes ← IO.FS.withFile path .read fun file => file.read (size + 1).toUSize
  unless bytes.size == size do
    throw <| IO.userError s!"expected {size} bytes for {name}"
  verify bytes name sha
  return bytes

end Lemurs.Fixture
