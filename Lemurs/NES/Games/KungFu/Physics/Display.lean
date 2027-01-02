import Lemurs.NES.Games.KungFu.Physics.Jump

/-! The enemy health bar in ordinary one-player fights. The input is the health byte
at drawing time and the fate of the queued tile write. See Decomp/Display.md. -/
namespace Lemurs.NES.Games.KungFu.Physics.Display

/-- Full background tiles, plus the screen X of an 8 px sprite behind them. -/
structure Bar where
  tiles : Nat
  capX : Nat
  deriving DecidableEq, Repr

/-- The bar occupies screen columns 64 through 111. Count a covered column once. -/
def gold (b : Bar) (column : Nat) : Bool :=
  decide (column < 8 * b.tiles ∨ (b.capX ≤ 64 + column ∧ 64 + column < b.capX + 8))

def columns (b : Bar) : Nat := (List.range 48).countP (gold b)

/-- $C804–$C88B with $0388 clear and $6C different from 2.
Zero reaches the one-pixel adjustment. A negative byte skips it. -/
def draw (health : Nat) : Bar :=
  if health ≥ 128 then ⟨0, 56⟩
  else ⟨health / 8, 56 + health + if health = 0 ∨ 8 ≤ health then 1 else 0⟩

/-- On a fresh redraw each complete group of eight adds a tile. The sprite
fills the remainder plus one column, clipped at the end of the bar. -/
theorem fresh (health : Nat) (lo : 8 ≤ health) (hi : health ≤ 48) (i : Fin 48) :
    gold (draw health) i.val = true ↔ i.val < min 48 (health + 1) := by
  simp only [draw, show ¬ health ≥ 128 by omega, if_false, lo, or_true, if_true,
    gold, decide_eq_true_eq]
  omega

inductive Update where
  | hold     -- No bar prepared.
  | capOnly  -- Sprite DMA still runs when the tile job loses its turn.
  | both
  deriving DecidableEq, Repr

/-- The job prepared on row f affects picture f + 1. -/
def next (previous : Bar) (health : Nat) : Update → Bar
  | .hold => previous
  | .capOnly => { previous with capX := (draw health).capX }
  | .both => draw health

theorem stale (previous : Bar) (health : Nat) (ko : 128 ≤ health) (i : Fin 48) :
    (gold (next previous health .capOnly) i.val = true ↔ i.val < 8 * previous.tiles) ∧
    gold (next previous health .both) i.val = false := by
  simp [next, draw, ko, gold]
  omega

/-- Picture widths after successive jobs, assuming the same health byte throughout. -/
def widths (bar : Bar) (health : Nat) : List Update → List Nat
  | [] => []
  | update :: rest =>
    let b := next bar health update
    columns b :: widths b health rest

/-- Rows 12,961–12,965. The two palette jobs displace bar writes.
The counterfactual sends the first write through. -/
theorem mrX :
    columns (draw 24) = 25 ∧
    widths (draw 24) 255 [.capOnly, .hold, .capOnly, .hold, .both] = [24, 24, 24, 24, 0] ∧
    widths (draw 24) 255 [.both] = [0] ∧
    columns (draw 0) = 1 ∧ columns (draw 7) = 7 := by decide

private abbrev Row := Nat → Nat

private def expect (frame : Nat) (field : String) (expected actual : Nat) : IO Unit := do
  unless expected == actual do
    throw <| IO.userError s!"frame {frame}, {field}: expected {expected}, saw {actual}"

/-- The US pointer tables map several selectors to the same RAM list. -/
private def selectsRAM (key : Nat) : Bool :=
  key ≤ 4 || key == 23 || key == 28 || key == 30 || key == 36

/-- Check the staged bar even if a ROM job wins or a previous command ends
the list early. The two observed bar layouts end in the same nine bytes. -/
private def prepared (frame : Nat) (r : Row) (bar : Bar) : IO Update := do
  let size := r 0x300
  unless size == 33 || size == 51 do
    throw <| IO.userError s!"frame {frame}, expected a 33 or 51 byte bar list, saw {size} bytes"
  let start := 0x301 + size - 9
  expect frame "enemy bar address high" 0x20 (r start)
  expect frame "enemy bar address low" 0xe8 (r (start+1))
  expect frame "enemy bar length" 6 (r (start+2))
  for i in [0:6] do
    expect frame s!"enemy tile {i}" (if i < bar.tiles then 0xfd else 0xfc) (r (start+3+i))
  expect frame "list end" 0 (r (start+9))
  -- Follow the command boundaries, stopping at the first zero address high byte.
  let mut pos := 0x301
  while pos < start && r pos != 0 do
    let control := r (pos+2)
    let count := if control % 64 == 0 then 64 else control % 64
    pos := pos + 3 + if control &&& 64 != 0 then 1 else count
  if pos > start then throw <| IO.userError s!"frame {frame}, command overlaps the bar at {start}"
  return if selectsRAM (r 0x52) && pos == start then .both else .capOnly

