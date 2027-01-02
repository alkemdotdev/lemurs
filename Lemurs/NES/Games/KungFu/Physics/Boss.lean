import Lemurs.NES.Games.KungFu.Physics.Jump

/-! US Game A melee at the collision check, after input and before animation.
Screen coordinates are in pixels. Assume a live, visible boss in slot 5,
ordinary attack poses and no coordinate or damage overflow. -/
namespace Lemurs.NES.Games.KungFu.Physics.Boss

inductive Opponent where
  | staff | boomerang | giant | wizard | mrX
  deriving DecidableEq, Repr

inductive Move where
  | punch | kick | lowPunch | lowKick | jumpPunch | jumpKick
  deriving DecidableEq, Repr

/-- Decode an ordinary player attack ($C208, $C65B). Only grounded attacks
need animation step 1. The caller checks the turn bit of $49 first. -/
def attack (pose step : UInt8) : Option Move :=
  let kick := pose &&& 16 != 0
  if pose &&& 48 == 0 then none
  else if pose &&& 4 != 0 then some (if kick then .jumpKick else .jumpPunch)
  else if step != 1 then none
  else if pose &&& 2 != 0 then some (if kick then .lowKick else .lowPunch)
  else some (if kick then .kick else .punch)

/-- Inclusive bounds. Some jump poses put the second bound *before* the first.
Keep the order of comparisons at $C0F3 even in that case. -/
structure Box where
  x₁ : Int
  x₂ : Int
  y₁ : Int
  y₂ : Int

def touches (a b : Box) : Bool :=
  let axis (lo hi start stop : Int) :=
    if lo < start then hi ≥ start else lo == start || lo ≤ stop
  axis a.x₁ a.x₂ b.x₁ b.x₂ && axis a.y₁ a.y₂ b.y₁ b.y₂

/-- Horizontal offsets before reflecting a left-facing move, and absolute Y. -/
def reach : Move → Box
  | .punch => ⟨10, 18, 150, 160⟩
  | .kick => ⟨14, 22, 150, 160⟩
  | .lowPunch => ⟨10, 18, 160, 163⟩
  | .lowKick => ⟨14, 22, 176, 184⟩
  | .jumpPunch => ⟨10, 18, 120, 128⟩
  | .jumpKick => ⟨12, 23, 135, 152⟩

def strikeBox (x : Int) (right : Bool) (move : Move) : Box :=
  let b := reach move
  if right then { b with x₁ := x + b.x₁, x₂ := x + b.x₂ }
  else { b with x₁ := x - b.x₂, x₂ := x - b.x₁ }

/-- $C169 indexes the horizontal extents by *slot*, but the height by kind. -/
def target (boss : Opponent) (x y : Int) (action : Nat) : Box :=
  let duck := (boss == .staff && action == 3) || (boss == .mrX && action == 4)
  let top := if boss == .giant then y else y + 10
  ⟨x, x + 6, if duck then top + 16 else top, if boss == .wizard then y + 32 else y + 48⟩

def connects (boss : Opponent) (x y : Int) (action : Nat)
    (player : Int) (right : Bool) (move : Move) : Bool :=
  (if right then player < 230 else player ≥ 26) &&
    touches (strikeBox player right move) (target boss x y action)

theorem jump_kick_left (x p : Int) (inside : 26 ≤ p) :
    connects .giant x 135 3 p false .jumpKick = true ↔ 12 ≤ p - x ∧ p - x ≤ 29 := by
  simp [connects, inside, strikeBox, reach, target, touches]
  split <;> omega

theorem jump_kick_right (x p : Int) (inside : p < 230) :
    connects .boomerang x 135 2 p true .jumpKick = true ↔ 6 ≤ x - p ∧ x - p ≤ 23 := by
  simp [connects, inside, strikeBox, reach, target, touches]
  split <;> omega

