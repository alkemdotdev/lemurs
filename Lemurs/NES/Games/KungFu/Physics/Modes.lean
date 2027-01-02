import Lemurs.NES.Games.KungFu.Physics.Camera

/-! One NMI of the US control loop. The other actors, movement and score are inputs.
    The trace check uses the preceding post-frame row unless noted. See Decomp/Modes.md. -/
namespace Lemurs.NES.Games.KungFu.Physics.Modes

structure Player where
  lives : UInt8 := 0
  floor : UInt8 := 0
  laps : UInt8 := 0
  deriving BEq, Repr

/-- $51 selects the active handler or the setup script for that handler.
    $58/$59 and $56/$57 can lead the loaded floor and lap by hundreds of frames. -/
structure State where
  mode : UInt8 := 0
  active : Bool := false
  setup : UInt8 := 0
  stairs : UInt8 := 0
  card : UInt8 := 0
  latch : UInt8 := 0
  menu : UInt8 := 0
  game : UInt8 := 0
  difficulty : UInt8 := 0
  demo : Bool := false
  second : Bool := false
  p1 : Player := {}
  p2 : Player := {}
  floor : UInt8 := 0
  lap : UInt8 := 0
  phase : UInt8 := 0
  tick : UInt8 := 0
  delay : UInt8 := 0
  timeout : UInt8 := 0
  ready : UInt8 := 0
  wait : UInt8 := 0
  scene : UInt8 := 0
  intro : UInt8 := 0
  seenIntro : Bool := false
  paused : Bool := false
  lock : UInt8 := 0
  held : Bool := false
  deriving BEq, Repr

def State.current (s : State) := if s.second then s.p2 else s.p1

def State.other (s : State) := if s.second then s.p1 else s.p2

def State.save (s : State) (p : Player) :=
  if s.second then { s with p2 := p } else { s with p1 := p }

def State.frozen (s : State) : Bool := s.paused || s.lock != 0

/-- $8319 precedes the pause button test. The two timer banks saturate at zero. -/
def timers (s : State) : State :=
  if s.frozen then s else
  let dec := fun (n : UInt8) => if n != 0 && s.phase == 0 then n - 1 else n
  { s with phase := if s.phase == 0 then 10 else s.phase - 1
           tick := s.tick + 1, delay := dec s.delay, timeout := dec s.timeout
           ready := dec s.ready, wait := dec s.wait, scene := dec s.scene, intro := dec s.intro }

private def prepare (s : State) (mode : UInt8) (delay := (2 : UInt8)) : State :=
  { s with mode, active := false, setup := 0, delay, paused := false, lock := 0 }

private def toTitle (s : State) := prepare { s with demo := false } 0

/-- $8466. Both buttons must be up to release the title latch.
    In a movie byte Select is bit 2 and Start is bit 3. -/
def title (s : State) (pad : UInt8) : State :=
  let demo := s.timeout == 0
  if !demo && pad &&& 12 == 0 then { s with latch := 0 }
  else if !demo && s.latch != 0 then s
  else if !demo && pad &&& 4 != 0 then
    { s with latch := 32, menu := (s.menu + 1) % 4, timeout := 56 }
  else
    prepare { s with demo, held := true, game := if demo then s.game else s.menu % 2
                     p1 := { s.p1 with lives := 3 }
                     p2 := { s.p2 with lives := if s.menu ≥ 2 then 3 else 0 }
                     phase := if demo then 0 else s.phase
                     tick := if demo then 0 else s.tick } 1

/-- $83B1 dispatches one setup operation per update once $35 expires.
    Each script ends at $8718, which resets both frame counters. -/