/-- Input rows and post-frame RAM follow Physics/Check.lean. A new floor's initial
tiles are unknown until the first successful upload. The optional observer gets the
one-based picture number and both predicted layers. -/
def checkPictures (pads ram : ByteArray) (observe : Nat → Bar → IO Unit) : IO String := do
  unless pads.size > 1 && ram.size == 2048 * pads.size do
    throw <| IO.userError "expected a controller byte and 2,048 RAM bytes per frame"
  let row (frame : Nat) : Row := fun addr => ram[(frame-1)*2048 + addr]!.toNat
  let mut prior := none
  let mut submitted := 0
  let mut displaced := 0
  let mut pictures := 0
  let mut empty := #[]
  let mut waiting := false
  for frame in [2:pads.size] do
    let r := row frame
    if r 0x50 != 1 || r 0x51 != 2 then
      prior := none
      continue
    let p := row (frame - 1)
    let hp := r 0x4a5
    unless (hp ≤ 48 || hp ≥ 128) && r 0x388 == 0 && r 0x6c == 1 && r 0x368 == 0 do
      throw <| IO.userError s!"frame {frame}, outside the ordinary bar model, health {hp}"
    expect frame "sprite zero Y" 64 (r 0x200)
    expect frame "sprite zero pattern" 255 (r 0x201)
    expect frame "sprite zero priority" 32 (r 0x202)
    expect frame "sprite zero X" 2 (r 0x203)
    expect frame "PPUMASK shadow" 0x1a (r 0x11)
    let free := Jump.dispatch (p 0x36f).toUInt8 (p 0x36e).toUInt8
      (p 0x69).toUInt8 (p 0x68).toUInt8 (p 0x38f).toUInt8
    let update ← if free && r 0x70 == 0 then prepared frame r (draw hp) else do
      unless r 0x300 == 7 || r 0x300 == 25 do
        throw <| IO.userError s!"frame {frame}, unexpected list of {r 0x300} bytes on hold"
      pure Update.hold
    if update == .both then submitted := submitted + 1
    if update == .capOnly then displaced := displaced + 1
    if hp ≥ 128 && p 0x4a5 < 128 then waiting := true
    if prior.isNone && update != .both then continue
    let bar := next (prior.getD (draw hp)) hp update
    expect frame "enemy cap Y" 55 (r 0x204)
    expect frame "enemy cap pattern" 0xfd (r 0x205)
    expect frame "enemy cap priority" 32 (r 0x206)
    expect frame "enemy cap X" bar.capX (r 0x207)
    if waiting && columns bar == 0 then
      empty := empty.push (frame + 1)
      waiting := false
    observe (frame + 1) bar
    prior := some bar
    pictures := pictures + 1
  unless empty.size == 5 do
    throw <| IO.userError s!"expected five empty bars after knockouts, predicted {empty}"
  return s!"{submitted} enemy bar uploads, {displaced} sprite-only updates, " ++
    s!"{pictures} predicted pictures, first empty after each KO {empty}"

def checkTrace (pads ram : ByteArray) : IO String :=
  checkPictures pads ram (fun _ _ => pure ())

/-- Check the complete enemy bar against a private, native RGBA capture starting
at movie row 1. Colors refer to the Pixellate palette used by film/capture.ts. -/
def checkPixels (pads ram : ByteArray) (path : System.FilePath) : IO String := do
  let predictions ← IO.mkRef (Array.replicate pads.size (none : Option Bar))
  let report ← checkPictures pads ram fun frame bar =>
    predictions.modify fun ps => ps.set! (frame - 1) (some bar)
  let expected ← predictions.get
  let mut noSprite := 0
  let mut immediate := 0
  let mut checked := 0
  let file ← IO.FS.Handle.mk path .read
  let bytes := 256 * 240 * 4
  for i in [0:pads.size] do
    let picture ← file.read bytes
    expect (i+1) "RGBA picture bytes" bytes.toNat picture.size
    let some bar := expected[i]! | continue
    let mut line := ByteArray.empty
    for x in [0:48] do
      let rgba : Array UInt8 := if gold bar x then #[237, 152, 31, 255] else #[140, 137, 255, 255]
      line := line ++ ByteArray.mk rgba
    for y in [56:64] do
      let offset := (256 * y + 64) * 4
      let actual := picture.extract offset (offset + line.size)
      if actual != line then
        for j in [0:line.size] do
          expect (i+1) s!"x = {64+j/4} px, y = {y} px, RGBA channel {j%4}"
            line[j]!.toNat actual[j]!.toNat
    let wrong := draw ram[(i-1)*2048 + 0x4a5]!.toNat
    let differs := fun b => (List.range 48).any fun x => gold b x != gold bar x
    if differs {bar with capX := 56} then noSprite := noSprite + 1
    if differs wrong then immediate := immediate + 1
    checked := checked + 1
  expect pads.size "extra RGBA bytes (first probe)" 0 (← file.read 1).size
  return report ++ s!", {checked * 48 * 8} pixels matched, " ++
    s!"{noSprite} pictures wrong without the cap, {immediate} wrong redrawing every frame"

end Lemurs.NES.Games.KungFu.Physics.Display
