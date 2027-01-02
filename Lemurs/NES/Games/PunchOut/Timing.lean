import Lemurs.NES.Games.PunchOut.Clock

/-! Follow all 14 fights from work RAM. Each sample is one completed picture.
    The judge predicts the clock and stops when RAM disagrees. -/
namespace Lemurs.NES.Games.PunchOut.Timing
open Clock

structure Sample where
  /-- `$02` and `$03` choose the opponent's program bank and the offset inside it. -/
  opponent : Nat × Nat := (0, 0)
  /-- `$04` becomes 1 when a fight is over. -/
  over : Nat := 0
  /-- `$05` is 1 with the opponent down and 2 with Little Mac down. -/
  down : Nat := 0
  round : Nat := 1
  /-- `$0300` becomes 1 when the round's clock starts. -/
  started : Nat := 0
  /-- `$0301` is 1 while the clock waits. -/
  halted : Nat := 0
  clock : Reading := {}
  rate : Nat := 1273
  macHealth : Nat := 96
  opponentHealth : Nat := 96
  /-- `$C4` holds `$99` plus the count the fallen boxer rises on. Zero means he stays down. -/
  count : Nat := 0
  falls : Nat := 0
  macFalls : Nat := 0
  deriving Inhabited

/-- Read the sample straight from 2 KiB of work RAM. -/
def Sample.ofRam (r : ByteArray) : Sample :=
  let b := fun i ↦ r[i]!.toNat
  { opponent := (b 0x02, b 0x03), over := b 0x04, down := b 0x05, round := b 0x06
    started := b 0x300, halted := b 0x301
    clock := ⟨b 0x302 * 60 + b 0x304 * 10 + b 0x305, b 0x306, b 0x307⟩
    rate := b 0x308 * 256 + b 0x309, macHealth := b 0x391, opponentHealth := b 0x398
    count := b 0xc4, falls := b 0x3d1, macFalls := b 0x3d0 }

/-- The opponents in order, with the bank and offset that select each fight. -/
def roster : Array (String × (Nat × Nat)) := #[
  ("Glass Joe", (0, 0)), ("Von Kaiser", (2, 0)), ("Piston Honda", (5, 48)),
  ("Don Flamenco", (0, 16)), ("King Hippo", (1, 0)), ("Great Tiger", (2, 16)),
  ("Bald Bull", (3, 48)), ("Piston Honda II", (5, 32)), ("Soda Popinski", (4, 16)),
  ("Bald Bull II", (3, 32)), ("Don Flamenco II", (0, 32)), ("Mr. Sandman", (3, 16)),
  ("Super Macho Man", (4, 48)), ("Mike Tyson", (5, 64))]

def opponentName (fight : Nat) : String := (roster[fight - 1]?.map (·.1)).getD "?"

inductive Kind where
  | bell | nextSecond | down | up | macDown | macUp | win
  deriving BEq, Repr, Inhabited

def Kind.name : Kind → String
  | .bell => "bell" | .nextSecond => "next-second" | .down => "down" | .up => "up"
  | .macDown => "mac-down" | .macUp => "mac-up" | .win => "win"

/-- `row` counts recorded rows. `clockFrame` counts pictures on which this fight's
    clock advanced since the bell. -/
structure Event where
  fight : Nat
  kind : Kind
  row : Nat
  clockFrame : Nat
  clock : Reading
  rate : Nat
  /-- The count the opponent rises on after a knockdown, or 0 if he stays down. -/
  count : Nat := 0
  macHealth : Nat
  opponentHealth : Nat
  deriving Inhabited

structure Progress where
  previous : Sample := {}
  fight : Nat := 0
  active : Bool := false
  clockFrame : Nat := 0
  /-- Pictures in a row with the clock halted and both boxers standing. -/
  halt : Nat := 0
  longestHalt : Nat := 0
  events : Array Event := #[]
  /-- Sum of the 14 drawn times, in hundredths. -/
  drawn : Nat := 0
  lastDown : Nat := 0
  deriving Inhabited

def Progress.finished (p : Progress) : Bool := p.fight == roster.size && !p.active

private inductive Move where
  | wait | tick | jump | tickAndJump

/-- Every legal change of the clock within one picture. -/
private def classify (rate : Nat) (old new : Reading) : Option Move :=
  if new == old then some .wait
  else if new == tick rate old then some .tick
  else if new == finishSecond old then some .jump
  else if new == finishSecond (tick rate old) then some .tickAndJump
  else none