private def setupStep (s : State) : State :=
  if s.delay != 0 then s else
  let next := { s with setup := s.setup + 1 }
  match s.mode, s.setup with
  | 0, 3 | 1, 15 | 5, 4 | 6, 3 =>
    { s with active := true, setup := 0, phase := 0, tick := 0 }
  | 0, 0 | 1, 0 | 5, 0 => { next with stairs := 0, difficulty := 0, card := 0, held := false }
  | 0, 2 =>
    { next with p1 := {}, p2 := {}, second := false, latch := 24, timeout := 56, seenIntro := false }
  | 1, 1 | 1, 14 => { next with floor := s.current.floor, lap := s.current.laps }
  | 1, 3 => { next with difficulty := if s.demo then 1 else s.game }
  | 1, 12 =>
    if s.demo || s.seenIntro then { next with latch := 0 }
    else { next with latch := 0, intro := 28, seenIntro := true }
  | 5, 3 => { next with scene := 44 }
  | 6, 1 => { next with scene := 27 }
  | _, _ => next

/-- $8723 uses the scroll low byte at entry, before the automatic step.
    $3A is the first introduction timer, reused by enemies during play. -/
private def readyStep (s : State) (scroll : UInt8) : State :=
  if s.intro != 0 || s.frozen then s
  else if scroll == 0 then { s with ready := 8 }
  else if s.latch == 0 then { s with latch := 15 }
  else if s.ready != 0 then s
  else { s with mode := 2, held := true }

/-- $88CE runs on active modes 2 through 6. Title and READY bypass this call. -/
private def pauseStep (s : State) (start : Bool) : State :=
  if s.demo || (s.mode == 4 && s.p1.lives == 0 && s.p2.lives == 0) then s
  else if s.lock != 0 then { s with lock := s.lock - 1 }
  else if !start then { s with held := false }
  else if s.held then s
  else { s with paused := !s.paused, held := true, lock := 40 }

/-- $886C. A player with lives left only yields to a live opponent.
    Exhaustion first enters the game-over display even when the other player can play. -/
def loseLife (s : State) : State :=
  let p := s.current
  let t := s.save { p with lives := p.lives - 1 }
  if p.lives == 1 then { t with mode := 4, timeout := 36, latch := 16 }
  else
    let switch := s.menu ≥ 2 && s.other.lives != 0
    prepare { t with second := if switch then !s.second else s.second } 1

private def gameOver (s : State) (start : Bool) : State :=
  if s.p1.lives != 0 || s.p2.lives != 0 then
    if s.timeout != 0 then s else prepare { s with second := !s.second } 1
  else if s.timeout == 0 || (start && s.latch == 0) then toTitle s
  else { s with latch := if start then 16 else 0 }

/-- $8C3C. The caller has already waited for both $38 and $39. -/
def advanceFloor (s : State) : State :=
  let p := s.current
  let next := p.floor + 1
  if next ≥ 5 then prepare (s.save { p with floor := 0, laps := p.laps + 1 }) 6 0
  else prepare (s.save { p with floor := next }) (if next == 2 || next == 4 then 5 else 1)

/-- $8CC1. The first card uses 27 slow ticks, then each remaining card uses 24. -/
def rescue (s : State) : State :=
  if s.scene != 0 then s
  else if s.card == 2 then prepare { s with card := 0 } 1 3
  else { s with card := s.card + 1, scene := 24 }

abbrev Row := Nat → UInt8

private def timeLeft (r : Row) : Nat :=
  1000 * (r 0x390).toNat + 100 * (r 0x391).toNat + 10 * (r 0x392).toNat + (r 0x393).toNat

private def nextStair (s : State) := { s with stairs := s.stairs + 1, latch := 0 }

/-- $8AD6. $21 and $34 count every running frame. $38 and $39 use the slow bank.
    $94 is the previously projected sprite position, read before reprojection. -/
