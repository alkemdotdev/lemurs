namespace Dispatch

def code := mem 0x87b5 REPLACE_D_DISPATCH
def pollBus := mem 0x9019 REPLACE_D_POLL
def freshBus := mem 0xa587 REPLACE_D_FRESH

def atPC (pc : UInt16) (r : Registers) (s : Store) : Machine Store :=
  ⟨{r with pc}, s, false⟩

def saved (s : Store) := put (put s 0x36f (s 0x69)) 0x36e (s 0x68)

def oldPair (r : Registers) (s : Store) : Registers :=
  let x := s 0x36f
  let y := s 0x36e
  let p := withNZ (withNZ (withNZ (withNZ r.p x) y) (s 0x69)) (s 0x68)
  {r with x, y, a := s 0x68, p}

/-- X and Y retain the previous pose and step while RAM receives the current pair. -/
theorem save_exact (r : Registers) (s : Store) :
    run code (atPC 0x87b5 r s) 6 = atPC 0x87c5 (oldPair r s) (saved s) := by
  core_rfl

def poseReg (r : Registers) (s : Store) := compareReg r r.x (s 0x69)
def stepReg (r : Registers) (s : Store) := compareReg r r.y (s 0x68)

theorem poseBranch (r : Registers) (s : Store) :
    run code (atPC 0x87c5 r s) 2 =
      jump code 4 (atPC 0x87c9 (poseReg r s) s) (!(r.x == s 0x69)) := by
  rw [← compareEnd r r.x (s 0x69)]
  core_rfl

theorem stepBranch (r : Registers) (s : Store) :
    run code (atPC 0x87c9 r s) 2 =
      jump code 5 (atPC 0x87cd (stepReg r s) s) (r.y == s 0x68) := by
  rw [← compare_zero r r.y (s 0x68)]
  core_rfl

def checked (m : Machine Store) := (m.cpu.pc, m.jammed, m.bus)

def count (r : Registers) (s : Store) : Nat :=
  if r.x == s 0x69 then (if r.y == s 0x68 then 4 else 6) else 4

def after (r : Registers) (s : Store) :=
  if r.x == s 0x69 && r.y == s 0x68 then s else put s 0x38f 1

theorem compare_exact (r : Registers) (s : Store) :
    checked (run code (atPC 0x87c5 r s) (count r s)) = (0x87d2, false, after r s) := by
  have h := poseBranch r s
  cases hp : r.x == s 0x69 <;> rw [hp] at h
  · simp only [count, after, hp, Bool.false_eq_true, Bool.false_and, ↓reduceIte]
    rw [show 4 = 2 + 2 from rfl, combine, h]
    change _ = _; core_rfl
  · have next : run code (atPC 0x87c5 r s) 2 = atPC 0x87c9 (poseReg r s) s :=
      h.trans (by core_rfl)
    have k := stepBranch (poseReg r s) s
    rw [← next, ← combine] at k
    change run code (atPC 0x87c5 r s) 4 =
      jump code 5 (atPC 0x87cd (stepReg (poseReg r s) s) s) (r.y == s 0x68) at k
    cases hs : r.y == s 0x68 <;> rw [hs] at k <;>
      simp only [count, after, hp, hs, Bool.true_and, Bool.false_eq_true, ↓reduceIte]
    · rw [show 6 = 4 + 2 from rfl, combine, k]
      change _ = _; core_rfl
    · rw [k]
      change _ = _; core_rfl

def tested (r : Registers) (s : Store) :=
  run code (atPC 0x87b5 r s) (6 + count (oldPair r s) (saved s))

theorem tested_eq (r : Registers) (s : Store) :
    checked (tested r s) = (0x87d2, false, after (oldPair r s) (saved s)) := by
  unfold tested
  rw [combine, save_exact, compare_exact]

def destination (m : Machine Store) := (m.cpu.pc, m.jammed)

theorem walkCall (r : Registers) (s : Store) :
    destination (run code (atPC 0x87d2 r s) 1) = (0xa696, false) := by core_rfl

theorem secondCall (r : Registers) (s : Store) :
    destination (run code (atPC 0x87d5 r s) 1) = (0xacdf, false) := by core_rfl

theorem handlerBranch (r : Registers) (s : Store) :
    run code (atPC 0x87d8 r s) 2 =
      jump code 3 (atPC 0x87dd (readA r (s 0x38f)) s) (!(s 0x38f == 0)) := by
  rw [← withNZ_zero r.p (s 0x38f), ← zeroFlag]
  core_rfl

