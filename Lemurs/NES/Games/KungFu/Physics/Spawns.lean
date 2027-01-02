import Std

/-! Enemy groups on the first tour of one-player Game A, US NTSC. -/
namespace Lemurs.NES.Games.KungFu.Physics.Spawns

/-- Pack $18 first, most significant byte first. The new high bit combines
bit 1 of $18 with bit 1 of $19. The group routine reads the shifted state. -/
def randomStep (r : UInt64) : UInt64 :=
  let feedback := ((r >>> 57) ^^^ (r >>> 49)) &&& 1
  (r >>> 1) ||| (feedback <<< 63)

structure Clock where
  gap : Nat
  rest : Nat
  deriving Repr, BEq

/-- The global timer ticks before the group routine. The local timer ticks
only when the routine gets past the boss and global timer gates. -/
def wait (c : Clock) (held : Bool) : Option Clock :=
  if held || c.gap > 1 then some ⟨c.gap - 1, c.rest⟩
  else if c.rest > 0 then some ⟨0, c.rest - 1⟩
  else none

/-- Number of calls that must pass before the next group decision. -/
def debt (c : Clock) := c.gap - 1 + c.rest

theorem ready (c : Clock) : wait c false = none ↔ debt c = 0 := by
  unfold wait debt
  repeat' split <;> simp_all <;> omega

/-- Boss interruptions cannot shorten the delay, even on the last gap tick. -/
theorem no_early_decision (holds : List Bool) (c : Clock) (h : holds.length ≤ debt c) :
    (holds.foldlM wait c).isSome := by
  induction holds generalizing c with
  | nil => rfl
  | cons b bs ih =>
    simp only [List.length_cons, debt] at h
    have next : ∃ c', wait c b = some c' ∧ bs.length ≤ debt c' := by
      unfold wait
      split
      · exact ⟨_, rfl, by simp only [debt]; omega⟩
      split
      · rename_i hg _
        simp at hg
        exact ⟨_, rfl, by simp only [debt]; omega⟩
      · rename_i hg _
        simp at hg
        omega
    obtain ⟨c', hw, h'⟩ := next
    simpa [List.foldlM_cons, hw] using ih c' h'

/-- The bound is tight with the boss gate open throughout. -/
theorem uninterrupted (n : Nat) (c : Clock) (h : n = debt c) :
    ((List.replicate n false).foldlM wait c).bind (fun d => wait d false) = none := by
  induction n generalizing c with
  | zero => exact (ready c).mpr h.symm
  | succ n ih =>
    rw [List.replicate_succ, List.foldlM_cons]
    have next : ∃ c', wait c false = some c' ∧ n = debt c' := by
      unfold wait
      simp only [Bool.false_or, decide_eq_true_eq, debt] at *
      split
      · exact ⟨_, rfl, by simp only; omega⟩
      split
      · exact ⟨_, rfl, by simp only; omega⟩
      · omega
    obtain ⟨c', hw, h'⟩ := next
    simpa [hw] using ih c' h'

structure Group where
  clock : Clock
  remaining : Nat
  tempo : Nat
  pattern : Nat
  deriving Repr, BEq

structure Arrival where
  slot : Fin 4
  right : Bool
  kind : Nat
  deriving Repr, BEq

/-- Observations at dispatch, after walking and actor updates. -/
structure Scene where
  floor : Fin 5
  held : Bool
  sector : Nat
  recent : Bool
  facing : Bool
  scroll : Nat
  random : UInt64
  slot : Option (Fin 4)
  permitted : Bool → Bool
  knifeDue : Bool → Bool

def Scene.edge (s : Scene) (right : Bool) : Bool :=
  let east := s.floor.val % 2 == 1
  s.permitted right && if right then s.scroll < (if east then 960 else 1376)
    else s.scroll ≥ (if east then 160 else 640)