/-- Points loaded by $C322. The Wizard separately rejects every move but a low punch. -/
def damage : Opponent → Move → Nat
  | .wizard, .lowPunch => 13
  | .wizard, _ | _, .jumpPunch => 0
  | _, .jumpKick => 25
  | .giant, .punch | .giant, .lowPunch => 9
  | .giant, _ => 7
  | .boomerang, _ | _, .punch | _, .lowPunch => 13
  | _, _ => 9

/-- $04A5 (signed), $037A, $04B6 and $038C at the start of the slot 5 test. -/
structure State where
  health : Int
  pending : Nat := 0
  spent : Bool := false
  alert : Bool := false
  deriving DecidableEq, Repr

inductive Event where
  | miss | notice | guard | deflect | repeatHit | hit
  deriving DecidableEq, Repr

/-- One Thomas turn. A miss with an active attack preserves the latch.
An inactive attack clears it. Later slots can write the same fields. -/
def strike (boss : Opponent) (x y : Int) (action : Nat)
    (player : Int) (right : Bool) (move : Option Move) (s : State) : Event × State :=
  match move with
  | none => (.miss, { s with spent := false })
  | some m =>
    if !connects boss x y action player right m then (.miss, s)
    else if boss == .mrX && !s.alert then (.notice, { s with alert := true })
    else if boss == .mrX && action ≥ 5 then (.guard, s)
    else
      let points := damage boss m
      if boss == .wizard && m != .lowPunch then (.deflect, { s with pending := points })
      else if s.spent then (.repeatHit, { s with pending := points })
      else (.hit, { s with pending := 0, spent := true, health := s.health - points })

/-- The stale damage survives the check that releases the attack. -/
theorem spent_punch (s : State) (h : s.spent = true) :
    let punch := strike .giant 110 135 3 128 false (some .punch) s
    punch.1 = .repeatHit ∧
    (strike .giant 110 135 3 128 true none punch.2).2 =
      { s with pending := 9, spent := false } := by
  simp [strike, h, show connects .giant 110 135 3 128 false .punch = true by decide, damage]

/-- Regeneration at $C7AB, conditional on this routine being dispatched.
The delay is the value *after* the slow timer tick. Zero HP survives. -/
def regenerate (health : Int) (delay : Nat) : Int × Nat :=
  if 0 ≤ health && health < 48 && delay == 0 then (health + 1, 13) else (health, delay)

theorem knockout (health : Int) (points delay : Nat) :
    (regenerate (health - points) delay).1 < 0 ↔ health < points := by
  simp only [regenerate]
  split <;> simp_all <;> omega

/-- Incoming melee ($C88C and $CD5A). Assume a live boss with an active
attack, except that $C89A also suppresses the Giant at exactly zero HP. -/
def melee (boss : Opponent) (x : Int) (action stage : Nat) : Option Box :=
  match boss with
  | .staff | .giant =>
    if action < 2 || stage != 1 then none else
      let top := if action == 3 then 160 else 144
      some ⟨x + (if boss == .giant then 8 else 18), x + 28, top, top + 8⟩
  | .mrX =>
    if stage != 2 then none else
      match action with
      | 2 => some ⟨x + 15, x + 23, 152, 156⟩
      | 3 => some ⟨x + 8, x + 16, 156, 160⟩
      | 4 => some ⟨x + 15, x + 23, 180, 184⟩
      | 5 => some ⟨x + 8, x + 32, 156, 176⟩
      | _ => none
  | _ => none

/-- At launch ($A513), step 10 reads one entry past both ten-step tables.
The inverted Y pair makes the Giant's low strike miss for this check. -/
def playerBox (p : Int) (pose step : UInt8) : Box :=
  if pose &&& 4 != 0 then
    let (top, bottom) : Int × Int := match step with
      | 0 | 9 => (143, 178)
      | 1 | 8 => (138, 175)
      | 2 | 7 => (134, 172)
      | 3 | 6 => (130, 168)
      | 4 => (124, 160)
      | 5 => (127, 164)
      | _ => (178, 4) -- step 10
    ⟨p, if pose &&& 1 == 0 then p + 4 else p - 4, top, bottom⟩
  else if pose &&& 2 != 0 then ⟨p - 5, p + 5, 156, 184⟩
  else ⟨p - 5, p + 5, 146, if pose &&& 8 == 0 then 189 else 184⟩

