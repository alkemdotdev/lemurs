import Lemurs.NES.Games.KungFu.Physics.Camera
import Lemurs.NES.Games.KungFu.Physics.Geometry
import Lemurs.NES.Games.KungFu.Physics.Arc

/-! US 1P Game A, first tower. See Decomp/Knife.md for the call order and trace domain.
The thrower and the projectile in the same slot have separate lifetimes. -/
namespace Lemurs.NES.Games.KungFu.Physics.Knife

inductive Body where
  | standing
  | crouching
  | jumping (reversed : Bool) (phase : Fin 10)
  deriving Repr

/-- The two Y probes at $C0A2 are tested in this order, even though the second is smaller.
The same comparison also handles the reversed horizontal bounds of one jump direction. -/
private def overlaps (first last lo hi : Int) : Bool :=
  if first < lo then last ≥ lo else first == lo || first ≤ hi

private def airBounds (phase : Fin 10) : Int × Int :=
  match phase.val with
  | 0 | 9 => (143, 178)
  | 1 | 8 => (138, 175)
  | 2 | 7 => (134, 172)
  | 3 | 6 => (130, 168)
  | 4 => (124, 160)
  | _ => (127, 164)

private def vertical (low : Bool) (bounds : Int × Int) : Bool :=
  let y := if low then 168 else 144
  overlaps (y+7) (y+4) bounds.1 bounds.2

/-- Screen positions in pixels, away from byte wrap. Test after Thomas moves but before
the knife moves. The position of a new knife already includes the 8 px release offset. -/
def contact (body : Body) (player knife : Int) (low : Bool) : Bool :=
  let across := overlaps (knife+3) (knife+5)
  match body with
  | .standing => across (player-5) (player+5) && vertical low (146, 189)
  | .crouching => across (player-5) (player+5) && vertical low (156, 184)
  | .jumping reversed phase =>
    across player (if reversed then player-4 else player+4) && vertical low (airBounds phase)

theorem standing_iff (p x : Int) (low : Bool) :
    contact .standing p x low = true ↔ p - 10 ≤ x ∧ x ≤ p + 2 := by
  cases low <;> simp [contact, vertical, overlaps] <;> split <;> omega

theorem crouching_iff (p x : Int) (low : Bool) :
    contact .crouching p x low = true ↔ low = true ∧ p - 10 ≤ x ∧ x ≤ p + 2 := by
  cases low <;> simp [contact, vertical, overlaps] <;> split <;> omega

private theorem vertical_iff (low : Bool) (phase : Fin 10) :
    vertical low (airBounds phase) = true ↔ low = false ∨ phase.val ≤ 1 ∨ phase.val ≥ 8 := by
  revert low phase
  decide

/-- High knives reach every jump phase. The low knife misses the middle six phases.
When the jump bounds run backwards, equality still counts at the first endpoint. -/
theorem jump_iff (p x : Int) (low reversed : Bool) (phase : Fin 10) :
    contact (.jumping reversed phase) p x low = true ↔
      (p - 5 ≤ x ∧ x ≤ if reversed then p - 3 else p + 1) ∧
      (low = false ∨ phase.val ≤ 1 ∨ phase.val ≥ 8) := by
  simp only [contact, Bool.and_eq_true, vertical_iff]
  apply and_congr_left
  intro _
  cases reversed <;> simp [overlaps] <;> split <;> omega

/-- Game A damage for a live player with ordinary health and no special death handling.
The lethal response explicitly stores 255 at $C52E. Zero health still survives. -/
def damage (health : Nat) : Nat := if health < 12 then 255 else health - 12

structure Shot where
  x : UInt8
  fraction : UInt8
  right : Bool
  low : Bool
  deriving Repr

/-- At $C05E the first speed tier advances 2 + 32/256 px. Scroll has the opposite
sign to the camera displacement. Byte wrap and the $F8 removal check happen last. -/
def fly (s : Shot) (scroll : Int) : Shot :=
  let speed : Int := 2 + (s.fraction.toNat + 32) / 256
  let dx := if s.right then speed else -speed
  { s with x := ((s.x.toNat + dx + scroll) % 256).toNat.toUInt8, fraction := s.fraction + 32 }

inductive Result where
  | flying (shot : Shot)
  | hit (health : Nat)
  | gone
  deriving Repr

def step (s : Shot) (scroll player : Int) (body : Body) (health : Nat) : Result :=
  if contact body player s.x.toNat s.low then .hit (damage health)
  else
    let next := fly s scroll
    if next.x ≥ 248 then .gone else .flying next

