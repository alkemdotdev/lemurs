import Std

namespace Lemurs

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

end Lemurs