def stairStep (s : State) (r : Row) : State :=
  if s.frozen then s else
  match s.stairs with
  | 0 =>
    if s.wait != 0 then s
    else if s.floor == 4 then { s with stairs := 6 }
    else nextStair s
  | 1 => nextStair s
  | 2 | 6 =>
    if r 0x64 == (if r 0x372 == 0 then 2 else 254) then nextStair { s with wait := 4 }
    else s
  | 3 =>
    if s.latch == 0 then
      if r 0x94 < 92 || r 0x94 ≥ 164 then { s with latch := 1 } else s
    else if r 0x21 ≤ 1 && r 0xbd == 2 && r 0xb6 < 64 then nextStair { s with wait := 24 }
    else s
  | 7 => if s.wait == 0 then nextStair { s with wait := 24 } else s
  | 4 | 8 =>
    if s.wait != 0 then s
    else if s.latch == 0 then
      if r 0x34 ≤ 1 && (r 0x4a6 - 1) ≥ 128 then { s with latch := 1 } else s
    else if timeLeft r < 8 || r 0x368 != 0 then nextStair { s with wait := 5 }
    else s
  | 5 | 9 => if s.wait == 0 && s.scene == 0 then advanceFloor s else s
  | _ => s

/-- $897A. Two animation paths return before checking the scene timer. -/
private def intermission (s : State) (r : Row) (wasFrozen : Bool) : State :=
  let t := if s.wait == 0 then { s with wait := 5 } else s
  let elapsed := if wasFrozen then 0 else 1
  if (t.scene == 16 && t.phase == 1) || r 0x21 ≤ elapsed then t else
  let u := if r 0x26 ≤ elapsed then { t with latch := t.latch ^^^ 1 } else t
  if u.scene == 0 then prepare u 1 else u

/-- Feed the existing camera model the saved direction and six cached blockers. -/
private def crossesEdge (r : Row) : Bool :=
  let prior := match r 0x67 with
    | 1 => some Walk.Direction.right
    | 2 => some Walk.Direction.left
    | _ => none
  let actors := fun i : Fin 6 =>
    let k := i.val
    Walk.Actor.mk (r (0x87+k)) (r (0x4ea+k) &&& 1 == 1)
      ((r (0x4dc+k)).toUInt16 + 256 * (r (0x4e3+k)).toUInt16)
  let dx := (Walk.step (Walk.permitted prior actors) (r 0x49e)).2
  let left := r 0x372 == 0
  let offset : Int := (r 0x64).toNat
  let scroll := (r 0x12).toNat + 256 * (r 0x65).toNat
  let camera := Camera.normalize (if left then .left else .right) scroll
    (if offset ≥ 128 then offset - 256 else offset)
  (Camera.step camera (if left then dx else -dx)).2

/-- The falling actor has already moved when $ADC9 checks Y. $CCE8 runs
    after score writes in play and on stairs. Pass these two external observations
    explicitly. Neither is a next-mode, life-count or floor observation. -/
structure Effects where
  playerY : UInt8
  scoreDigit : UInt8

private def award (s : State) (r : Row) (e : Effects) : State :=
  let claimed := r (if s.second then 0x52e else 0x52d)
  if !s.demo && claimed == 0 && e.scoreDigit ≥ 5 then
    s.save { s.current with lives := s.current.lives + 1 }
  else s

private def play (s : State) (r : Row) (e : Effects) : State :=
  let fallen := r 0x4a6 ≥ 128 && r 0x86 != 0 && r 0x8d < 10 && e.playerY ≥ 216
  if s.demo && (fallen || (r 0x539 == 0 && r 0x3cd == 104)) then toTitle s else
  let t := if !s.frozen && crossesEdge r then { s with mode := 3, wait := 5 } else s
  let t := award t r e
  if !s.frozen && fallen then { t with timeout := 16 }
  else if r 0x388 != 0 && r 0x86 == 0 && t.timeout == 0 then loseLife t
  else t

/-- One dispatch, starting just before timer service. r is the preceding
    observation. pad is the current movie byte for port one. -/
def step (before : State) (r : Row) (pad : UInt8) (e : Effects) : State :=
  let s := timers before
  let start := pad &&& 8 != 0
  let s := if s.active && s.mode ≥ 2 then pauseStep s start else s
  let t := if !s.active then setupStep s else
    match s.mode with
    | 0 => title s pad
    | 1 => readyStep s (r 0x12)
    | 2 => play s r e
    | 3 => award (stairStep s r) r e
    | 4 => gameOver s start
    | 5 => intermission s r before.frozen
    | 6 => rescue s
    | _ => s
  if !t.demo then t
  else if pad &&& 12 == 0 then { t with held := false }
  else if t.held then t
  else { toTitle t with phase := 2, delay := 1, held := true }

