import Std

namespace Lemurs.Fixture

/-- Check an in-memory stream, including any header or line endings. -/
def verify (bytes : ByteArray) (name sha : String) : IO Unit := do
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
  unless output.trimAscii == s!"{sha}  -" do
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
