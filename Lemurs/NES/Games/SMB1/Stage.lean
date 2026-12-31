import Std

/-! A local World 1-1 category. Every step is one completed NTSC picture from
    power-on. Only the fresh replay driver constructs observations for grading. -/
namespace Lemurs.NES.Games.SMB1.Stage

def limit := 4096

/-- Raw port-one bytes, including simultaneous directions. Port two is neutral. -/
def startFrame (pads : ByteArray) : Except String Nat := do
  unless pads.size > 0 && pads.size ≤ limit do
    throw s!"expected 1 to {limit} controller bytes"
  let mut start := none
  for i in [:pads.size] do
    let pad := pads[i]!
    if start.isNone then
      if pad == 8 then start := some (i + 1)
      else unless pad == 0 do throw s!"frame {i + 1}: expected neutral or Start alone"
    else unless pad &&& 0x0c == 0 do
      throw s!"frame {i + 1}: Start and Select forbidden after launch"
  let some frame := start | throw "missing Start"
  return frame

/-- Match the entire central WORLD 1-2 label, independent of the HUD and RAM.
    The verified image contains the font in CHR bank 1, bit plane 0. -/
def hasCard (rom pixels : ByteArray) : Bool := Id.run do
  if pixels.size != 256 * 240 || rom.size != 40976 then return false
  let tiles : Array Nat := #[32, 24, 27, 21, 13, 36, 1, 40, 2]
  for i in [:tiles.size] do
    for y in [:8] do
      let row := rom[16 + 32768 + 4096 + 16 * tiles[i]! + y]!
      for x in [:8] do
        let color := if row &&& (128 >>> x.toUInt8) == 0 then 15 else 48
        if pixels[(80 + y) * 256 + 88 + 8 * i + x]! != color then return false
  return true

structure Sample where
  mode : UInt8
  task : UInt8
  world : UInt8
  level : UInt8
  area : UInt8
  routine : UInt8
  lives : UInt8
  player : UInt8
  twoPlayer : UInt8
  card : Bool

def observe (ram : ByteArray) (card : Bool) : Sample :=
  ⟨ram[0x770]!, ram[0x772]!, ram[0x75f]!, ram[0x75c]!, ram[0x760]!,
   ram[0x00e]!, ram[0x75a]!, ram[0x753]!, ram[0x77a]!, card⟩

inductive Progress where
  | title (ready : Bool)
  | loading
  | playing
  | castle
  | transition (changed : Nat)
  | intermission (changed : Nat)
  | confirm (changed first : Nat)
  | finished (changed first : Nat)
  deriving BEq, Repr

structure Judge where
  frame : Nat := 0
  progress : Progress := .title false
  lives : UInt8 := 2

private def advance (j : Judge) (start : Nat) (s : Sample) : Except String Progress := do
  let frame := j.frame + 1
  if frame < start then
    unless s.mode == 0 && !s.card do throw "expected title before Start"
    return .title (s.task == 3)
  unless s.mode == 1 && s.world == 0 && s.player == 0 && s.twoPlayer == 0 do
    throw "expected single-player Mario in World 1"
  unless s.lives ≥ j.lives && s.routine != 6 && s.routine != 11 do
    throw "death or lost life"
  if frame == start then
    unless j.progress == .title true && s.task == 0 && s.level == 0 && s.area == 0 &&
        s.lives == 2 && !s.card do throw "Start did not launch a fresh World 1-1"
    return .loading
  if s.level == 0 && s.area == 0 then
    if s.card then throw "premature World 1-2 card"
    match j.progress with
    | .loading =>
      if s.routine == 5 then throw "castle before gameplay"
      return if s.task == 3 && s.routine == 8 then .playing else .loading
    | .playing => return if s.task == 3 && s.routine == 5 then .castle else .playing
    | .castle =>
      unless s.task == 3 && s.routine == 5 do throw "interrupted castle sequence"
      return .castle
    | _ => throw "unexpected return to World 1-1"
  unless s.level == 1 && s.area == 1 do throw "unexpected level or area"
  match j.progress with
  | .castle =>
    unless s.task == 0 && s.routine == 5 && !s.card do throw "ambiguous World 1-2 transition"
    return .transition frame
  | .transition changed | .intermission changed =>
    -- The game can linger in either phase, but cannot return to loading or
    -- enter the next level before presenting its first intermission card.
    if j.progress == .transition changed && s.task == 0 && s.routine == 5 && !s.card then
      return .transition changed
    unless s.task == 1 && s.routine == 0 do throw "interrupted World 1-2 intermission"
    return if s.card then .confirm changed frame else .intermission changed
  | .confirm changed first =>
    unless s.card && s.task == 1 && s.routine == 0 do throw "World 1-2 card disappeared"
    return .finished changed first
  | _ => throw "World 1-2 without World 1-1 castle sequence"

/-- Absorb the first confirmed finish. Missing evidence never supplies a time. -/
def Judge.step (j : Judge) (start : Nat) (s : Sample) : Except String Judge := do
  if let .finished .. := j.progress then return j
  let progress ← advance j start s
  return ⟨j.frame + 1, progress, if j.frame + 1 < start then j.lives else s.lives⟩

def Judge.result (j : Judge) : Except String (Nat × Nat) :=
  match j.progress with
  | .finished changed first => .ok (changed, first)
  | .confirm .. => .error "recording ended before card confirmation"
  | .transition .. | .intermission .. => .error "recording ended before the World 1-2 card"
  | _ => .error "recording ended before the World 1-2 transition"

end Lemurs.NES.Games.SMB1.Stage