private def read (r : Row) : State :=
  { mode := r 0x51, active := r 0x50 != 0, setup := r 0x4f, stairs := r 0x60
    card := r 0x3a0, latch := r 0x53b, menu := r 0x54, game := r 0x53
    difficulty := r 0x6b, demo := r 0x537 != 0, second := r 0x55 != 0
    p1 := ⟨r 0x5c, r 0x58, r 0x56⟩, p2 := ⟨r 0x5d, r 0x59, r 0x57⟩
    floor := r 0x5f, lap := r 0x5e, phase := r 0x20, tick := r 0x49
    delay := r 0x35, timeout := r 0x36, ready := r 0x37, wait := r 0x38, scene := r 0x39
    intro := if r 0x51 == 1 then r 0x3a else 0, seenIntro := r 0x53c != 0
    paused := r 0x366 != 0, lock := r 0x367, held := r 0x369 != 0 }

private def difference (expected actual : State) : String := Id.run do
  let fields : List (String × (State → UInt8)) := [
    ("$51 mode", State.mode), ("$50 active", fun s => s.active.toUInt8),
    ("$4F setup", State.setup), ("$60 stairs", State.stairs), ("$03A0 card", State.card),
    ("$053B latch", State.latch), ("$54 menu", State.menu), ("$53 game", State.game),
    ("$6B difficulty", State.difficulty), ("$0537 demo", fun s => s.demo.toUInt8),
    ("$55 second", fun s => s.second.toUInt8), ("$5C lives", fun s => s.p1.lives),
    ("$5D lives", fun s => s.p2.lives), ("$58 floor", fun s => s.p1.floor),
    ("$59 floor", fun s => s.p2.floor), ("$56 laps", fun s => s.p1.laps),
    ("$57 laps", fun s => s.p2.laps), ("$5F loaded floor", State.floor),
    ("$5E loaded lap", State.lap), ("$20 phase", State.phase), ("$49 tick", State.tick),
    ("$35 delay", State.delay), ("$36 timeout", State.timeout), ("$37 ready", State.ready),
    ("$38 wait", State.wait), ("$39 scene", State.scene), ("$3A intro", State.intro),
    ("$053C seen intro", fun s => s.seenIntro.toUInt8), ("$0366 pause", fun s => s.paused.toUInt8),
    ("$0367 lock", State.lock), ("$0369 held", fun s => s.held.toUInt8)]
  for (name, get) in fields do
    if get expected != get actual then
      return s!"{name}: expected {get expected}, saw {get actual}"
  return s!"expected {repr expected}, saw {repr actual}"

/-- Row 3 is the last reset observation. The caller authenticates the streams.
    Compare one NMI per movie row, including all setup and intermission rows. -/
def checkTrace (pads ram : ByteArray) : IO String := do
  unless pads.size ≥ 4 && ram.size == 2048 * pads.size do
    throw <| IO.userError s!"modes: expected ≥4 rows, saw {pads.size} pads and {ram.size} RAM bytes"
  let row := fun (i address : Nat) => ram[2048 * i + address]!
  let mut previous := read (row 2)
  unless previous == {} do throw <| IO.userError s!"modes: unexpected reset row 3: {repr previous}"
  let mut changes := 0
  let mut stairUpdates := 0
  for i in [3:pads.size] do
    let next := row i
    let predicted := step previous (row (i-1)) pads[i]! ⟨next 0xb6, next 0x532⟩
    let actual := read next
    unless predicted == actual do
      throw <| IO.userError s!"modes frame {i+1}, {difference predicted actual}"
    if previous.mode != actual.mode then changes := changes + 1
    if previous.active && previous.mode == 3 then stairUpdates := stairUpdates + 1
    previous := actual
  return s!"{pads.size - 3} control updates, {changes} mode changes, {stairUpdates} stair updates"