/-- Skim on frames 7,355 and 7,356. Moving the knife before testing gives an early hit. -/
theorem edge_control :
    let jump := Body.jumping false 0
    let before : Shot := ⟨130, 160, false, false⟩
    let after := fly before 1
    contact jump 128 before.x.toNat false = false ∧ after.x = 129 ∧
    contact jump 128 after.x.toNat false = true ∧ damage 13 = 1 := by decide

theorem stairs_control :
    contact .standing 17 20 false = false ∧ contact .standing 16 18 false = true ∧
    damage 1 = 255 ∧ damage 12 = 0 ∧ damage 11 = 255 := by decide

/-- Kind 2, prior post-frame state. The walk and throw timers use different clocks.
The origin bit fixes which way the actor throws even when retreating. -/
structure Thrower where
  x : Nat
  fraction : Nat
  right : Bool
  pose : Nat
  timer : Nat
  cooldown : Nat
  atWall : Bool
  count : Nat
  backedOff : Bool
  deriving BEq, Repr

structure Scene where
  fromLeft : Bool
  visible : Bool
  struck : Bool
  occupied : Bool
  distance : Nat
  slowTick : Bool
  low : Bool
  delay : Nat

/-- Floor 1 or 3, before a wall wrap. Each walking update advances 1 + 136/256 px. -/
private def walk (a : Thrower) : Thrower :=
  let stop := if a.right then a.x ≥ 1776 else a.x < 74
  let f := a.fraction + 136
  let dx := 1 + f / 256
  let pose := if a.pose < 2 then a.pose else 0
  let next := if a.timer == 0 then 1 - pose else pose
  { a with
    x := if stop then a.x else if a.right then a.x + dx else a.x - dx
    fraction := if stop then a.fraction else f % 256
    atWall := stop
    timer := if a.timer == 0 then 7 else a.timer
    pose := if stop then 0 else next }

private def windUp (a : Thrower) (s : Scene) : Thrower :=
  if s.occupied then { a with pose := 2 }
  else { a with right := s.fromLeft, pose := if s.low then 5 else 3, timer := 14 }

/-- The first shot's cooldown can send the thrower away from Thomas. Once the gap has
reached 81 px, the flag changes what happens on the return trip. Distances are cached
bytes, so 80 denotes a gap of 81 px only in the ordinary non-wrapping range. -/
private def approach (a : Thrower) (s : Scene) : Thrower :=
  if a.atWall then
    if a.cooldown == 0 then windUp a s else { a with pose := 0, right := s.fromLeft }
  else if s.distance ≥ 128 then walk a
  else if s.distance ≥ 80 then
    walk { a with right := s.fromLeft, backedOff := a.count == 1 || a.backedOff }
  else if s.distance < 11 then walk { a with right := !s.fromLeft, cooldown := 15 }
  else if s.distance < 74 && a.cooldown != 0 &&
      (a.count == 0 || (a.count == 1 && a.backedOff)) then
    walk { a with right := !s.fromLeft }
  else
    let clear := s.distance ≥ 74 || a.cooldown != 0
    let b := if clear && a.count != 1 then { a with backedOff := false } else a
    if b.cooldown == 0 then windUp b s
    else if b.right == s.fromLeft then { b with pose := 0 }
    else walk b

/-- Both clocks tick before the actor runs. Stair entry disables actor slot 0 early.
The shot loop still runs. A fresh impact flag has priority over the distance check. -/
def act (prior : Thrower) (s : Scene) (disabled : Bool) : Thrower :=
  let a := { prior with
    timer := prior.timer - 1
    cooldown := if s.slowTick then prior.cooldown - 1 else prior.cooldown }
  if disabled then a
  else if !s.visible then walk a
  else if s.struck then windUp a s
  else if a.pose < 3 then approach a s
  else if a.timer != 0 then a
  else if a.pose == 3 || a.pose == 5 then { a with pose := a.pose + 1, timer := 14 }
  else if a.count == 3 then { a with pose := 0, count := 0, cooldown := 15, right := !a.right }
  else { a with pose := 2, count := a.count + 1, cooldown := s.delay }

/-- A transition into pose 4 or 6 creates a knife using the old screen coordinate.
A new shot is already eligible to hit in this update. -/
def release (a b : Thrower) (screen fraction : UInt8) : Option Shot :=
  if a.pose != b.pose && (b.pose == 4 || b.pose == 6) then
    some ⟨if b.right then screen + 8 else screen - 8, fraction, b.right, b.pose == 6⟩
  else none

