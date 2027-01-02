import Lemurs.NES.Games.KungFu.Physics.Boss

/-! A lower bound on stopped walks in a first-loop Wizard fight. Count a
walk at $87D2, before the input call, the collision test and animation.
This is a relaxation for ordinary ground attacks. Assume a live
slot 5 Wizard, no unrelated health writes, no timer shortcuts, and a
return to free movement before the stairs. Relating every NES input to
this projection, or forcing this fight on every route, remains open. -/
namespace Lemurs.NES.Games.KungFu.Route.Wizard
open Physics

/-- The slot 5 guard at $C27C accepts only attack kind 2. The hit flag at
$C295 permits only the first successful contact of a live punch. -/
theorem low_only (x y : Int) (action : Nat) (player : Int) (right : Bool)
    (move : Option Boss.Move) (s : Boss.State)
    (hit : (Boss.strike .wizard x y action player right move s).1 = .hit) :
    move = some .lowPunch ∧ s.spent = false ∧
      (Boss.strike .wizard x y action player right move s).2.health = s.health - 13 := by
  cases move with
  | none => contradiction
  | some m =>
    by_cases connect : Boss.connects .wizard x y action player right m = true
    · cases m <;> cases h : s.spent <;> simp [Boss.strike, connect, h, Boss.damage] at hit ⊢
    · simp [Boss.strike, connect] at hit

/-- Only successful strikes subtract health. Allow arbitrary regeneration
between hits. A spent punch, other enemies and misses cannot lower this HP. -/
inductive Damage : Int → Nat → Int → Prop where
  | start (hp) : Damage hp 0 hp
  | heal {hp n now} (prior : Damage hp n now) (extra : Nat) :
      Damage hp n (now + extra)
  | hit {hp n x y action player right move} {s : Boss.State}
      (prior : Damage hp n s.health)
      (ok : (Boss.strike .wizard x y action player right move s).1 = .hit) :
      Damage hp (n + 1) (Boss.strike .wizard x y action player right move s).2.health

theorem health {hp n now} (d : Damage hp n now) : hp ≤ now + 13 * (n : Int) := by
  induction d with
  | start => simp
  | heal => omega
  | hit _ ok ih =>
    rw [(low_only _ _ _ _ _ _ _ ok).2.2]
    omega

theorem four {hits final} (d : Damage 48 hits final) (dead : final < 0) : 4 ≤ hits := by
  have := health d
  omega

/-- A projection of the input and animation phases onto stopped walks.
The clock need only advance for updates in the projection. Ignore any
movement between completed sequences. An extra stopped walk can stay
in its phase. The changed states model input suppression at $87D8. -/
inductive Phase where
  | free | duckChanged | ready | windup | extend
  | active (ticks : Nat) (spent : Bool)
  | stepChanged | repeatable
  | locked (timer : Nat)
  | airborne | landingChanged | request | released
  deriving DecidableEq, Repr

def advance (left : Nat) (spent : Bool) : Phase :=
  if left == 0 then .stepChanged else .active left spent

/-- `Tick instant before after stops hits`. Only count the walks that
cannot advance in this model. The first crouch can still move. An accepted
new low punch enters step 3 and loads step 2 for two ticks. A repeat
enters step 2 directly. Both reach step 1 for seven ticks ($A568, $A564,
$A87D, $9B8E). Collisions precede animation ($882B, $882E). We allow a
hit on either parity, ignore the enemy's geometry, and rearm the latch
for free between punches. Each of these relaxations favors Thomas.

Step 1 drops to step 0 before a repeat. The changed step blocks one
input call. The next call can repeat immediately. A grounded hit can cut
short any active tick. It sets $23 to 10 and
clears $67 ($A847). The next nine updates stay locked. At expiry allow
either a new punch or leaving the crouch. A jump out of step 0 may land
on the launch tick when `instant` is true ($C48B, $BDB5, $A8C4). The
walk carry from $A80D has expired by then. Require the landing or stance
change to suppress one input call before Thomas can request a walk.
An ordinary release that takes longer may use the same short path. -/
inductive Tick (instant : Bool) : Phase → Phase → Nat → Nat → Prop where
  | extra (p) : Tick instant p p 1 0
  | down : Tick instant .free .duckChanged 0 0
  | settle : Tick instant .duckChanged .ready 1 0
  | press : Tick instant .ready .windup 1 0
  | delay : Tick instant .windup .extend 1 0
  | extend : Tick instant .extend (.active 7 false) 1 0
  | wait (k spent) : Tick instant (.active (k+1) spent) (advance k spent) 1 0
  | connect (k) : Tick instant (.active (k+1) false) (advance k true) 1 1
  | cancel (k spent) (timer : k < 7) :
      Tick instant (.active (k+1) spent) (.locked 10) 1 0
  | trade (k) (timer : k < 7) :
      Tick instant (.active (k+1) false) (.locked 10) 1 1
  | hold (k) : Tick instant (.locked (k+2)) (.locked (k+1)) 1 0
  | resume : Tick instant (.locked 1) .windup 1 0
  | stand : Tick instant (.locked 1) .landingChanged 1 0
  | skip : Tick instant .stepChanged .repeatable 1 0
  | again : Tick instant .repeatable (.active 7 false) 1 0
  | jump : Tick instant .repeatable .airborne 1 0
  | immediate (permitted : instant = true) : Tick instant .repeatable .landingChanged 1 0
  | land : Tick instant .airborne .landingChanged 1 0
  | inhibit : Tick instant .landingChanged .request 1 0
  | choose : Tick instant .request .released 1 0
  | restart : Tick instant .released .free 0 0

