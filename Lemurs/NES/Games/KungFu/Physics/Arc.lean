import Lemurs.NES.Games.KungFu.Physics.Jump

/-! Vertical motion from an accepted jump through the first landing.
One tick is an unfrozen player update. See Decomp/Arc.md for the US routines. -/
namespace Lemurs.NES.Games.KungFu.Physics.Arc

inductive Phase where
  | jumping
  | attacking
  | landed
  deriving DecidableEq, Repr

/-- Post-update game coordinates. Y increases downwards. -/
structure State where
  phase : Phase
  step : Nat
  timer : Nat
  y : Nat
  deriving DecidableEq, Repr

def landing : State := ⟨.landed, 2, 2, 135⟩

/-- Height above the floor after the normal animation selects a new step.
Steps count down from 9. A strike can keep a different height at the same step. -/
def height : Nat → Nat
  | 0 | 9 => 3
  | 1 | 8 => 11
  | 2 | 7 => 15
  | 3 | 6 => 19
  | 4 => 27
  | 5 => 23
  | _ => 0

/-- The timer counts down before the animation runs. The strike first
selects step 4, then clears the attack and selects step 3 without writing Y.
Landing ends this model. Further ticks leave the terminal state alone. -/
def tick (s : State) : State :=
  if s.phase = .landed then s
  else if s.timer > 1 then { s with timer := s.timer - 1 }
  else if s.phase = .attacking then
    if s.step > 4 then ⟨.attacking, s.step - 1, 7, s.y⟩
    else ⟨.jumping, 3, 3, s.y⟩
  else if s.step = 0 then landing
  else
    let next := s.step - 1
    ⟨.jumping, next, Jump.duration next, 135 - height next⟩

def launch : State := tick ⟨.jumping, 10, 0, 135⟩

/-- An accepted punch or kick seeds step 5 and clears the timer. -/
def strike (s : State) : State := ⟨.attacking, 5, 0, s.y⟩

/-- Nonlethal damage at $C47B–$C494 can redirect the next step without
changing Y. Step 10 is the launch seed before the first animation call. -/
def hit (s : State) : State :=
  if s.phase = .landed ∨ s.step < 4 then s
  else
    let next := match s.step with
      | 9 | 10 => 0
      | 8 => 2
      | 7 => 3
      | _ => 4
    { s with step := next, timer := 0 }

def coast (s : State) : Nat → State
  | 0 => s
  | n+1 => tick (coast s n)

/-- Offset zero is the launch row. Jump.state counts from the internal
seed, so its offset 1 gives the animation state after the launch update. -/
theorem plain_arc :
    (∀ n : Fin 33,
      (coast launch n.val).phase = .jumping ∧
      (coast launch n.val).step = (Jump.state 0 (n.val + 1)).step ∧
      (coast launch n.val).timer = (Jump.state 0 (n.val + 1)).timer ∧
      108 ≤ (coast launch n.val).y ∧
      ((coast launch n.val).y = 108 ↔ 11 ≤ n.val ∧ n.val < 23)) ∧
    coast launch 33 = landing := by decide

/-- The early attack starts from 23 px, the later attack from 27 px.
Offset 11 is still an early attack because input precedes the Y write. -/
theorem strike_height (n : Fin 34) (h : Jump.accepts n.val = true) :
    (coast launch (n.val - 1)).y = if n.val ≤ 11 then 112 else 108 := by
  revert h n
  decide

/-- Count the strike itself as offset zero. From either legal Y, an uninterrupted
strike retains Y for ten rows, descends and first lands at offset 17. -/
theorem strike_arc (s : State) (h : s.y = 112 ∨ s.y = 108) :
    (∀ n : Fin 10, (coast (tick (strike s)) n.val).y = s.y) ∧
    (∀ n : Fin 17, (coast (tick (strike s)) n.val).phase ≠ .landed) ∧
    (coast (tick (strike s)) 10).y = 120 ∧
    (coast (tick (strike s)) 13).y = 124 ∧
    (coast (tick (strike s)) 15).y = 132 ∧
    coast (tick (strike s)) 17 = landing := by
  simp only [strike]
  rcases h with h | h <;> rw [h] <;> decide

/-- A hit on the first step can force landing now or on the next update.
A hit after the animation leaves the new timer at zero for one row. -/
theorem hit_order :
    tick (hit launch) = landing ∧
    hit (tick launch) = ⟨.jumping, 0, 0, 132⟩ ∧
    tick (hit (tick launch)) = landing ∧
    (coast launch 2).y = 124 := by decide