/-- Through uninterrupted visible wind-up updates, the last timer tick releases the
knife. Counting starts at 14 on the wind-up row. A fresh strike can restart that clock. -/
theorem release_iff (a : Thrower) (s : Scene) (screen fraction : UInt8)
    (ready : a.pose = 3 ∨ a.pose = 5) (seen : s.visible) (clean : s.struck = false) :
    (release a (act a s false) screen fraction).isSome = true ↔ a.timer ≤ 1 := by
  by_cases tick : a.timer - 1 = 0
  · rcases ready with h | h <;> simp [act, release, h, tick, seen, clean] <;> omega
  · rcases ready with h | h <;> simp [act, release, h, tick, seen, clean] <;> omega

theorem windup_control :
    let actor : Thrower := ⟨696, 0, true, 0, 0, 15, false, 1, false⟩
    let scene : Scene := ⟨true, true, true, false, 26, false, false, 9⟩
    (act actor scene false).pose = 3 ∧
    (act actor { scene with struck := false } false).pose = 0 ∧
    (act actor { scene with occupied := true } false).pose = 2 := by decide

/-- Outside the grounded horizontal range the collision decision needs no animation data. -/
theorem envelope (body : Body) (p x : Int) (low : Bool) (h : contact body p x low) :
    contact .standing p x low := by
  rw [standing_iff]
  cases body with
  | standing => exact (standing_iff ..).mp h
  | crouching => exact ((crouching_iff ..).mp h).2
  | jumping rev phase =>
    have near := ((jump_iff ..).mp h).1
    cases rev <;> simp at near <;> omega

private abbrev Row := Nat → UInt8

private def world (r : Row) (i : Nat) : UInt16 :=
  (r (0xce+i)).toUInt16 + 256 * (r (0xdf+i)).toUInt16

private def actor (r : Row) (i : Nat) : Thrower :=
  ⟨(world r i).toNat, (r (0x498+i)).toNat, r (0xc0+i) != 0,
    (r (0xb7+i)).toNat, (r (0x2b+i)).toNat, (r (0x3f+i)).toNat,
    r (0x3e4+i) != 0, (r (0x3f0+i)).toNat, r (0x3f4+i) != 0⟩

/-- The shift at $833B–$8359 runs before the actor. Only the first two bytes matter. -/
private def scene (r : Row) (i : Nat) : Scene :=
  let a := r 0x18
  let b := r 0x19
  let first := (a >>> 1) ||| (((a ^^^ b) &&& 2) <<< 6)
  let second := (b >>> 1) ||| (a <<< 7)
  let delay := match second &&& 3 with
    | 0 => 9 | 1 => 11 | 2 => 17 | _ => 13
  ⟨r (0x80+i) &&& 2 != 0, r (0x9f+i) == 1, r (0x490+i) != 0, r (0x3ec+i) != 0,
    (r (0x4dc+i)).toNat, r 0x20 == 0, first < r 0x383, delay⟩

/-- Both observed floors go left. Compute this frame's screen X and scroll from prior RAM. -/
private def movement (r : Row) : Int × Int × Bool :=
  let prior := match r 0x67 with
    | 1 => some Walk.Direction.right
    | 2 => some Walk.Direction.left
    | _ => none
  let move := Geometry.permitted prior (world r 6) (fun i => world r i.val)
    (fun i => r (0x87+i.val))
  let (_, dx) := Walk.step move (r 0x49e)
  let old := Camera.normalize .left ((r 0x12).toNat + 256 * (r 0x65).toNat)
    (128 - (r 0x94).toNat)
  let (next, stairs) := Camera.step old dx
  (128 - next.offset, old.scroll - next.scroll, stairs)

/-- Specialize animation only for the near passes in these recordings. Reject an unmodeled
attack, turn, grip or recovery here. With no horizontal overlap, envelope suffices. -/
private def bodyAtTest (r : Row) (pad : UInt8) (frame : Nat) : IO Body := do
  unless r 0x23 == 0 && r 0x496 == 0 && r 0x373 == 0 && r 0x374 == 0 &&
      r 0x7d == 0 && pad &&& 0xaf == 0 && (r 0x69 == 4 || r 0x69 == 0) do
    throw <| IO.userError s!"frame {frame}: expected a leftward walk or unarmed jump"
  let sent := Jump.dispatch (r 0x36f) (r 0x36e) (r 0x69) (r 0x68) (r 0x38f)
  let phase := if r 0x69 == 4 then
      Arc.tick ⟨.jumping, (r 0x68).toNat, (r 0x21).toNat, (r 0xb6).toNat⟩
    else if sent && pad &&& 16 != 0 && r 0x36a == 0 then Arc.launch
    else Arc.landing
  if phase.phase == .landed then return .standing
  if h : phase.step < 10 then return .jumping false ⟨phase.step, h⟩
  throw <| IO.userError s!"frame {frame}: invalid predicted jump step {phase.step}"