def step (p : Progress) (row : Nat) (s : Sample) : Except String Progress := do
  let old := p.previous
  let mut q := { p with previous := s }
  let rings := old.started == 0 && s.started == 1
  if !p.active then
    unless rings do return q
    let some (name, selector) := roster[p.fight]? | throw "a bell rang after the last fight"
    unless s.opponent == selector do
      throw s!"expected fight {p.fight + 1} against {name} at {selector}, saw {s.opponent}"
    unless s.round == 1 && s.down == 0 do throw s!"fight {p.fight + 1}: expected round 1"
    q := { q with fight := p.fight + 1, active := true, clockFrame := 0, halt := 0 }
  let where_ := s!"fight {q.fight} ({opponentName q.fight})"
  let event := fun (q : Progress) (kind : Kind) (count : Nat) ↦ { q with events := q.events.push {
    fight := q.fight, kind, row, clockFrame := q.clockFrame, clock := s.clock, rate := s.rate, count
    macHealth := s.macHealth, opponentHealth := s.opponentHealth } }
  if rings then q := event q .bell 0
  unless s.round == 1 && s.started == 1 do
    throw s!"{where_}: round 1 ended without a win. This judge only times round 1 wins"
  let before := if rings then {} else old.clock
  let some move := classify s.rate before s.clock
    | throw s!"{where_}: clock moved from {before.total} to {s.clock.total} parts at rate {s.rate}"
  match move with
  | .wait => pure ()
  | .tick => q := { q with clockFrame := q.clockFrame + 1 }
  | .jump => q := event q .nextSecond 0
  | .tickAndJump => q := event { q with clockFrame := q.clockFrame + 1 } .nextSecond 0
  q := { q with halt := if s.halted == 1 && s.down == 0 then q.halt + 1 else 0 }
  q := { q with longestHalt := max q.longestHalt q.halt }
  match old.down, s.down with
  | 0, 0 | 1, 1 | 2, 2 => pure ()
  | 0, 1 =>
    unless s.falls == old.falls + 1 && s.opponentHealth == 0 do
      throw s!"{where_}: a knockdown without a counted fall at 0 health"
    q := { event q .down (s.count - 0x99) with lastDown := row }
  | 0, 2 =>
    unless s.macFalls == old.macFalls + 1 && s.macHealth == 0 do
      throw s!"{where_}: Little Mac fell without a counted fall at 0 health"
    q := event q .macDown 0
  | 1, 0 => q := event q .up 0
  | 2, 0 => q := event q .macUp 0
  | a, b => throw s!"{where_}: unexpected knockdown state {a} to {b}"
  if old.over != 1 && s.over == 1 then
    unless s.down == 1 do throw s!"{where_}: the fight ended without a knockout"
    q := { event q .win 0 with active := false, drawn := q.drawn + s.clock.drawn }
  return q

/-- Two categories share the judge. `realTime` stops at the last knockdown.
    `gameClock` adds the 14 times the game draws. -/
inductive Category where
  | realTime | gameClock
  deriving BEq

def Category.id : Category → String
  | .realTime => "real-time"
  | .gameClock => "game-clock"

def Category.parse : String → Except String Category
  | "real-time" => .ok .realTime
  | "game-clock" => .ok .gameClock
  | other => .error s!"expected category real-time or game-clock, got {other}"

/-- The ordinary halts we measured last up to 113 pictures. The shortest use of
    the banned clock-stop glitch lasts 175 pictures. See Baseline.md. -/
def maxHalt : Nat := 120

/-- The last win appears about 700 pictures after the last knockdown. -/
def maxNeutralFrames : Nat := 1200

/-- BizHawk's first row drives our second picture. -/
def startupPictures : Nat := 1

def milliseconds (frames : Nat) : Nat := (frames * 59561 * 1000 + 3579546 / 2) / 3579546

structure Score where
  start_row : Nat
  finish_frame : Nat
  confirmation_row : Nat
  neutral_frames : Nat
  input_frames : Nat
  value : Nat
  score_ms : Nat
  deriving Lean.ToJson

/-- Count pictures from power-on. Picture 1 ends before the first recorded row,
    so the picture count minus 1 is the row of the last knockdown. -/
def score (category : Category) (rows : Nat) (p : Progress) (row : Nat) : Except String Score := do
  unless p.finished do throw s!"expected 14 wins, saw {p.fight}"
  let finish := p.lastDown + startupPictures
  let confirmed := row + startupPictures
  let neutral := confirmed - rows
  unless neutral ≤ maxNeutralFrames do
    throw s!"confirmation needs {neutral} released frames, limit is {maxNeutralFrames}"
  if category == .gameClock && p.longestHalt > maxHalt then
    throw s!"the clock stood still for {p.longestHalt} pictures, limit is {maxHalt}. The clock-stop glitch is banned here"
  let (value, ms) := match category with
    | .realTime => (finish - 1, milliseconds (finish - 1))
    | .gameClock => (p.drawn, p.drawn * 10)
  return ⟨1, finish, confirmed, neutral, rows, value, ms⟩

def csvHeader : String :=
  "run,fight,opponent,event,row,clock_frame,memory,parts,drawn,rate,count,mac_health,opponent_health"

/-- One line per event. Times are hundredths of a second. -/
def Event.csv (run : String) (e : Event) : String :=
  let cells := [run, toString e.fight, opponentName e.fight, e.kind.name] ++
    [e.row, e.clockFrame, e.clock.memory, e.clock.parts, e.clock.drawn, e.rate, e.count,
      e.macHealth, e.opponentHealth].map toString
  String.intercalate "," cells

end Lemurs.NES.Games.PunchOut.Timing