private abbrev Row := Nat → UInt8

/-- Use the prior row and the current pad for the airborne attack decision.
The observed attack flag on the new row is an output. -/
private def attacks (s : State) (r : Row) (pad : UInt8) : Bool :=
  s.phase == .jumping && 4 ≤ s.step && s.step < 6 &&
    Jump.dispatch (r 0x36f) (r 0x36e) (r 0x69) (r 0x68) (r 0x38f) &&
    r 0x23 == 0 && r 0x496 == 0 && r 0x373 == 0 && r 0x374 == 0 && r 0x7d == 0 &&
    (Jump.fresh (pad &&& 1 != 0) (r 0x36b &&& 128 != 0) ||
     Jump.fresh (pad &&& 2 != 0) (r 0x36b &&& 64 != 0))

private def observed (r : Row) : State :=
  let phase := if r 0x69 &&& 4 == 0 then Phase.landed
    else if r 0x69 &&& 0x30 != 0 then .attacking else .jumping
  ⟨phase, (r 0x68).toNat, (r 0x21).toNat, (r 0xb6).toNat⟩

/-- Run on the digest-checked QuickNES streams in Physics/Check.lean.
Take launch and nonlethal damage events from the trace. Never reseed the
animation state inside an arc. Use the pending-hit byte to infer the
order when damage and animation occur in the same frame. -/
def checkTrace (pads ram : ByteArray) : IO String := do
  unless ram.size == pads.size * 2048 do
    throw <| IO.userError "jump check needs one 2,048-byte RAM row per input"
  let row (i : Nat) : Row := fun offset => ram[2048 * i + offset]!
  let mut s := landing
  let mut plain := landing
  let mut unharmed := landing
  let mut jumps := 0
  let mut samples := 0
  let mut strikes := 0
  let mut losses := 0
  let mut early := 0
  let mut plainMiss := 0
  let mut unharmedMiss := 0
  for i in [1:pads.size] do
    let prev := row (i - 1)
    let now := row i
    let frame := i + 1
    let active := prev 0x50 == 1 && prev 0x51 == 2
    if s.phase == .landed && (!active || now 0x69 &&& 4 == 0) then continue
    unless active && prev 0x366 == 0 && prev 0x367 == 0 && now 0x4a6 ≤ prev 0x4a6 &&
        prev 0x4a6 ≤ 48 do
      throw <| IO.userError s!"frame {frame}: expected an unfrozen, nonlethal jump update"
    if s.phase == .landed then
      unless prev 0x69 &&& 4 == 0 && prev 0xb6 == 135 && pads[i]! &&& 16 != 0 &&
          prev 0x4a6 == now 0x4a6 do
        throw <| IO.userError s!"frame {frame}: expected Up and a launch from Y = 135 px"
      jumps := jumps + 1
      s := launch
      plain := launch
      unharmed := launch
    else
      if attacks s prev pads[i]! then
        strikes := strikes + 1
        s := strike s
        unharmed := strike unharmed
      plain := tick plain
      unharmed := tick unharmed
      if now 0x4a6 < prev 0x4a6 then
        losses := losses + 1
        s := if now 0x496 == 0 then tick (hit s) else hit (tick s)
      else
        s := tick s
    let actual := observed now
    unless s == actual do
      throw <| IO.userError s!"frame {frame}, jump {jumps}: expected {repr s}, saw {repr actual}"
    samples := samples + 1
    if plain.y != actual.y then plainMiss := plainMiss + 1
    if unharmed.y != actual.y then unharmedMiss := unharmedMiss + 1
    if s.phase == .landed && unharmed.phase != .landed then early := early + 1
  unless jumps == 44 && s.phase == .landed && plainMiss > 0 && unharmedMiss > 0 do
    throw <| IO.userError s!"expected 44 complete jumps and both negative controls to disagree, \
      saw {jumps} jumps ending in {repr s.phase}, {plainMiss} and {unharmedMiss} Y differences"
  return s!"{jumps} jumps, {samples} vertical states, {strikes} strikes, {losses} health drops, " ++
    s!"{early} early landings, {plainMiss} plain-jump and {unharmedMiss} no-damage Y errors"

end Lemurs.NES.Games.KungFu.Physics.Arc