/-- Read the floor and cadence tables from the caller's cartridge by CPU address. -/
def step (read : Nat → Nat) (s : Scene) (g : Group) : Group × Option Arrival := Id.run do
  if let some c := wait g.clock s.held then return ({g with clock := c}, none)
  let idle := {g with clock := ⟨0, 0⟩}
  let cell := fun offset => read (0xa2f6 + 74 * s.floor.val + min 74 (s.sector + offset))
  if g.remaining == 0 then
    let rule := cell 0
    if rule &&& 4 != 0 then return (idle, none)
    let tempo := (if rule % 4 == 0 then 0 else 16) + (s.random.toNat >>> 32 &&& 12)
    let count := if s.floor.val < 2 then 3 else 4
    return (⟨idle.clock, count, tempo, rule / 8 % 8⟩, none)
  let some slot := s.slot | return (idle, none)
  let n := g.remaining - 1
  let pattern := if s.recent then g.pattern else 2
  let preferred := s.facing != (read (0xa2d4 + 4 * pattern + n) % 2 == 1)
  let right := if s.edge preferred then preferred else !preferred
  unless s.edge right do return (idle, none)
  let species := cell right.toNat / 64
  let bit := (s.random.toNat >>> (56 - 8 * slot.val)) % 2
  let kind := if s.knifeDue right then 2 else if species ≥ 2 then bit else species
  let gap := if s.recent then read (0xa2b4 + g.tempo + n) else 56
  let rest := if n == 0 then 48 + read (0xa2a0 + 4 * s.floor.val) else 0
  return (⟨⟨gap, rest⟩, n, g.tempo, g.pattern⟩, some ⟨slot, right, kind⟩)

/-- Highest free slot wins. Boss and projectile slots are outside this scan. -/
def allocate (free : Fin 4 → Bool) : Option (Fin 4) :=
  [3, 2, 1, 0].find? free

theorem full (free : Fin 4 → Bool) : allocate free = none ↔ ∀ i, free i = false := by
  simp only [allocate, List.find?_eq_none, Bool.not_eq_true]
  exact ⟨fun h i => h i (by revert i; decide), fun h i _ => h i⟩

/-- A known higher vacancy rules out every lower slot. -/
theorem highest (free : Fin 4 → Bool) (i : Fin 4) (h : allocate free = some i) :
    free i ∧ ∀ j, free j → j ≤ i := by
  simp only [allocate, List.find?_cons] at h
  repeat' split at h
  all_goals simp_all
  all_goals intro j
  all_goals have : j = 0 ∨ j = 1 ∨ j = 2 ∨ j = 3 := by revert j; decide
  all_goals rcases this with rfl | rfl | rfl | rfl <;> first | decide | simp_all | omega

private abbrev Row := Nat → Nat

private def randomWord (p : Row) : UInt64 :=
  (List.range 8).foldl (fun r i => (r <<< 8) ||| (p (0x18 + i)).toUInt64) 0

private def group (p : Row) : Group :=
  ⟨⟨p 0x33, p 0x4a⟩, p 0x75, p 0x76, p 0x77⟩

/-- Projection for the two recordings. The only high-Y falls near removal
have reached terminal velocity. Active ordinary enemies and spent hazards
can also be culled when their stored screen column leaves the margins. -/
private def freeSlot (p : Row) (i : Nat) : Bool :=
  let status := p (0x80 + i)
  let kind := p (0x87 + i)
  let x := p (0x8e + i)
  if status % 2 == 0 then true
  else if p (0x4a0 + i) ≥ 128 then p (0x486 + i) ≥ 22 && p (0xb0 + i) + 4 ≥ 216
  else (kind < 2 || (kind == 10 && p 0x3cf == 0)) && status &&& 4 == 0 &&
    p (0x9f + i) != 1 && 40 ≤ x && x < 216

private def scene (p q : Row) (floor : Fin 5) (random : UInt64) : Scene :=
  let page := p 0xa4
  let near := page == 1 || (page == 0 && p 0x93 ≥ 208) || (page == 2 && p 0x93 < 48)
  let held := p 0x39b != 0 || (p 0x7e != 0 && near && !freeSlot p 5)
  let last := p 0x387
  let waiting := p (0x9f + last) != 1 && !freeSlot p last
  let allowed := fun (right : Bool) => !waiting && p 0x380 &&& (if right then 1 else 2) == 0
  let knife := fun (right : Bool) => (floor != 4 || q 0x65 ≥ 2) &&
    p (if right then 0x37e else 0x37f) == 1
  ⟨floor, held, q 0x74, q 0x3b != 0, q 0x69 % 2 == 1, 256 * q 0x65 + q 0x12,
    random, allocate (fun i => freeSlot p i.val), allowed, knife⟩