/-- With a legal stored floor and a completed tally, the inactive player
    and current display keep their values. Only clearing index 4 increments
    the lap (a byte, including wrap). -/
theorem floor_handoff (s : State) (legal : s.current.floor < 5) :
    let t := advanceFloor s
    t.active = false ∧ t.other = s.other ∧ t.second = s.second ∧
    t.floor = s.floor ∧ t.lap = s.lap ∧ t.current.lives = s.current.lives ∧
    (t.mode = 6 ↔ s.current.floor = 4) ∧
    (t.mode = 5 ↔ s.current.floor = 1 ∨ s.current.floor = 3) ∧
    t.current.floor.toNat = (s.current.floor.toNat + 1) % 5 ∧
    t.current.laps = if s.current.floor = 4 then s.current.laps + 1 else s.current.laps := by
  have bound : s.current.floor.toNat < 5 := legal
  have cases : s.current.floor = 0 ∨ s.current.floor = 1 ∨ s.current.floor = 2 ∨
      s.current.floor = 3 ∨ s.current.floor = 4 := by
    simp only [← UInt8.toNat_inj, UInt8.toNat_ofNat]
    omega
  rcases cases with h | h | h | h | h <;>
    cases player : s.second <;> simp [State.current, player] at h <;>
    simp [advanceFloor, prepare, State.save, State.current, State.other, player, h]

/-- A paid-out floor cannot change until both timers clear.
    The scene timer is usually already zero on these two paths. -/
theorem payout_wait (s : State) (r : Row) (last : s.stairs = 5 ∨ s.stairs = 9)
    (busy : s.wait ≠ 0 ∨ s.scene ≠ 0) : stairStep s r = s := by
  rcases last with h | h <;> rcases busy with t | t <;> simp [stairStep, h, t]

/-- Death chooses a player from the saved records without advancing either floor.
    This assumes a non-final life, two-player mode and a living opponent. -/
theorem pass_turn (s : State) (two : s.menu ≥ 2) (alive : s.current.lives ≥ 2)
    (other : s.other.lives ≠ 0) :
    let t := loseLife s
    t.mode = 1 ∧ t.second = !s.second ∧ t.current = s.other ∧
    t.other = { s.current with lives := s.current.lives - 1 } := by
  have bound : 2 ≤ s.current.lives.toNat := alive
  have more : s.current.lives ≠ 1 := by
    intro h
    rw [h] at bound
    contradiction
  simp only [loseLife, beq_eq_false_iff_ne.mpr more, Bool.false_eq_true, if_false]
  cases player : s.second <;> simp_all [State.current, State.other, State.save, prepare]

/-- Given the last floor and an uninterrupted handoff between the named dispatches,
    the last rescue card requests a three-tick delay and setup copies the new lap.
    The premises leave intervening animation and timer expiry to the caller. -/
theorem next_loop (s : State) (finalFloor : s.current.floor = 4) :
    let paid := advanceFloor s
    let after := rescue { paid with card := 2, scene := 0 }
    let loaded := setupStep { after with setup := 1, delay := 0 }
    after.mode = 1 ∧ after.delay = 3 ∧ after.floor = s.floor ∧ after.lap = s.lap ∧
    loaded.floor = 0 ∧ loaded.lap = s.current.laps + 1 := by
  cases player : s.second <;> simp [State.current, player] at finalFloor <;>
    simp [advanceFloor, rescue, prepare, setupStep, State.current, State.save, player, finalFloor]

theorem title_controls :
    let held : State := { mode := 0, active := true, timeout := 54, latch := 24 }
    let released := title held 0
    let both := title released 12
    (title held 8).mode = 0 ∧ (title released 8).mode = 1 ∧
    both.menu = 1 ∧ (title both 8).mode = 0 ∧
    (title (title both 0) 8).game = 1 ∧
    (title { released with timeout := 0 } 8).demo = true := by decide

end Lemurs.NES.Games.KungFu.Physics.Modes