/-- A witness records consecutive, disjoint updates. The zero-cost edges
let a path discard unrelated movement, including the walk before Down. -/
inductive Window (instant : Bool) : Phase → Phase → Nat → Nat → Prop where
  | nil (p) : Window instant p p 0 0
  | snoc {p q r n h m k} (path : Window instant p q n h) (edge : Tick instant q r m k) :
      Window instant p r (n + m) (h + k)

/-- Count a successful punch as nine stopped updates. A negative balance
means the hit has already occurred and recovery still owes some of them. -/
def credit (instant : Bool) : Phase → Int
  | .free | .duckChanged => 0
  | .ready => 1
  | .windup => 2
  | .extend => 3
  | .active n spent => 11 - (n : Int) - (if spent then 9 else 0)
  | .stepChanged => 2
  | .repeatable => 3
  | .locked n => 6 - (n : Int)
  | .airborne => 4
  | .landingChanged => if instant then 4 else 5
  | .request => if instant then 5 else 6
  | .released => if instant then 6 else 7

theorem tick_cost {instant p q n h} (e : Tick instant p q n h) :
    9 * (h : Int) + credit instant q ≤ n + credit instant p := by
  cases e
  case extra => omega
  case wait k spent => cases k <;> cases spent <;> simp [advance, credit] <;> omega
  case connect k => cases k <;> simp [advance, credit] <;> omega
  case cancel k spent timer => cases spent <;> simp [credit] <;> omega
  case trade k timer => simp [credit] <;> omega
  all_goals cases instant <;> simp_all [credit] <;> omega

theorem window_cost {instant p q n h} (w : Window instant p q n h) :
    9 * (h : Int) + credit instant q ≤ n + credit instant p := by
  induction w with
  | nil => simp
  | snoc _ edge ih =>
    have := tick_cost edge
    omega

/-- The stopped walks in the witness must belong to this crossing, and
the successful contacts must be the ones that lowered the Wizard's HP.
The last counted update can request movement. Actual progress can resume
only later. No statement here forces the player to fight the Wizard. -/
def Fight (instant : Bool) (stops : Nat) : Prop :=
  ∃ hits final, Damage 48 hits final ∧ final < 0 ∧ Window instant .free .released stops hits

abbrev Knockout := Fight true

theorem minimum {stops : Nat} (fight : Knockout stops) : 42 ≤ stops := by
  obtain ⟨_, _, d, dead, w⟩ := fight
  have := four d dead
  have bound := window_cost w
  simp [credit] at bound
  omega

theorem no_instant_landing {stops : Nat} (fight : Fight false stops) : 43 ≤ stops := by
  obtain ⟨_, _, d, dead, w⟩ := fight
  have := four d dead
  have bound := window_cost w
  simp [credit] at bound
  omega

/-- The caller must identify a distinct stopped update before the fight. -/
theorem with_entry {stops : Nat} (fight : Knockout stops) : 43 ≤ 1 + stops := by
  have := minimum fight
  omega

/-- Small witnesses check that the sharp bound comes from the transition
rules. These contacts use the real damage and collision function at a
16 px gap, but they need not occur at these times in the cartridge. -/
private theorem land_low {n hp} (prior : Damage 48 n hp) :
    Damage 48 (n+1) (hp-13) :=
  Damage.hit (x := 144) (y := 135) (action := 0) (player := 128)
    (right := true) (move := some .lowPunch) (s := { health := hp }) prior rfl

private theorem open_punch {i n h} (w : Window i .free .free n h) :
    Window i .free (.active 7 false) (n+4) h :=
  ((((w.snoc .down).snoc .settle).snoc .press).snoc .delay).snoc .extend

private theorem land_first {i n h} (w : Window i .free (.active 7 false) n h) :
    Window i .free .repeatable (n+8) (h+1) := by
  have a := (w.snoc (.connect 6)).snoc (.wait 5 true)
  have b := (a.snoc (.wait 4 true)).snoc (.wait 3 true)
  have c := (b.snoc (.wait 2 true)).snoc (.wait 1 true)
  exact (c.snoc (.wait 0 true)).snoc .skip

private theorem pad {i n h p start} (w : Window i start p n h) (k : Nat) :
    Window i start p (n+k) h := by
  induction k with
  | zero => exact w
  | succ _ ih => exact ih.snoc (.extra _)

private theorem rapid (i : Bool) : Window i .free .repeatable 39 4 := by
  have a := land_first (open_punch (i := i) (.nil .free))
  have b := land_first (a.snoc .again)
  have c := land_first (b.snoc .again)
  exact land_first (c.snoc .again)