private def check {α : Type} [BEq α] [Repr α] (frame : Nat) (what : String) (want got : α) :
    IO Unit := do
  unless want == got do
    throw <| IO.userError s!"frame {frame}, {what}: expected {repr want}, saw {repr got}"

/-- Call after validating both streams and, if supplied, the complete iNES file.
The schedule uses the new player pose, camera and movement counters as inputs. -/
def checkTrace (pads ram : ByteArray) (rom : Option ByteArray := none) : IO String := do
  let row (i : Nat) : Row := fun a => ram[2048 * i + a]!.toNat
  let mut active := 0
  let mut ordinary := 0
  let mut arms := 0
  let mut arrivals := 0
  let mut stale := 0
  let mut reused := 0
  for i in [1:pads.size] do
    let p := row (i - 1)
    if p 0x50 != 1 || p 0x51 != 2 then continue
    let q := row i
    let f := i + 1
    let random := randomStep (randomWord p)
    check f "random state $18–$1f" random (randomWord q)
    active := active + 1
    if p 0x5a != 0x3e || p 0x5b != 0xa9 then continue
    ordinary := ordinary + 1
    let some floor := if h : p 0x5f < 5 then some (⟨p 0x5f, h⟩ : Fin 5) else none
      | throw <| IO.userError s!"frame {i}: invalid floor {p 0x5f}"
    check i "first tour and difficulty" [0, 0, 0] [p 0x5e, p 0x6b, p 0xbe]
    for slot in [0, 1, 2, 3, 5] do
      if p (0x80 + slot) % 2 == 1 && p (0x4a0 + slot) ≥ 128 && p (0xb0 + slot) ≥ 212 then
        check i s!"slot {slot} terminal fall" 23 (p (0x486 + slot))
    let s := scene p q floor random
    let a := group p
    let b := group q
    let mut event := none
    if let some c := wait a.clock s.held then
      check f "waiting group" {a with clock := c} b
    else if a.remaining == 0 then
      if b.remaining != 0 then
        arms := arms + 1
        check f "group size" (if floor.val < 2 then 3 else 4) b.remaining
        check f "cadence bits" (random.toNat >>> 32 &&& 12) (b.tempo &&& 12)
        if p 0x1b &&& 12 != b.tempo &&& 12 then stale := stale + 1
    else if let some slot := s.slot.filter (fun _ => s.edge false || s.edge true) then
      arrivals := arrivals + 1
      let k := slot.val
      if p (0x80 + k) % 2 == 1 then reused := reused + 1
      check f "slot $0387" k (q 0x387)
      check f "remaining $75" (a.remaining - 1) b.remaining
      let right := q (0xc0 + k) == 0
      let kind := q (0x87 + k)
      check f "allowed edge" true (s.edge right)
      check f "knife replacement" (s.knifeDue right) (kind == 2)
      check f "arrival X" (if right then s.scroll + 266 else s.scroll - 10)
        (q (0xce + k) + 256 * q (0xdf + k))
      check f "arrival Y" 135 (q (0xb0 + k))
      event := some (Arrival.mk slot right kind)
    else
      check f "blocked group" {a with clock := ⟨0, 0⟩} b
    if let some image := rom then
      let read := fun addr => image[16 + (addr - 0x8000)]!.toNat
      let (next, spawn) := step read s a
      check f "group $33/$4a/$75–$77" next b
      check f "arrival" spawn event
  if stale == 0 || reused == 0 then throw <| IO.userError "expected stale cadence and slot errors"
  let mode := if rom.isSome then "US tables" else "without tables"
  return s!"{active} random steps, {ordinary} group calls ({mode}), {arms} groups, " ++
    s!"{arrivals} arrivals, {reused} reused slots, {stale} stale cadence errors"

end Lemurs.NES.Games.KungFu.Physics.Spawns