theorem handler (r : Registers) (s : Store) :
    destination (run code (atPC 0x87d8 r s) (if s 0x38f == 0 then 3 else 2)) =
      (if s 0x38f == 0 then 0xa482 else 0x87e0, false) := by
  have h := handlerBranch r s
  cases e : s 0x38f == 0 <;> rw [e] at h
  · rw [if_neg (by decide), if_neg (by decide), h]
    change _ = _; core_rfl
  · rw [if_pos rfl, if_pos rfl, show 3 = 2 + 1 from rfl, combine, h]
    change _ = _; core_rfl

def allowed (s : Store) := Jump.dispatch (s 0x36f) (s 0x36e) (s 0x69) (s 0x68) (s 0x38f)

/-- Both intervening calls must return to the next instruction. Only the inhibit
byte must survive from the comparison up to the final branch. -/
theorem dispatch_exact (r u : Registers) (s t : Store)
    (kept : t 0x38f = (tested r s).bus 0x38f) :
    destination (run code (atPC 0x87d8 u t) (if allowed s then 3 else 2)) =
      (if allowed s then 0xa482 else 0x87e0, false) := by
  have h := tested_eq r s
  simp only [checked, Prod.mk.injEq] at h
  rw [h.2.2] at kept
  have flag : (t 0x38f == 0) = allowed s := by
    rw [kept]
    apply Bool.eq_iff_iff.mpr
    rw [allowed, Jump.dispatch_iff]
    change ((if s 0x36f == s 0x69 && s 0x36e == s 0x68 then saved s
      else put (saved s) 0x38f 1) 0x38f == 0) = true ↔ _
    split <;> simp_all [saved, put] <;> grind
  rw [← flag, handler]

/-! Once the game samples a port, its two high bits hold the attack buttons.
At the later attack check, X again selects the player. -/

def latch (port : Bool) : UInt16 := if port then 0x36c else 0x36b
def buttons (port : Bool) (s : Store) := s (if port then 0x17 else 0x15) &&& 0xc0

def polled (port : Bool) (r : Registers) (s : Store) :=
  run pollBus (atPC 0x9019 {r with x := if port then 2 else 0, y := if port then 1 else 0} s) 4

theorem poll_exact (port : Bool) (r : Registers) (s : Store) :
    checked (polled port r s) =
      (0x9023, false, put s (latch port) (buttons port s &&& s (latch port))) := by
  cases port <;> core_rfl

def attack (port : Bool) (r : Registers) (s : Store) :=
  atPC 0xa587 {r with x := if port then 1 else 0} s

def edges (port : Bool) (s : Store) := (s 2 ^^^ s (latch port)) &&& s 2

def attackReg (port : Bool) (r : Registers) (s : Store) :=
  let z := readA {r with x := if port then 1 else 0} (s 2)
  readA (readA z (s 2 ^^^ s (latch port))) (edges port s)

theorem attackBranch (port : Bool) (r : Registers) (s : Store) :
    run freshBus (attack port r s) 4 =
      jump freshBus 0xb2 (atPC 0xa590 (attackReg port r s) s) (edges port s == 0) := by
  have zero : ((attackReg port r s).p &&& 2 != 0) = (edges port s == 0) := withNZ_zero _ _
  rw [← zero]
  cases port <;> change _ = _ <;> core_rfl

def selection (m : Machine Store) := (m.cpu.pc, m.jammed, m.cpu.a)

theorem attack_exact (port : Bool) (r : Registers) (s : Store) :
    selection (run freshBus (attack port r s) 4) =
      (if edges port s == 0 then 0xa542 else 0xa590, false, edges port s) := by
  rw [attackBranch]
  cases edges port s == 0 <;> change _ = _ <;> core_rfl

def bit (a : UInt8) (i : Fin 8) := a.toBitVec[i.val]

/-- The attack path sees the same held buttons and the latch after polling.
The branch skips processing exactly when the entire fresh mask is zero. -/
theorem fresh_exact (port : Bool) (i : Fin 8) (r u : Registers) (s t : Store)
    (held : t 2 = buttons port s)
    (kept : t (latch port) = (polled port r s).bus (latch port)) :
    bit (run freshBus (attack port u t) 4).cpu.a i =
      Jump.fresh (bit (buttons port s) i) (bit (s (latch port)) i) := by
  have hp := poll_exact port r s
  have ha := attack_exact port u t
  simp only [checked, selection, Prod.mk.injEq] at hp ha
  rw [hp.2.2] at kept
  simp only [put, beq_self_eq_true, ↓reduceIte] at kept
  rw [ha.2.2, edges, held, kept]
  simp [bit, Jump.fresh, Jump.poll]

end Dispatch
