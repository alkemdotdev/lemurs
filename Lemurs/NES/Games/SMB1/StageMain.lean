import Lemurs.NES.Console
import Lemurs.NES.Games.SMB1.ReplayIO
import Lemurs.NES.Games.SMB1.Stage

namespace Lemurs.NES.Games.SMB1.Stage
open ReplayIO

private def area := 256 * 240

private def readRow (stream : IO.FS.Handle) : IO ByteArray := do
  let size := 2048 + area
  let mut row := ByteArray.emptyWithCapacity size
  while row.size < size do
    let bytes ← stream.read (size - row.size).toUSize
    if bytes.isEmpty then throw <| IO.userError "incomplete TetaNES frame"
    row := row ++ bytes
  return row

private structure Evidence where
  judge : Judge := {}
  firstDifference : Option String := none
  differentFrames : Nat := 0
  previousDifference : Option String := none

private def check (e : Evidence) (start : Nat) (rom row : ByteArray)
    (s : Console.State) : Except String Evidence := do
  let pixels := s.bus.ppu.pixels
  unless pixels.emphasis == ByteArray.mk (Array.replicate area 0) do
    throw "unexpected color emphasis"
  compareRow "RAM" s.bus.ram (row.extract 0 2048)
  let expected := row.extract 2048 row.size
  let card := hasCard rom pixels.framebuffer
  unless card == hasCard rom expected do throw "World 1-2 card detection disagrees"
  let judge ← e.judge.step start (observe s.bus.ram card)
  let difference := match compareRow "pixel" pixels.framebuffer expected with
    | .ok () => none
    | .error why => some why
  -- Require exact pictures from the frame before the RAM change through
  -- card confirmation. Keep earlier differences visible in the receipt.
  if let .transition changed := judge.progress then
    if changed == judge.frame then
      if let some why := e.previousDifference then throw s!"previous frame: {why}"
  if let some why := difference then
    match judge.progress with
    | .transition .. | .intermission .. | .confirm .. | .finished .. => throw why
    | _ => return {
        judge, previousDifference := difference
        firstDifference := e.firstDifference.orElse fun _ => some s!"frame {judge.frame}: {why}"
        differentFrames := e.differentFrames + 1
      }
  return {e with judge, previousDifference := none}

/-- A fresh TetaNES process sends RAM and pixels only. Lean drives its own
    machine from the verified image and the same immutable input bytes. -/
private def replay (rom pads : ByteArray) (start : Nat) : IO Evidence := do
  let mut s ← IO.ofExcept (Console.load rom)
  let env ← cargoEnv
  let child ← do
    let (input, child) ← (← IO.Process.spawn {
      cmd := "cargo", env
      args := #["run", "--quiet", "--release", "--locked", "-p", "lemurs-nes-smb1-reference",
        "--", "--stage"]
      stdin := .piped, stdout := .piped
    }).takeStdin
    input.write rom
    input.write pads
    input.flush
    pure child
  let mut evidence : Evidence := {}
  try
    for i in [:pads.size] do
      let row ← readRow child.stdout
      -- Drain the reference pipe after the confirmation without changing the grade.
      if let .finished .. := evidence.judge.progress then continue
      let label := s!"frame {i + 1}"
      s ← IO.ofExcept ((Console.runFrame s pads[i]! 0).mapError fun e => s!"{label}: {e}")
      evidence ← IO.ofExcept ((check evidence start rom row s).mapError fun e => s!"{label}: {e}")
    unless (← child.stdout.read 1).isEmpty do throw <| IO.userError "extra TetaNES output"
  catch e =>
    try child.kill catch _ => pure ()
    discard child.wait
    throw e
  unless (← child.wait) == 0 do throw <| IO.userError "TetaNES replay failed"
  return evidence

structure Receipt where
  game : String := "nes/smb1"
  game_sha256 : String
  category : String := "world-1-1/digital/first-world-1-2-card"
  version : Nat := 1
  profile : String := "Lean NES + TetaNES 1.0.0 / NTSC / zero RAM / mapper 0"
  clock : String := "power-on through completed picture, one-based"
  unit : String := "frames"
  objective : String := "minimize"
  input_sha256 : String
  input_frames : Nat
  start_button_frame : Nat
  transition_frame : Nat
  finish_frame : Nat
  confirmed_frame : Nat
  value : Nat
  earlier_picture_differences : Nat
  first_picture_difference : Option String
  deriving Lean.ToJson

def cli (args : List String) : IO UInt32 := do
  let [image, input] := args | do IO.eprintln "usage: smb1-stage IMAGE PADS"; return 2
  try
    let (id, rom) ← loadImage image
    unless (← (System.FilePath.mk input).metadata).type == .file do
      throw <| IO.userError "expected a regular controller file"
    let pads ← IO.FS.withFile input .read fun f => f.read (limit + 1).toUSize
    let start ← IO.ofExcept (startFrame pads)
    let evidence ← replay rom pads start
    let (changed, first) ← IO.ofExcept evidence.judge.result
    let receipt : Receipt := {
      game_sha256 := id.file_sha256
      input_sha256 := ← Lemurs.Fixture.sha256 pads
      input_frames := pads.size
      start_button_frame := start
      transition_frame := changed
      finish_frame := first
      confirmed_frame := first + 1
      value := first
      earlier_picture_differences := evidence.differentFrames
      first_picture_difference := evidence.firstDifference
    }
    IO.println (Lean.toJson receipt).compress
    return 0
  catch e =>
    match e with
    | .userError message => IO.eprintln message
    | _ => IO.eprintln "could not load local files or run the reference"
    return 1

end Lemurs.NES.Games.SMB1.Stage

def main := Lemurs.NES.Games.SMB1.Stage.cli