/-- $04A6, $037A and the separate incoming latch $04B5. -/
structure Player where
  health : Int
  pending : Nat := 0
  struck : Bool := false
  deriving DecidableEq, Repr

/-- One Game A melee turn. The staff and Giant add pending damage.
Mr. X overwrites it. No intervening writes by other actors are included. -/
def defend (boss : Opponent) (x : Int) (action stage : Nat) (body : Box) (s : Player) : Player :=
  if !(melee boss x action stage).any (touches · body) then { s with struck := false }
  else if s.struck then s
  else
    let loss := match boss with
      | .staff => 8 + s.pending
      | .giant => 12 + s.pending
      | _ => 12
    ⟨s.health - loss, 0, true⟩

theorem giant_counter (hp : Int) (pending : Nat) :
    defend .giant 110 3 1 (playerBox 128 5 9) ⟨hp, pending, false⟩ =
      ⟨hp - (12 + pending : Nat), 0, true⟩ := by rfl

/-- At gap 18 an already-spent punch leaves the Giant at full pre-punch
health. Change only the facing direction to remove the extra 9 points. -/
theorem turn_punch (hp : Int) (right : Bool) :
    let s : State := { health := 24, spent := true }
    let punch := strike .giant 110 135 3 128 right (some .punch) s
    let reply := defend .giant 110 3 1 (playerBox 128 5 9) ⟨hp, punch.2.pending, false⟩
    punch.2.health = 24 ∧ reply.health = hp - (if right then 12 else 21) := by
  cases right <;> exact ⟨rfl, rfl⟩

theorem rearm :
    let blow := defend .giant 110 3 1
    let first := blow (playerBox 128 5 9) ⟨46, 9, false⟩
    let wait := blow (playerBox 128 1 2) first
    let jump := blow (playerBox 128 5 10) wait
    first = ⟨25, 0, true⟩ ∧ wait = first ∧ jump = ⟨25, 0, false⟩ ∧
    blow (playerBox 128 5 9) jump = ⟨13, 0, true⟩ ∧
    blow (playerBox 128 5 9) wait = first := by decide

theorem controls :
    let s : State := { health := 24 }
    let kick := fun x action ↦ strike .mrX x 135 action 128 false (some .jumpKick)
    let first := kick 109 3 s
    first = (.notice, { s with alert := true }) ∧
    kick 110 5 first.2 = (.guard, first.2) ∧ (kick 110 3 first.2).2.health = -1 ∧
    (kick 110 4 first.2).1 = .miss ∧
    (strike .giant 110 135 3 128 true (some .punch) { s with spent := true }).2.pending = 0 ∧
    regenerate 0 0 = (1, 13) ∧ regenerate (-1) 0 = (-1, 0) := by decide

/-- First-loop Game A ($BE = $53 = 0). During actions 2–4 Mr. X uses the
attack class and $1C. A nearby alert in action 0 or 1 takes the direct branch.
The caller supplies the distance byte only in the near, high-byte-zero case. -/
def mrXResponds (action distance : Nat) (alert : Bool) (pose roll : UInt8) : Bool :=
  if !alert then false
  else if action < 2 then distance < 32
  else if action > 4 then false
  else
    let threshold : UInt8 :=
      if pose &&& 32 != 0 then (if action == 3 then 154 else 103)
      else if pose &&& 4 != 0 then (if action == 4 then 29 else 78)
      else if pose &&& 2 != 0 then (if action == 3 then 29 else 52)
      else if action == 3 then 52 else 78
    roll ≤ threshold