private def check (frame i : Nat) (field : String) (expected actual : Nat) : IO Unit := do
  unless expected == actual do
    throw <| IO.userError s!"frame {frame}, slot {i}, {field}: expected {expected}, saw {actual}"

/-- One-step predictions on post-frame rows, for callers that pin both digests.
The next row is only read for comparisons. Check inactive slots too, so an unpredicted
release cannot pass simply because the thrower never entered the model. -/
def checkTrace (pads ram : ByteArray) : IO String := do
  unless pads.size > 1 && ram.size == 2048 * pads.size do
    throw <| IO.userError s!"expected complete rows for {pads.size} pads, saw {ram.size} bytes"
  let row (n : Nat) : Row := fun offset => ram[2048*n + offset]!
  let mut actors := 0
  let mut launches := 0
  let mut flights := 0
  let mut hits := 0
  let mut instant := 0
  let mut early := 0
  for n in [1:pads.size] do
    let r := row (n-1)
    if r 0x50 != 1 || r 0x51 != 2 then continue
    let next := row n
    let frame := n+1
    for i in [0:4] do
      let active := r (0x87+i) == 2 && r (0x80+i) != 0 && r (0x4a0+i) < 128
      let flag := r (0x3ec+i)
      if !active && flag == 0 then
        check frame i "no shot" 0 (next (0x3ec+i)).toNat
        continue
      unless (r 0x5f == 0 || r 0x5f == 2) && r 0xbe == 0 && r 0x53 == 0 &&
          r 0x366 == 0 && r 0x367 == 0 && r 0x4a6 ≤ 48 && r 0x537 == 0 do
        throw <| IO.userError s!"frame {frame}: expected unfrozen first-tower Game A play"
      let (player, scroll, stairs) := movement r
      check frame i "screen X" player.toNat (next 0x94).toNat
      check frame i "mode" (if stairs then 3 else 2) (next 0x51).toNat
      let mut shot := none
      if active then
        let a := actor r i
        let b := act a (scene r i) (i == 0 && stairs)
        let actual := actor next i
        unless b == actual do
          throw <| IO.userError s!"frame {frame}, thrower {i}: expected {repr b}, saw {repr actual}"
        actors := actors + 1
        shot := release a b (r (0x8e+i)) (r (0x3ad+i))
        if shot.isSome then launches := launches + 1
      if flag != 0 then
        unless shot.isNone && (flag == 1 || flag == 17) do
          throw <| IO.userError s!"frame {frame}, slot {i}: conflicting shot or flag {flag}"
        shot := some (Shot.mk (r (0x3d4+i)) (r (0x3ad+i)) (flag == 17) (r (0x3d0+i) == 168))
      let some s := shot | do
        check frame i "inactive" 0 (next (0x3ec+i)).toNat
        continue
      flights := flights + 1
      let near := contact .standing player s.x.toNat s.low
      let nearAfter := contact .standing player (fly s scroll).x.toNat s.low
      let body ← if near || nearAfter then bodyAtTest r pads[n]! frame else pure .standing
      check frame i "height" (if s.low then 168 else 144) (next (0x3d0+i)).toNat
      match step s scroll player body (r 0x4a6).toNat with
      | .hit health =>
        hits := hits + 1
        if flag == 0 then instant := instant + 1
        check frame i "hit flag" 0 (next (0x3ec+i)).toNat
        check frame i "impact X" s.x.toNat (next (0x3d4+i)).toNat
        check frame i "impact fraction" 0 (next (0x3ad+i)).toNat
        check frame i "health" health (next 0x4a6).toNat
        check frame i "movement reset" 0 (next 0x67).toNat
      | .gone => check frame i "removed" 0 (next (0x3ec+i)).toNat
      | .flying moved =>
        check frame i "flight flag" (if s.right then 17 else 1) (next (0x3ec+i)).toNat
        check frame i "knife X" moved.x.toNat (next (0x3d4+i)).toNat
        check frame i "knife fraction" moved.fraction.toNat (next (0x3ad+i)).toNat
        -- Negative control: moving first turns these misses into hits.
        if contact body player moved.x.toNat s.low then
          early := early + 1
  return s!"{actors} thrower updates, {launches} releases, {flights} knife checks, " ++
    s!"{hits} hits ({instant} on release), {early} false positives if moved first"

end Lemurs.NES.Games.KungFu.Physics.Knife