/-- The minimum changes by one walk when an instantaneous landing is
excluded. No claim of cartridge reachability follows from these witnesses. -/
theorem sharp : Knockout 42 ∧ Fight false 43 ∧ ¬ Fight false 42 := by
  have hp : Damage 48 4 (-4) :=
    land_low (land_low (land_low (land_low (.start 48))))
  exact ⟨⟨4, -4, hp, by decide,
           (((rapid true).snoc (.immediate rfl)).snoc .inhibit).snoc .choose⟩,
         ⟨4, -4, hp, by decide,
           ((((rapid false).snoc .jump).snoc .land).snoc .inhibit).snoc .choose⟩,
         fun h => (by have := no_instant_landing h; omega)⟩

/-- The reference and the fireball variation share the first two punches
and the landing. Each projection begins immediately before row 9,840. -/
private theorem opening : Window false .free .free 34 2 := by
  have first := land_first (open_punch (i := false) (.nil .free))
  have second := ((pad first 6).snoc .again).snoc (.wait 6 false)
  have a := (second.snoc (.connect 5)).snoc (.wait 4 true)
  have b := (a.snoc (.wait 3 true)).snoc (.wait 2 true)
  have c := ((b.snoc (.wait 1 true)).snoc (.wait 0 true)).snoc .skip
  have landing := (pad ((pad c 2).snoc .jump) 1).snoc .land
  exact ((landing.snoc .inhibit).snoc .choose).snoc .restart

/-- Projection of the 3:30.287 recording. The 62 walks at x = 1,506 px
are frames 9,840–9,901 inclusive. Punch 2 lands on its second active
update. The jump on frame 9,869 lands on frame 9,871. The last incoming
hit interrupts punch 4 on frame 9,889, one update after the knockout. -/
theorem recorded : Fight false 62 := by
  have hp : Damage 48 4 (-3) :=
    land_low (land_low (land_low (.heal (land_low (.start 48)) 1)))
  refine ⟨4, -3, hp, by decide, ?_⟩
  have third := land_first (open_punch opening)
  have fourth := ((pad third 1).snoc .again).snoc (.connect 6)
  have lock := fourth.snoc (.cancel 5 true (by decide))
  have d := ((lock.snoc (.hold 8)).snoc (.hold 7)).snoc (.hold 6)
  have e := ((d.snoc (.hold 5)).snoc (.hold 4)).snoc (.hold 3)
  have f := ((e.snoc (.hold 2)).snoc (.hold 1)).snoc (.hold 0)
  exact ((f.snoc .stand).snoc .inhibit).snoc .choose

private theorem Window.append {i p q r a b c d}
    (x : Window i p q a b) (y : Window i q r c d) : Window i p r (a + c) (b + d) := by
  induction y with
  | nil => exact x
  | snoc _ edge ih =>
    rw [← Nat.add_assoc, ← Nat.add_assoc]
    exact ih.snoc edge

/-- In the fireball variation, the third punch connects on its second
active update and the last one on its first. A 9-frame separation of
the starts leaves 8 frames between hits. The four parts join at the
indicated poses, so the contacts fall on stops 41 and 49 out of 71. -/
theorem eight_apart :
    Window false .free (.active 6 false) 40 2 ∧
    Tick false (.active 6 false) (.active 5 true) 1 1 ∧
    Window false (.active 5 true) (.active 7 false) 7 0 ∧
    Tick false (.active 7 false) (.active 6 true) 1 1 ∧
    Window false (.active 6 true) .released 22 0 ∧ Fight false 71 := by
  have early : Window false .free (.active 6 false) 40 2 :=
    (open_punch (pad opening 1)).snoc (.wait 6 false)
  have third : Tick false (.active 6 false) (.active 5 true) 1 1 := .connect 5
  have gap : Window false (.active 5 true) (.active 7 false) 7 0 := by
    have a : Window false (.active 5 true) (.active 4 true) 1 0 :=
      (Window.nil _).snoc (.wait 4 true)
    have b := (a.snoc (.wait 3 true)).snoc (.wait 2 true)
    exact (((b.snoc (.wait 1 true)).snoc (.wait 0 true)).snoc .skip).snoc .again
  have fourth : Tick false (.active 7 false) (.active 6 true) 1 1 := .connect 6
  have release : Window false (.active 6 true) .released 22 0 := by
    have a : Window false (.active 6 true) (.active 4 true) 2 0 :=
      ((Window.nil _).snoc (.wait 5 true)).snoc (.wait 4 true)
    have b := (a.snoc (.wait 3 true)).snoc (.wait 2 true)
    have c := ((b.snoc (.wait 1 true)).snoc (.wait 0 true)).snoc .skip
    -- Ordinary recovery uses the short release path with 11 extra waits.
    exact ((((pad c 11).snoc .jump).snoc .land).snoc .inhibit).snoc .choose
  have hp : Damage 48 4 (-3) :=
    land_low (land_low (land_low (.heal (land_low (.start 48)) 1)))
  exact ⟨early, third, gap, fourth, release, 4, -3, hp, by decide,
    (((early.snoc third).append gap).snoc fourth).append release⟩

end Lemurs.NES.Games.KungFu.Route.Wizard
