import Lemurs.Core.Fixture
import Lemurs.Hardware.MOS6502.Step

/-! Run Klaus Dormann's NMOS 6502 functional test. See Functional.md for the pinned listing. -/
namespace Lemurs.Hardware.MOS6502.Functional

private def digest := "fa12bfc761e6f9057e4cc01a665a7b800ff01ae91f598af1e39a1201d01953fd"

private def revision := "7954e2dbb49c469ea286070bf46cdd71aeb29e4b"
private def filename := "6502_functional_test.bin"
private def imageSize := 65536

private def loadImage (path : System.FilePath) : IO ByteArray := do
  unless (← path.metadata).type == .file do
    throw <| IO.userError "expected a regular file"
  Lemurs.Fixture.load path "6502 functional test" imageSize digest

/-- Only an explicit --fetch may contact upstream. Never replace an existing cache entry. -/
private def fetchImage : IO ByteArray := do
  let dir := System.FilePath.mk ".local" / "functional" / digest
  let cached := dir / filename
  if ← cached.pathExists then return ← loadImage cached
  let base := "https://raw.githubusercontent.com/Klaus2m5/6502_65C02_functional_tests"
  IO.FS.createDirAll dir
  -- Keep temporary and final paths on one filesystem so publication is atomic.
  let tmp := dir / s!".download-{← IO.rand 0 (2^64 - 1)}"
  IO.FS.createDir tmp
  try
    let file := tmp / filename
    let curl ← IO.Process.spawn {
      cmd := "curl"
      args := #["--disable", "--fail", "--silent", "--show-error", "--retry", "3",
                "--max-time", "60", "--max-filesize", toString imageSize, "--output",
                file.toString, s!"{base}/{revision}/bin_files/{filename}"] }
    unless (← curl.wait) == 0 do
      throw <| IO.userError "could not download the pinned 6502 functional test"
    let bytes ← loadImage file
    try
      IO.FS.hardLink file cached
    catch e =>
      -- Another process may have completed the same download first.
      if ← cached.pathExists then return ← loadImage cached
      throw e
    return bytes
  finally
    IO.FS.removeDirAll tmp

private def ram : Bus ByteArray where
  read bytes addr := (bytes[addr.toNat]!, bytes)
  write bytes addr value := bytes.set! addr.toNat value

private def run (image : ByteArray) (limit : Nat) : Except String Nat := do
  let mut m : Machine ByteArray := {
    cpu := { pc := 0x0400, sp := 0xfd, p := 0x24, a := 0, x := 0, y := 0 }
    bus := image
  }
  for i in [:limit] do
    let pc := m.cpu.pc
    m := step .nmos ram m
    if m.jammed then
      throw s!"CPU jammed at ${pc.toBitVec.toHex} on instruction {i + 1}"
    if m.cpu.pc == pc then
      if pc != 0x3469 then
        throw s!"failure loop at ${pc.toBitVec.toHex} after {i + 1} instructions"
      unless m.bus[0x0200]! == 0xf0 do
        throw "success loop reached without the completion marker at $0200"
      return i + 1
  throw s!"timeout after {limit} instructions at ${m.cpu.pc.toBitVec.toHex}"

/-- Minimal programs exercise the stopping rules without the external image. -/
private def checkStops : Bool := Id.run do
  let bytes := ByteArray.mk (Array.replicate 65536 0)
  let jump := fun (b : ByteArray) (pc dest : Nat) =>
    ((b.set! pc 0x4c).set! (pc + 1) dest.toUInt8).set! (pc + 2) (dest / 256).toUInt8
  let loop := jump (jump bytes 0x0400 0x3469) 0x3469 0x3469
  let marked := loop.set! 0x0200 0xf0
  let rejects := fun (r : Except String Nat) (reason : String) => match r with
    | .error msg => msg.startsWith reason
    | .ok _ => false
  return (run marked 2).toOption == some 2 &&
    rejects (run marked 1) "timeout" &&
    rejects (run loop 2) "success loop reached without" &&
    rejects (run (jump marked 0x0400 0x0400) 2) "failure loop" &&
    rejects (run (marked.set! 0x0400 0x02) 2) "CPU jammed"

#guard checkStops

def cli (args : List String) : IO UInt32 := do
  try
    let image ← match args with
      | ["--fetch"] => fetchImage
      | [path] => loadImage path
      | _ => do
        IO.eprintln "usage: mos6502-functional (--fetch | IMAGE)"
        return 2
    let count ← IO.ofExcept (run image 40_000_000)
    IO.println s!"NMOS 6502 passed at $3469 after {count} instructions (SHA-256 {digest})"
    return 0
  catch e =>
    match e with
    | .userError msg => IO.eprintln msg
    | _ => IO.eprintln "could not read, cache or verify the test image"
    return 1

end Lemurs.Hardware.MOS6502.Functional

def main := Lemurs.Hardware.MOS6502.Functional.cli