theorem mrX_window (roll : UInt8) :
    mrXResponds 3 17 true 20 roll = true ↔ roll ≤ 78 := by
  change decide (roll ≤ 78) = true ↔ roll ≤ 78
  simp

/-- First-loop Giant after a jump hit. $30 ticks once per unfrozen update.
Stage 3 begins the update after contact. Stop when stage 0 expires. -/
structure Phase where
  stage : Nat
  timer : Nat
  deriving DecidableEq, Repr

def windup (roll : UInt8) : Nat :=
  match roll.toNat % 4 with
  | 0 => 19
  | 1 => 20
  | 2 => 22
  | _ => 21

def nextPhase (p : Phase) (roll : UInt8) : Option Phase :=
  if p.timer > 1 then some { p with timer := p.timer - 1 }
  else match p.stage with
    | 3 => some ⟨2, windup roll⟩
    | 2 => some ⟨1, 9⟩
    | 1 => some ⟨0, 8⟩
    | _ => none

theorem giant_windup (roll : UInt8) :
    ∃ t, nextPhase ⟨3, 1⟩ roll = some ⟨2, t⟩ ∧ 19 ≤ t ∧ t ≤ 22 := by
  refine ⟨windup roll, rfl, ?_⟩
  unfold windup
  split <;> decide

private abbrev Row := Nat → UInt8

private def check (frame : Nat) (field : String) (expected actual : Int) : IO Unit := do
  unless expected == actual do
    throw <| IO.userError s!"frame {frame}, {field}: expected {expected}, saw {actual}"

/-- Animation can end the attack after collision. Keep the earlier pose in that
case. New airborne attacks can hit immediately. Fresh grounded attacks start
above step 1. This projection is for the two recorded windows only. -/
private def outgoing (prev now : Row) : UInt8 × Option Move :=
  let pose := if now 0x69 &&& 48 != 0 then now 0x69 else prev 0x69
  let step := if prev 0x69 &&& 48 == 0 then 2 else prev 0x68
  (pose, attack pose step)

/-- Jump step 10 is transient on a launch frame. The recorded grounded to air
transition plus Up identifies the two launches in the melee windows. -/
private def incoming (prev now : Row) (pad : UInt8) : Box :=
  let x : Int := (now 0x94).toNat
  if prev 0x69 &&& 4 == 0 && now 0x69 &&& 4 != 0 && pad &&& 16 != 0 then
    playerBox x (now 0x69) 10
  else playerBox x (prev 0x69) (prev 0x68)

