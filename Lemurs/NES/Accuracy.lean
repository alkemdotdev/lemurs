import Lemurs.NES.Console
import Lemurs.Core.Fixture

/-! Check the run-all result on a local AccuracyCoin cartridge.
    The hardware model never sees fixture metadata. The pinned revision alone
    defines the menu controls, result addresses and number of scored tests.
    https://github.com/100thCoin/AccuracyCoin/tree/725a87f04f9162a46c665d032056f3b1858281cb -/
namespace Lemurs.NES.Accuracy

private def imageSHA := "f85ef400ac80ef827934bdb700040edf3185fa2f2f0f3333e719293dcfc57c0f"
private def expected := 147

-- These three bytes inside the results area have no scored entry.
private def slots := (List.range 150).map (· + 0x403) |>.filter fun a =>
  a != 0x418 && a != 0x421 && a != 0x464

#guard slots.length == expected && slots.Nodup && slots.contains 0x47f

private structure Result where
  passes : Nat := 0
  skipped : Nat := 0
  failures : Array String := #[]
  deriving BEq, Inhabited

private def tally (ram : ByteArray) : Except String Result := do
  let mut r : Result := {}
  for a in slots do
    let code := ram[a]!
    if code == 0xff then
      r := { r with skipped := r.skipped + 1 }
    else if code &&& 3 == 1 then
      r := { r with passes := r.passes + 1 }
    else if code &&& 3 == 2 then
      let failure := s!"${a.toUInt16.toBitVec.toHex} error {code >>> 2}"
      r := { r with failures := r.failures.push failure }
    else throw s!"missing or invalid result at ${a.toUInt16.toBitVec.toHex}"
  unless ram[0x38]!.toNat == r.passes && ram[0x3f]!.toNat == r.skipped do
    throw "per-test results disagree with the on-screen totals"
  return r

private def clean (r : Result) : Bool :=
  r.passes == expected && r.skipped == 0 && r.failures.isEmpty

private def synthetic : ByteArray :=
  let ram := ByteArray.mk (Array.replicate 2048 0)
  let ram := slots.foldl (fun b i => b.set! i 1) ram
  ((ram.set! 0x38 expected.toUInt8).set! 0x37 expected.toUInt8).set! 0x47f 5

#guard (tally synthetic).toOption.any clean
#guard !(tally (synthetic.set! 0x403 0)).isOk
#guard !(tally (synthetic.set! 0x403 6)).isOk
#guard
  let r := (tally ((synthetic.set! 0x403 6).set! 0x38 146)).toOption
  r.any fun v => v.failures == #["$0403 error 1"] && !clean v
#guard
  let r := (tally (((synthetic.set! 0x403 0xff).set! 0x38 146).set! 0x3f 1)).toOption
  r.any fun v => v.skipped == 1 && !clean v

-- Wait for a real run, then two consecutive frames of the completed results table.
private def run (image : ByteArray) (limit : Nat) : Except String (Nat × Result) := do
  let mut machine ← Console.load image
  let mut running := false
  let mut previous := none
  for frame in [1:limit+1] do
    let start : UInt8 := if frame == 58 || frame == 59 then 8 else 0
    machine ← Console.runFrame machine start 0
    let ram := machine.bus.ram
    if frame >= 58 && ram[0x35]! == 1 then running := true
    if running && ram[0x35]! == 0 && ram[0x37]!.toNat == expected then
      let table := ram.extract 0x403 0x499
      if previous == some table then return (frame, ← tally ram)
      previous := some table
    else previous := none
  throw s!"timeout after {limit} frames"

def cli (args : List String) : IO UInt32 := do
  let path :: tail := args | do
    IO.eprintln "usage: nes-accuracy IMAGE [maxFrames]"
    return 2
  let budget := match tail with
    | [] => some 8000
    | [arg] => arg.toNat?
    | _ => none
  unless budget.getD 0 > 0 do
    IO.eprintln "expected a positive frame limit"
    return 2
  try
    unless (← (System.FilePath.mk path).metadata).type == .file do
      throw <| IO.userError "expected a regular diagnostic file"
    let image ← Lemurs.Fixture.load path "AccuracyCoin" 40976 imageSHA
    let (frame, r) ← IO.ofExcept (run image (budget.getD 0))
    for error in r.failures do IO.println error
    IO.println s!"{frame}f, {r.passes} passed, {r.failures.size} failed, {r.skipped} skipped"
    return if clean r then 0 else 1
  catch e =>
    match e with
    | .userError msg => IO.eprintln msg
    | _ => IO.eprintln "failed to read or verify the local diagnostic"
    return 1

end Lemurs.NES.Accuracy

def main := Lemurs.NES.Accuracy.cli