/-- The outer checker verifies both stream hashes. Check the final 80 updates
through each knockout, indexed from movie frame 1, against local predictions. -/
def checkTrace (route : String) (pads ram : ByteArray) : IO String := do
  let ends : List Nat ← match route with
    | "skim" => pure [1769, 4309, 7340, 9888, 12961]
    | "onyx" => pure [1783, 4320, 7349, 9921, 12994]
    | _ => throw <| IO.userError "expected skim or onyx"
  unless pads.size == 14256 && ram.size == pads.size * 2048 do
    throw <| IO.userError "expected 14,256 complete pad and RAM rows"
  let post (frame : Nat) : Row := fun i ↦ ram[(frame - 1) * 2048 + i]!
  let mut hits := 0
  let mut replies := 0
  let mut blows := 0
  let mut repeats := 0
  let mut phases := 0
  let bosses := [Opponent.staff, .boomerang, .giant, .wizard, .mrX]
  for boss in bosses, final in ends, floor in [0:5] do
    for frame in [final - 79:final + 1] do
      let prev := post (frame - 1)
      let now := post frame
      unless now 0x53 == 0 && now 0xbe == 0 && now 0x5f == floor.toUInt8 &&
          now 0x85 == 1 && now 0x8c == floor.toUInt8 + 3 && now 0xa4 == 1 &&
          prev 0x4a5 ≤ 48 && now 0x368 == 0 && now 0x49 == prev 0x49 + 1 do
        throw <| IO.userError s!"frame {frame}: expected visible Game A boss on floor {floor + 1}"
      let x : Int := (now 0x93).toNat
      let action := (now 0x7b).toNat
      let stage := (now 0x7a).toNat
      let s : State := ⟨(prev 0x4a5).toNat, (prev 0x37a).toNat,
        prev 0x4b6 != 0, prev 0x38c != 0⟩
      let mut health := s.health
      if now 0x49 &&& 1 == 0 then
        let (pose, move) := outgoing prev now
        -- Knockout resets both action bytes. Use the previous action as
        -- a proxy for duck and guard in these recorded player checks.
        let (event, after) := strike boss x (now 0xb5).toNat (prev 0x7b).toNat
          (now 0x94).toNat (pose &&& 1 != 0) move s
        health := after.health
        check frame "slot 5 hit" (if event == .hit then 1 else 0) (now 0x495).toNat
        if event == .hit then hits := hits + 1
        if event == .repeatHit then repeats := repeats + 1
        if event != .miss then
          check frame "damage scratch" after.pending (now 0x37a).toNat
          check frame "attack spent" (if after.spent then 1 else 0) (now 0x4b6).toNat
          if boss == .mrX then
            check frame "Mr. X alert" (if after.alert then 1 else 0) (now 0x38c).toNat
      else if (boss == .giant || boss == .mrX) &&
          ((melee boss x action stage).isSome || prev 0x4b5 != 0) then
        let before : Player := ⟨(prev 0x4a6).toNat, s.pending, prev 0x4b5 != 0⟩
        let body := incoming prev now pads[frame - 1]!
        let after := defend boss x action stage body before
        check frame "Thomas after melee" after.health (now 0x4a6).toNat
        check frame "incoming latch" (if after.struck then 1 else 0) (now 0x4b5).toNat
        check frame "pending after melee" after.pending (now 0x37a).toNat
        blows := blows + 1
      let delay := (prev 0x3e).toNat - (if prev 0x20 == 0 then 1 else 0)
      let dispatch := Jump.dispatch (prev 0x36f) (prev 0x36e) (prev 0x69) (prev 0x68) (prev 0x38f)
      let (hp, timer) := if dispatch && now 0x70 == 0 then regenerate health delay
        else (health, delay)
      check frame "boss health byte" (hp % 256) (now 0x4a5).toNat
      check frame "regeneration timer" timer (now 0x3e).toNat
      unless (hp < 0) == (frame == final) do
        throw <| IO.userError s!"frame {frame}: expected knockout at {final}, predicted {hp} HP"
      if boss == .giant && frame < final && prev 0x7b ≥ 2 then
        let last : Phase := ⟨(prev 0x7a).toNat, (prev 0x30).toNat⟩
        let phase := if prev 0x495 != 0 && prev 0x379 ≥ 4 then some ⟨3, 7⟩
          else nextPhase last (now 0x1a)
        if let some predicted := phase then
          check frame "Giant stage" predicted.stage stage
          check frame "Giant timer" predicted.timer (now 0x30).toNat
          phases := phases + 1
      if boss == .mrX && s.alert && prev 0x7b ≤ 4 && prev 0x495 == 0 then
        check frame "Mr. X distance high byte" 0 (prev 0x4e8).toNat
        let responds := mrXResponds (prev 0x7b).toNat (prev 0x4e1).toNat
          true (prev 0x69) (now 0x1c)
        check frame "Mr. X response" (if responds then 1 else 0)
          (if action == 5 || action == 6 then 1 else 0)
        replies := replies + 1
  return s!"400 boss HP and timer predictions, {hits} hits, {repeats} repeated contacts, " ++
    s!"{blows} melee checks, {phases} Giant phases, {replies} Mr. X decisions"

end Lemurs.NES.Games.KungFu.Physics.Boss
