
namespace Pixel
open Walk (Direction)

/-- The stack and zero page are ordinary RAM. Code and tables come from the same image. -/
def bus : Bus Store where
  read s a :=
    let loop := (mem 0xa6e3 REPLACE_P_LOOP).read s a
    let body := (REPLACE_P_BODY : List UInt8)[(a - 0xa797).toNat]?
    let table := (REPLACE_P_TABLE : List UInt8)[(a - 0x9b6e).toNat]?
    (if a < 0x8000 then s a else table.getD (body.getD loop.1), s)
  write := put

def here (d : Direction) (pc : UInt16) (r : Registers) (s : Store) : Machine Store :=
  ⟨{r with pc, x := token d, y := dir d}, s, false⟩

def view (m : Machine Store) := (m.cpu.pc, m.cpu.x, m.cpu.y, m.cpu.sp, m.jammed, m.bus)

/-- Discard A and P only at a point where the next block accepts arbitrary values. -/
def Flows (d : Direction) (a : UInt16) (s : Store) (b : UInt16) (t : Store) : Prop :=
  ∀ r : Registers, ∃ n, ∃ z : Registers, run bus (here d a r s) n = here d b {z with sp := r.sp} t

variable {d : Direction} {a b c : UInt16} {s t u : Store}

theorem Flows.trans (h : Flows d a s b t) (k : Flows d b t c u) : Flows d a s c u := by
  intro r
  obtain ⟨i, z, hi⟩ := h r
  obtain ⟨j, q, hj⟩ := k {z with sp := r.sp}
  exact ⟨i+j,q, by rw [combine, hi]; exact hj⟩

theorem flows (h : ∀ r : Registers, ∃ n,
    view (run bus (here d a r s) n) = view (here d b r t)) : Flows d a s b t := by
  intro r
  obtain ⟨n, hn⟩ := h r
  refine ⟨n, (run bus (here d a r s) n).cpu, ?_⟩
  generalize run bus (here d a r s) n = m at *
  simp only [view, here, Prod.mk.injEq] at hn
  obtain ⟨pc,x,y,sp,jam,ram⟩ := hn
  unfold here
  rw [← pc, ← x, ← y, ← sp, ← jam, ← ram]

inductive Axis where | world | scroll | edge
def Axis.pc : Axis → UInt16
  | .world => 0xa815 | .scroll => 0xa7c6 | .edge => 0xa7f5
def Axis.lo : Axis → UInt16
  | .world => 0xd4 | .scroll => 0x12 | .edge => 0x64
def Axis.hi : Axis → UInt16
  | .world => 0xe5 | .scroll => 0x65 | .edge => 0x62
def Axis.right (k : Axis) (d : Direction) : Bool :=
  match k with
  | .edge => d == .left
  | _ => d == .right

def rmwWrite (s : Store) (a : UInt16) (v : UInt8) := put (put s a (s a)) a v
def unit (right : Bool) : UInt8 := if right then 1 else 255

def loadUnit (k : Axis) (d : Direction) (r : Registers) :=
  readA r (unit (k.right d))

theorem readSign (k : Axis) (d : Direction) (r : Registers) (s : Store) :
    let v := loadUnit k d r
    run bus (here d k.pc r s) 2 =
      jump bus 2 (here d (k.pc + 5) v s) (v.p &&& 0x80 == 0) := by
  dsimp only
  cases k <;> cases d <;> core_rfl

def lowered (k : Axis) (d : Direction) (s : Store) :=
  if k.right d then s else rmwWrite s k.hi (s k.hi - 1)

def addLow (k : Axis) (d : Direction) (r : Registers) (s : Store) :=
  let v := loadUnit k d r
  let p := if k.right d then v.p else withNZ v.p (s k.hi - 1)
  adc .nes {v with p := setFlag p 1 false} (s k.lo)

def afterLow (k : Axis) (d : Direction) (r : Registers) (s : Store) :=
  let v := addLow k d r s
  here d (k.pc + 14) v (put (lowered k d s) k.lo v.a)

theorem addBranch (k : Axis) (d : Direction) (r : Registers) (s : Store) :
    run bus (jump bus 2 (here d (k.pc + 5) (loadUnit k d r) s) (k.right d))
        (if k.right d then 4 else 5) =
      jump bus 2 (afterLow k d r s) ((addLow k d r s).p &&& 1 == 0) := by
  cases k <;> cases d <;> core_rfl

def raised (k : Axis) (s : Store) (clear : Bool) :=
  if clear then s else rmwWrite s k.hi (s k.hi + 1)

theorem finishAdd (k : Axis) (d : Direction) (r : Registers) (s : Store) (clear : Bool) :
    view (run bus (jump bus 2 (here d (k.pc + 14) r s) clear) (if clear then 0 else 1)) =
      view (here d (k.pc + 16) r (raised k s clear)) := by
  cases k <;> cases clear <;> core_rfl

def noCarry (x y : UInt8) : Bool := decide (x.toNat + y.toNat ≤ 255)

theorem adc_math (r : Registers) (x : UInt8) :
    let v := adc .nes {r with p := setFlag r.p 1 false} x
    v.a = r.a + x ∧ (v.p &&& 1 == 0) = noCarry r.a x := by
  simp only [← UInt8.toNat_inj, adc_a, adc_carry, clear_carry, UInt8.toNat_ofNat,
    UInt8.toNat_add, Nat.reducePow, Nat.zero_mod, Nat.add_zero, true_and, noCarry]
  split <;> apply Bool.eq_iff_iff.mpr <;>
    simp <;> omega

def bump (k : Axis) (d : Direction) (s : Store) :=
  let x := unit (k.right d)
  raised k (put (lowered k d s) k.lo (x + s k.lo)) (noCarry x (s k.lo))

theorem bump_exact (k : Axis) (d : Direction) (s : Store) :
    Flows d k.pc s (k.pc + 16) (bump k d s) := by
  apply flows
  intro r
  have h := readSign k d r s
  dsimp only at h
  have sign : ((loadUnit k d r).p &&& 0x80 == 0) = k.right d := by
    unfold loadUnit readA
    rw [withNZ_sign]
    cases k.right d <;> decide
  rw [sign] at h
  let v := addLow k d r s
  have lo := addBranch k d r s
  rw [← h, ← combine] at lo
  have z := finishAdd k d v (put (lowered k d s) k.lo v.a) (v.p &&& 1 == 0)
  change view (run bus (jump bus 2 (afterLow k d r s) _) _) = _ at z
  rw [← lo, ← combine] at z
  have math : v.a = unit (k.right d) + s k.lo ∧
      (v.p &&& 1 == 0) = noCarry (unit (k.right d)) (s k.lo) :=
    let p := (loadUnit k d r).p
    adc_math {loadUnit k d r with p := if k.right d then p else withNZ p (s k.hi - 1)} (s k.lo)
  rw [math.1, math.2] at z
  exact ⟨_,z⟩

def increment (right : Bool) (x : UInt16) := if right then x + 1 else x - 1

theorem bump_word (k : Axis) (d : Direction) (s : Store) :
    let t := bump k d s
    word (t k.lo) (t k.hi) = increment (k.right d) (word (s k.lo) (s k.hi)) := by
  have h1 : (k.lo == k.hi) = false := by cases k <;> decide
  have h2 : (k.hi == k.lo) = false := by cases k <;> decide
  have := (s k.lo).toNat_lt
  have := (s k.hi).toNat_lt
  unfold bump raised lowered increment
  by_cases h : noCarry (unit (k.right d)) (s k.lo) = true <;>
    simp only [h, ↓reduceIte] <;>
    cases e : k.right d <;> simp only [unit, noCarry, e, put, rmwWrite, h1, h2,
      beq_self_eq_true, Bool.false_eq_true,
      ↓reduceIte, decide_eq_true_eq, word, ← UInt16.toNat_inj, UInt16.toNat_add,
      UInt16.toNat_sub, UInt16.toNat_mul, UInt8.toNat_toUInt16, UInt8.toNat_add,
      UInt8.toNat_sub, UInt16.toNat_ofNat, UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod] at * <;>
    omega

/-- At the return instruction the two stored bytes are the 16-bit coordinate ± 1. -/
theorem world_exact (d : Direction) (s : Store) :
    Flows d 0xa815 s 0xa825 (bump .world d s) ∧
      playerX (bump .world d s) = increment (d == .right) (playerX s) :=
  ⟨bump_exact .world d s, bump_word .world d s⟩

/-! Select the moving coordinate. Check both ends for both floor orientations. -/
def stopAt : Direction → Direction → UInt16
  | .left, .left => 64
  | .left, .right => 1536
  | .right, .left => 0
  | .right, .right => 1472

def scroll (s : Store) := word (s 0x12) (s 0x65)
def onEdge (goal d : Direction) (s : Store) : Bool :=
  s 0x64 != 0 || scroll s == stopAt goal d

theorem testOffset (d : Direction) (s : Store) :
    Flows d 0xa797 s (if s 0x64 == 0 then 0xa79b else 0xa7d9) s := by
  apply flows
  intro r
  have h : run bus (here d 0xa797 r s) 2 = jump bus 62 (here d 0xa79b (readA r (s 0x64)) s)
      (withNZ r.p (s 0x64) &&& 2 == 0) := by core_rfl
  refine ⟨2, ?_⟩
  rw [h, zeroFlag, withNZ_zero]
  cases s 0x64 == 0 <;> core_rfl

def orientation (g : Direction) : UInt8 := if g == .left then 0 else 1

theorem testFloor (d g : Direction) (s : Store) (hg : s 0x372 = orientation g) :
    Flows d 0xa79b s (if g == .left then 0xa7a0 else 0xa7b0) s := by
  apply flows
  intro r
  have h : run bus (here d 0xa79b r s) 2 = jump bus 16 (here d 0xa7a0 (readA r (s 0x372)) s)
      (withNZ r.p (s 0x372) &&& 2 == 0) := by core_rfl
  refine ⟨2, ?_⟩
  rw [h, zeroFlag, withNZ_zero, hg]
  cases g <;> core_rfl

def lowPC (g : Direction) : UInt16 := if g == .left then 0xa7a7 else 0xa7b7

theorem testHigh (d g : Direction) (s : Store) :
    Flows d (if g == .left then 0xa7a0 else 0xa7b0) s
      (if high (stopAt g d) == s 0x65 then lowPC g else 0xa7be) s := by
  apply flows
  intro r
  let v := loadCmp r (high (stopAt g d)) (s 0x65)
  have h : run bus (here d (if g == .left then 0xa7a0 else 0xa7b0) r s) 3 =
      jump bus (if g == .left then 23 else 7) (here d (lowPC g) v s) (v.p &&& 2 == 0) := by
    unfold v
    cases g <;> cases d <;> core_rfl
  refine ⟨3, ?_⟩
  rw [h]
  unfold v loadCmp
  rw [compareEnd]
  generalize (high (stopAt g d) == s 0x65) = ok
  cases g <;> cases ok <;> core_rfl

theorem testLow (d g : Direction) (s : Store) :
    Flows d (lowPC g) s
      (if s 0x12 == (stopAt g d).toUInt8 then 0xa7d9 else 0xa7be) s := by
  apply flows
  intro r
  let v := loadCmp r (s 0x12) (stopAt g d).toUInt8
  have h : run bus (here d (lowPC g) r s) 3 =
      if g == .left then jump bus 16 (here d 0xa7ae v s) (v.p &&& 2 == 0)
      else jump bus 27 (here d 0xa7be v s) (v.p &&& 2 != 0) := by
    unfold v
    cases g <;> cases d <;> core_rfl
  have again : run bus (jump bus 16 (here d 0xa7ae v s) false) 1 =
      jump bus 41 (here d 0xa7b0 v s) (v.p &&& 2 != 0) := by core_rfl
  unfold v loadCmp at h again
  rw [compareEnd, compare_zero] at h
  rw [compare_zero] at again
  cases g <;> cases eq : (s 0x12 == (stopAt _ d).toUInt8) <;> rw [eq] at h again
  · exact ⟨3, by rw [h]; core_rfl⟩
  · exact ⟨3, by rw [h]; core_rfl⟩
  · exact ⟨3, by rw [h]; core_rfl⟩
  · refine ⟨3+1, ?_⟩
    rw [combine, h]
    exact congrArg view again |>.trans (by core_rfl)

theorem choose (d g : Direction) (s : Store) (hg : s 0x372 = orientation g) :
    Flows d 0xa797 s (if onEdge g d s then 0xa7d9 else 0xa7be) s := by
  have equal : (scroll s == stopAt g d) =
      ((high (stopAt g d) == s 0x65) && (s 0x12 == (stopAt g d).toUInt8)) := by
    have := (s 0x12).toNat_lt
    have := (s 0x65).toNat_lt
    have := (stopAt g d).toNat_lt
    apply Bool.eq_iff_iff.mpr
    simp only [beq_iff_eq, Bool.and_eq_true, high, scroll, word, ← UInt16.toNat_inj,
      ← UInt8.toNat_inj, UInt8.toNat_toUInt16, UInt16.toNat_toUInt8, UInt16.toNat_add,
      UInt16.toNat_mul, UInt16.toNat_div, UInt16.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
    omega
  have h := testOffset d s
  unfold onEdge
  rw [equal, bne_eq]
  cases e : (s 0x64 == 0) <;> rw [e] at h
  · exact h
  have j := h.trans ((testFloor d g s hg).trans (testHigh d g s))
  cases z : (high (stopAt g d) == s 0x65) <;> rw [z] at j
  · exact j
  · exact j.trans (testLow d g s)

/-- The edge path conditionally records which end of the hall Thomas reached. -/
def regionId (s : Store) : UInt8 := (s 0x65 >>> 2) ^^^ s 0x372

def mark (s : Store) :=
  if s 0x7e == 0 then
    if regionId s == 0 then s else put s 0x3b2 (regionId s)
  else s

def halve (r : Registers) :=
  let a := r.a >>> 1
  {r with a, p := withNZ (setFlag r.p 1 (r.a &&& 1 != 0)) a}

theorem markEnd (d : Direction) (s : Store) :
    Flows d 0xa7d9 s 0xa7e9 (mark s) := by
  apply flows
  intro r
  let z := readA r (s 0x7e)
  let q := halve (halve (readA z (s 0x65)))
  let v := readA q (q.a ^^^ s 0x372)
  have h : run bus (here d 0xa7d9 r s) 2 =
      jump bus 12 (here d 0xa7dd z s) (withNZ r.p (s 0x7e) &&& 2 == 0) := by core_rfl
  rw [zeroFlag, withNZ_zero] at h
  unfold mark
  cases e : (s 0x7e == 0) <;> rw [e] at h
  · exact ⟨2, by rw [h]; core_rfl⟩
  have j : run bus (jump bus 12 (here d 0xa7dd z s) false) 5 =
      jump bus 3 (here d 0xa7e6 v s) (withNZ q.p (q.a ^^^ s 0x372) &&& 2 != 0) := by core_rfl
  have shift : q.a = s 0x65 >>> 2 :=
    (by decide : ∀ i : Fin 256, (UInt8.ofFin i >>> 1) >>> 1 = UInt8.ofFin i >>> 2) (s 0x65).toFin
  unfold v at j
  rw [withNZ_zero, shift] at j
  unfold regionId
  rw [← show false = !true by rfl] at h
  rw [← h, ← combine] at j
  cases eq : ((s 0x65 >>> 2 ^^^ s 0x372) == 0) <;> rw [eq] at j
  · exact ⟨(2+5)+1, by rw [combine, j]; core_rfl⟩
  · exact ⟨2+5, by rw [j]; core_rfl⟩

theorem probe (d : Direction) (s : Store) :
    let hit := threshold d == s 0x64
    Flows d 0xa7e9 s (if hit then 0xa825 else 0xa7f5)
      (if hit then put s 5 (token d) else s) := by
  apply flows
  intro r
  let v := loadCmp r (threshold d) (s 0x64)
  have h : run bus (here d 0xa7e9 r s) 3 =
      jump bus 5 (here d 0xa7f0 v s) (v.p &&& 2 == 0) := by
    unfold v
    cases d <;> core_rfl
  unfold v loadCmp at h
  rw [compareEnd] at h
  cases eq : (threshold d == s 0x64) <;> rw [eq] at h
  · exact ⟨3, by rw [h]; core_rfl⟩
  · exact ⟨3+2, by rw [combine, h]; core_rfl⟩

def background (d : Direction) (s : Store) :=
  put s 0x66 (unit (d == .left) + s 0x66)

theorem pan (d : Direction) (s : Store) :
    Flows d 0xa7be s 0xa805 (bump .scroll d (background d s)) := by
  have h : Flows d 0xa7be s 0xa7c6 (background d s) := by
    apply flows
    intro r
    let z := readA r (unit (d == .left))
    refine ⟨4, ?_⟩
    unfold background
    rw [show unit (d == .left) = z.a from rfl]
    rw [← (adc_math z (s 0x66)).1]
    unfold z
    cases d <;> core_rfl
  refine h.trans ((bump_exact .scroll _ _).trans ?_)
  apply flows
  intro r
  exact ⟨1, by core_rfl⟩

def commit (d : Direction) (s : Store) :=
  put (put (put s 6 (unit (d == .right) + s 6)) 0x24 6) 0x72 (s 0x67)

theorem commitMove (d : Direction) (s : Store) :
    Flows d 0xa805 s 0xa825 (bump .world d (commit d s)) := by
  refine Flows.trans (b := 0xa815) ?_ (world_exact d _).1
  apply flows
  intro r
  let z := readA r (unit (d == .right))
  refine ⟨8, ?_⟩
  unfold commit
  rw [show unit (d == .right) = z.a from rfl]
  rw [← (adc_math z (s 6)).1]
  unfold z
  cases d <;> core_rfl

def pixel (g d : Direction) (s : Store) :=
  let move (t : Store) := bump .world d (commit d t)
  if onEdge g d s then
    if threshold d == s 0x64 then put (mark s) 5 (token d)
    else move (bump .edge d (mark s))
  else move (bump .scroll d (background d s))

/-- Every branch from the subroutine's entry to its return instruction. -/
theorem pixel_exact (g d : Direction) (s : Store) (hg : s 0x372 = orientation g) :
    Flows d 0xa797 s 0xa825 (pixel g d s) := by
  have h := choose d g s hg
  unfold pixel
  dsimp only
  cases e : onEdge g d s <;> rw [e] at h
  · exact h.trans ((pan d s).trans (commitMove d _))
  have m : mark s 0x64 = s 0x64 := by
    unfold mark
    split <;> try split
    all_goals rfl
  have p := probe d (mark s)
  dsimp only at p
  rw [m] at p
  have q := h.trans ((markEnd d s).trans p)
  cases eq : (threshold d == s 0x64) <;> rw [eq] at q
  · exact q.trans ((bump_exact .edge d _).trans (commitMove d _))
  · exact q

/-! Check the caller too, including the return address on page one. -/
def stack (sp : UInt8) : UInt16 := 0x100 + sp.toUInt16
def saved (sp : UInt8) (s : Store) := put (put s (stack sp) 0xa6) (stack (sp-1)) 0xf1

theorem stackRange (sp : UInt8) : 256 ≤ stack sp ∧ stack sp < 512 := by
  have := sp.toNat_lt
  simp only [stack, UInt16.toNat_add, UInt16.le_iff_toNat_le, UInt16.lt_iff_toNat_lt,
    UInt8.toNat_toUInt16, UInt16.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
  omega

theorem saved_other (sp : UInt8) (s : Store) (a : UInt16) (h : a < 256 ∨ 512 ≤ a) :
    saved sp s a = s a := by
  have := stackRange sp
  have := stackRange (sp-1)
  unfold saved put
  split <;> try split
  all_goals first | rfl | simp only [beq_iff_eq, UInt16.lt_iff_toNat_lt,
    UInt16.le_iff_toNat_le, ← UInt16.toNat_inj] at *; omega

theorem bump_other (k : Axis) (d : Direction) (s : Store) (a : UInt16)
    (lo : a ≠ k.lo) (hi : a ≠ k.hi) : bump k d s a = s a := by
  unfold bump raised
  split <;> simp [put, rmwWrite, lo, hi] <;> unfold lowered <;>
    split <;> simp [put, rmwWrite, hi]

theorem pixel_other (g d : Direction) (s : Store) (a : UInt16)
    (h : a ≠ 0x3b2 ∧ a ≠ 5 ∧ a ≠ 6 ∧ a ≠ 0x24 ∧ a ≠ 0x72 ∧ a ≠ 0x66 ∧
      a ≠ 0xd4 ∧ a ≠ 0xe5 ∧ a ≠ 0x64 ∧ a ≠ 0x62 ∧ a ≠ 0x12 ∧ a ≠ 0x65) :
    pixel g d s a = s a := by
  obtain ⟨h1,h2,h3,h4,h5,h6,h7,h8,h9,h10,h11,h12⟩ := h
  have w (t : Store) : bump .world d t a = t a := bump_other .world d t a h7 h8
  have e (t : Store) : bump .edge d t a = t a := bump_other .edge d t a h9 h10
  have p (t : Store) : bump .scroll d t a = t a := bump_other .scroll d t a h11 h12
  have m : mark s a = s a := by
    unfold mark
    split <;> try split
    all_goals simp [put,h1]
  unfold pixel
  split <;> try split
  all_goals simp [w,commit,put,h2,h3,h4,h5,h6,e,p,m,background]

theorem push (d : Direction) (r : Registers) (s : Store) :
    run bus (here d 0xa6ef r s) 1 =
      here d 0xa797 {r with sp := r.sp - 1 - 1} (saved r.sp s) := by core_rfl

def pull (sp : UInt8) (s : Store) := (bus.read s (stack sp)).1

theorem stackRead (sp : UInt8) (s : Store) : pull sp s = s (stack sp) := by
  have := stackRange sp
  have low : stack sp < 0x8000 := by
    simp only [UInt16.lt_iff_toNat_lt, UInt16.toNat_ofNat, Nat.reducePow, Nat.reduceMod] at *
    omega
  simp only [pull,bus,low,↓reduceIte]

theorem savedPair (g d : Direction) (sp : UInt8) (s : Store) :
    let t := pixel g d (saved sp s)
    pull (sp-1) t = 0xf1 ∧ pull sp t = 0xa6 := by
  have same (x : UInt8) : pixel g d (saved sp s) (stack x) = saved sp s (stack x) := by
    apply pixel_other
    have := stackRange x
    simp only [← UInt16.toNat_inj, UInt16.lt_iff_toNat_lt,
      UInt16.le_iff_toNat_le, UInt16.toNat_ofNat, Nat.reducePow, Nat.reduceMod, ne_eq] at *
    omega
  have ne : stack sp ≠ stack (sp-1) := by
    have := sp.toNat_lt
    simp only [stack, ne_eq, ← UInt16.toNat_inj, UInt16.toNat_add, UInt8.toNat_toUInt16,
      UInt8.toNat_sub, UInt16.toNat_ofNat, UInt8.toNat_ofNat, Nat.reducePow, Nat.reduceMod]
    omega
  simp only [stackRead,same]
  simp [saved,put,ne]

def resumed (r : Registers) (s : Store) : UInt16 :=
  (pull (r.sp+1) s).toUInt16 ||| ((pull (r.sp+1+1) s).toUInt16 <<< 8)

theorem pop (d : Direction) (r : Registers) (s : Store) :
    run bus (here d 0xa825 r s) 1 =
      here d (resumed r s + 1) {r with sp := r.sp + 1 + 1} s := by core_rfl

theorem call (g d : Direction) (r : Registers) (s : Store) (hg : s 0x372 = orientation g) :
    ∃ n, ∃ z : Registers, run bus (here d 0xa6ef r s) n =
      here d 0xa6f2 {z with sp := r.sp} (pixel g d (saved r.sp s)) := by
  have hg' := (saved_other r.sp s 0x372 (by decide)).trans hg
  obtain ⟨n,z,h⟩ := pixel_exact g d _ hg' {r with sp := r.sp - 1 - 1}
  have p := savedPair g d r.sp s
  refine ⟨(1+n)+1,z,?_⟩
  rw [combine, combine, push, h, pop]
  simp only [resumed, UInt8.sub_add_cancel, p.1,p.2]
  rfl

def clear (s : Store) := put (put s 5 0) 6 0
def countDown (s : Store) := rmwWrite s 0 (s 0 - 1)
def tick (g d : Direction) (sp : UInt8) (s : Store) :=
  countDown (pixel g d (saved sp s))

theorem tick_count (g d : Direction) (sp : UInt8) (s : Store) : tick g d sp s 0 = s 0 - 1 := by
  change pixel g d (saved sp s) 0 - 1 = _
  rw [pixel_other _ _ _ _ (by decide), saved_other _ _ _ (by decide)]

theorem tick_floor (g d : Direction) (sp : UInt8) (s : Store) :
    tick g d sp s 0x372 = s 0x372 := by
  change pixel g d (saved sp s) 0x372 = _
  rw [pixel_other _ _ _ _ (by decide), saved_other _ _ _ (by decide)]

theorem nextCall (d : Direction) (s : Store) :
    Flows d 0xa6f2 s (if s 0 - 1 == 0 then 0xa6f6 else 0xa6ef) (countDown s) := by
  apply flows
  intro r
  let z := {r with p := withNZ r.p (s 0 - 1)}
  have h : run bus (here d 0xa6f2 r s) 2 =
      jump bus 249 (here d 0xa6f6 z (countDown s)) (z.p &&& 2 == 0) := by core_rfl
  refine ⟨2, ?_⟩
  rw [h]
  unfold z
  rw [zeroFlag, withNZ_zero]
  cases s 0 - 1 == 0 <;> core_rfl

theorem tick_exact (g d : Direction) (r : Registers) (s : Store) (hg : s 0x372 = orientation g) :
    ∃ n, ∃ z : Registers, run bus (here d 0xa6ef r s) n =
      here d (if s 0 - 1 == 0 then 0xa6f6 else 0xa6ef) {z with sp := r.sp} (tick g d r.sp s) := by
  obtain ⟨i,z,h⟩ := call g d r s hg
  obtain ⟨j,q,k⟩ := nextCall d (pixel g d (saved r.sp s)) {z with sp := r.sp}
  rw [pixel_other _ _ _ 0 (by decide), saved_other _ _ _ (by decide)] at k
  exact ⟨i+j,q, by rw [combine,h]; exact k⟩

def ticks (g d : Direction) (sp : UInt8) (s : Store) : Nat → Store
  | 0 => s
  | n+1 => ticks g d sp (tick g d sp s) n

theorem repeatCall (g d : Direction) (n : Nat) (r : Registers) (s : Store)
    (hg : s 0x372 = orientation g) (count : (s 0).toNat = n+1) :
    ∃ i, ∃ z : Registers, run bus (here d 0xa6ef r s) i =
      here d 0xa6f6 {z with sp := r.sp} (ticks g d r.sp s (n+1)) := by
  induction n generalizing r s with
  | zero =>
    have h := tick_exact g d r s hg
    rw [show (s 0 - 1 == 0) = true by simp [← UInt8.toNat_inj, count, UInt8.toNat_sub]] at h
    exact h
  | succ n ih =>
    have dec : (s 0 - 1).toNat = n+1 := by
      have := (s 0).toNat_lt
      simp only [UInt8.toNat_sub,UInt8.toNat_ofNat,Nat.reducePow,Nat.reduceMod]
      omega
    obtain ⟨i,z,h⟩ := tick_exact g d r s hg
    rw [show (s 0 - 1 == 0) = false by simp [← UInt8.toNat_inj, dec]] at h
    obtain ⟨j,q,k⟩ := ih {z with sp := r.sp} (tick g d r.sp s)
      ((tick_floor _ _ _ _).trans hg) ((tick_count _ _ _ _).symm ▸ dec)
    exact ⟨i+j,q, by rw [combine,h]; exact k⟩

def start (r : Registers) (s : Store) : Machine Store := ⟨{r with pc := 0xa6e3}, s, false⟩

theorem setup (d : Direction) (r : Registers) (s : Store) (hd : s 0x67 = dir d) :
    ∃ z : Registers, run bus (start r s) 7 = here d 0xa6ef {z with sp := r.sp} (clear s) := by
  have h : view (run bus (start r s) 7) =
      ((0xa6ef : UInt16), s 0x67 ^^^ 3, s 0x67, r.sp, false, clear s) := by core_rfl
  rw [hd, show (dir d ^^^ 3) = token d by cases d <;> decide] at h
  generalize run bus (start r s) 7 = m at *
  simp only [view, Prod.mk.injEq] at h
  obtain ⟨pc,x,y,sp,jam,ram⟩ := h
  exact ⟨m.cpu, by unfold here; rw [← pc, ← x, ← y, ← sp, ← jam, ← ram]⟩

/-- From the end of the fraction calculation to the entry of the stair check.
Any nonzero count works, including the one- and two-pixel walking requests. -/
theorem loop_exact (g d : Direction) (r : Registers) (s : Store)
    (hg : s 0x372 = orientation g) (hd : s 0x67 = dir d) (hn : s 0 ≠ 0) :
    ∃ i, ∃ z : Registers, run bus (start r s) i =
      here d 0xa6f6 {z with sp := r.sp} (ticks g d r.sp (clear s) (s 0).toNat) := by
  obtain ⟨z,h⟩ := setup d r s hd
  have count : (s 0).toNat = (s 0).toNat - 1 + 1 := by
    simp only [ne_eq, ← UInt8.toNat_inj, UInt8.toNat_ofNat] at hn
    omega
  obtain ⟨j,q,k⟩ := repeatCall g d _ {z with sp := r.sp} (clear s) hg count
  rw [← count] at k
  exact ⟨7+j,q, by rw [combine,h]; exact k⟩

-- Projection from the CPU's two coordinate pairs and edge byte.
structure Fields where
  pan : UInt16
  edge : UInt8
  world : UInt16
  probe : UInt8

def observe (s : Store) : Fields := ⟨scroll s, s 0x64, playerX s, s 5⟩

def Fields.update (g d : Direction) (f : Fields) : Fields :=
  if f.edge != 0 || f.pan == stopAt g d then
    if threshold d == f.edge then {f with probe := token d}
    else {f with edge := unit (d == .left) + f.edge, world := increment (d == .right) f.world}
  else {f with pan := increment (d == .right) f.pan, world := increment (d == .right) f.world}

theorem move_fields (d : Direction) (s : Store) :
    observe (bump .world d (commit d s)) =
      {observe s with world := increment (d == .right) (playerX s)} := by
  unfold observe scroll
  rw [(world_exact d _).2, bump_other _ _ _ 0x12 (by decide) (by decide),
    bump_other _ _ _ 0x65 (by decide) (by decide), bump_other _ _ _ 0x64 (by decide) (by decide),
    bump_other _ _ _ 5 (by decide) (by decide)]
  rfl

theorem edge_fields (d : Direction) (s : Store) :
    observe (bump .edge d s) = {observe s with edge := unit (d == .left) + s 0x64} := by
  have hb : bump .edge d s 0x64 = unit (d == .left) + s 0x64 := by
    unfold bump raised
    split <;> rfl
  unfold observe scroll playerX
  rw [hb, bump_other _ _ _ 0x12 (by decide) (by decide),
    bump_other _ _ _ 0x65 (by decide) (by decide), bump_other _ _ _ 0xd4 (by decide) (by decide),
    bump_other _ _ _ 0xe5 (by decide) (by decide), bump_other _ _ _ 5 (by decide) (by decide)]

theorem pan_fields (d : Direction) (s : Store) :
    observe (bump .scroll d s) = {observe s with pan := increment (d == .right) (scroll s)} := by
  have hp : scroll (bump .scroll d s) = increment (d == .right) (scroll s) :=
    bump_word .scroll d s
  unfold observe playerX
  rw [hp, bump_other _ _ _ 0x64 (by decide) (by decide),
    bump_other _ _ _ 0xd4 (by decide) (by decide),
    bump_other _ _ _ 0xe5 (by decide) (by decide), bump_other _ _ _ 5 (by decide) (by decide)]

theorem tick_fields (g d : Direction) (sp : UInt8) (s : Store) :
    observe (tick g d sp s) = (observe s).update g d := by
  have eq : observe (saved sp s) = observe s := by
    unfold observe scroll playerX
    simp only [saved_other sp s _ (by decide : (0x12 : UInt16) < 256 ∨ 512 ≤ 0x12),
      saved_other sp s 0x65 (by decide), saved_other sp s 0x64 (by decide),
      saved_other sp s 0xd4 (by decide), saved_other sp s 0xe5 (by decide),
      saved_other sp s 5 (by decide)]
  change observe (pixel g d (saved sp s)) = _
  rw [← eq]
  generalize saved sp s = t
  have unchanged : observe (mark t) = observe t := by
    unfold mark
    split <;> try split
    all_goals rfl
  have hm : mark t 0x64 = t 0x64 := congrArg Fields.edge unchanged
  have hw : playerX (mark t) = playerX t := congrArg Fields.world unchanged
  unfold pixel Fields.update
  change _ = if onEdge g d t then if threshold d == t 0x64 then _ else _ else _
  split
  · split
    · change {observe (mark t) with probe := token d} = _
      rw [unchanged]
    · have he : playerX (bump .edge d (mark t)) = playerX t :=
        (congrArg Fields.world (edge_fields d _)).trans hw
      rw [move_fields, edge_fields, hm, he, unchanged]
      rfl
  · have hp : playerX (bump .scroll d (background d t)) = playerX t :=
      congrArg Fields.world (pan_fields d _)
    rw [move_fields, pan_fields, hp]
    rfl

def signed (x : UInt8) : Int := if x.toNat < 128 then x.toNat else (x.toNat : Int) - 256
def Fields.camera (f : Fields) (g : Direction) :=
  Camera.normalize g f.pan.toNat (signed f.edge)

def Fields.Valid (f : Fields) (g : Direction) : Prop :=
  (f.camera g).legal ∧ (f.world.toNat : Int) = (f.pan.toNat : Int) + 128 - signed f.edge

def delta (g d : Direction) : Int := if g = d then -1 else 1

theorem fields_step (f : Fields) (g d : Direction) (h : f.Valid g) :
    let t := f.update g d
    t.Valid g ∧ (t.camera g).x = max 80 (min 1776 ((f.camera g).x + delta g d)) ∧
    t.probe = if (f.camera g).x + delta g d < 80 ∨ 1776 < (f.camera g).x + delta g d
      then token d else f.probe := by
  have := f.edge.toNat_lt
  have := f.world.toNat_lt
  have := f.pan.toNat_lt
  have lr : (Direction.left == Direction.right) = false := by decide
  have rl : (Direction.right == Direction.left) = false := by decide
  simp only [Fields.Valid, Camera.State.legal, decide_eq_true_eq] at h ⊢
  unfold Fields.update
  split <;> try split
  all_goals
    cases g <;> cases d <;> simp [Fields.camera, Camera.normalize, Camera.State.x,
      signed, delta, threshold, stopAt, unit, increment, lr, rl,
      ← UInt8.toNat_inj, ← UInt16.toNat_inj, UInt8.toNat_add, UInt16.toNat_add, UInt16.toNat_sub]
      at * <;> omega

def displacement (g d : Direction) (n : Nat) : Int := if g = d then -↑n else ↑n

theorem repeated (g d : Direction) (sp : UInt8) (s : Store) (n : Nat)
    (h : (observe s).Valid g) :
    let t := observe (ticks g d sp s n)
    let x := ((observe s).camera g).x + displacement g d n
    t.Valid g ∧ (t.camera g).x = max 80 (min 1776 x) ∧
      t.probe = if x < 80 ∨ 1776 < x then token d else s 5 := by
  have bound := Camera.bounds h.1
  induction n generalizing s with
  | zero =>
    dsimp only [ticks]
    rw [show displacement g d 0 = 0 by simp [displacement], Int.add_zero]
    refine ⟨h, by omega, ?_⟩
    rw [if_neg (by omega)]
    rfl
  | succ n ih =>
    have one := fields_step (observe s) g d h
    rw [← tick_fields g d sp s] at one
    have next := ih (tick g d sp s) one.1 (Camera.bounds one.1.1)
    dsimp only [ticks] at next ⊢
    refine ⟨next.1, ?_, ?_⟩
    · rw [next.2.1, one.2.1]
      unfold displacement delta
      split <;> omega
    · have probe : tick g d sp s 5 = _ := one.2.2
      rw [next.2.2, probe, one.2.1]
      change _ = if _ then token d else (observe s).probe
      unfold displacement delta
      split <;> split <;> split <;> try split
      all_goals first | rfl | omega

theorem ticks_floor (g d : Direction) (sp : UInt8) (s : Store) (n : Nat) :
    ticks g d sp s n 0x372 = s 0x372 := by
  induction n generalizing s with
  | zero => rfl
  | succ n ih => rw [ticks,ih,tick_floor]

theorem camera_unique (a b : Camera.State) (ha : a.legal) (hb : b.legal) (x : a.x = b.x) :
    a = b := by
  have sa := Camera.recover ha
  have sb := Camera.recover hb
  rw [x] at sa
  have sc := sa.1.trans sb.1.symm
  have off : a.offset = b.offset := sa.2.trans (by rw [sc, ← sb.2])
  calc
    a = Camera.State.mk a.scroll a.offset := rfl
    _ = b := by rw [sc,off]

theorem probe_matches (g d : Direction) (s : Store) (x : Int) (n : Nat)
    (bound : 80 ≤ x ∧ x ≤ 1776) (hg : s 0x372 = orientation g)
    (hp : s 5 = if x + displacement g d n < 80 ∨ 1776 < x + displacement g d n
      then token d else 0) :
    matched s = true ↔ x + displacement g d n < 80 := by
  unfold matched
  rw [hp,hg]
  cases g <;> cases d <;> simp [displacement,orientation,token] <;>
    split <;> simp <;> omega

/-- Executing the calls produces the same camera fields and stair decision as
a single signed request. The world coordinate must initially agree with the camera. -/
theorem camera_exact (g d : Direction) (r : Registers) (s : Store)
    (hg : s 0x372 = orientation g) (hd : s 0x67 = dir d) (hn : s 0 ≠ 0)
    (valid : (observe s).Valid g) :
    let expected := Camera.step ((observe s).camera g) (displacement g d (s 0).toNat)
    ∃ i, ∃ z : Registers, ∃ t : Store,
      run bus (start r s) i = here d 0xa6f6 {z with sp := r.sp} t ∧
      t = ticks g d r.sp (clear s) (s 0).toNat ∧
      (observe t).Valid g ∧ (observe t).camera g = expected.1 ∧ matched t = expected.2 := by
  obtain ⟨i,z,arrive⟩ := loop_exact g d r s hg hd hn
  have follow := repeated g d r.sp (clear s) (s 0).toNat valid
  have spec := Camera.step_eq (displacement g d (s 0).toNat) valid.1
  refine ⟨i,z,_,arrive,rfl,follow.1,camera_unique _ _ follow.1.1 spec.1
    (follow.2.1.trans spec.2.1.symm), Bool.eq_iff_iff.mpr ?_⟩
  rw [spec.2.2]
  exact probe_matches g d _ _ _ (Camera.bounds valid.1) ((ticks_floor ..).trans hg) follow.2.2

-- Chain the walking decision, fractional update, pixel calls and stair gate.
def request (s : Store) (f n : UInt8) := put (put (put s 0x49e f) 0 n) 2 n

def stateAt (m : Machine Store) := (m.cpu.pc, m.jammed, m.bus)

theorem writeRequest (r : Registers) (s : Store) (clearCarry : Bool) :
    let n := if clearCarry then 1 else 2
    stateAt (run walkBus (jump walkBus 1 (afterMove r s) clearCarry)
      (if clearCarry then 2 else 3)) =
      (0xa6e3, false, request s (addFraction (s 0x49e) r.p).a n) := by
  dsimp only
  cases clearCarry <;> core_rfl

theorem written (r : Registers) (s : Store) :
    let (f,n) := Walk.advance (s 0x49e)
    ∃ z, run walkBus ⟨{r with pc := 0xa6d1}, s, false⟩ (7+n) =
      start z (request s f n.toUInt8) ∧ (n = 1 ∨ n = 2) := by
  have h := writeRequest r s ((addFraction (s 0x49e) r.p).p &&& 1 == 0)
  rw [← toCarry, ← combine, (fraction_math _ _).1, (fraction_math _ _).2] at h
  have hx := Walk.advance_eq (s 0x49e)
  have := (s 0x49e).toNat_lt
  simp only [Prod.mk.injEq] at hx
  have choices : (Walk.advance (s 0x49e)).2 = 1 ∨ (Walk.advance (s 0x49e)).2 = 2 := by omega
  have whole :
      stateAt (run walkBus ⟨{r with pc := 0xa6d1}, s, false⟩ (7 + (Walk.advance (s 0x49e)).2)) =
        (0xa6e3, false, request s (Walk.advance (s 0x49e)).1
          (Walk.advance (s 0x49e)).2.toUInt8) := by
    rcases choices with e|e <;> rw [e] at h ⊢ <;> exact h
  dsimp only
  generalize run walkBus _ _ = m at whole ⊢
  simp only [stateAt, Prod.mk.injEq] at whole
  exact ⟨m.cpu, by unfold start; rw [← whole.1, ← whole.2.1, ← whole.2.2], choices⟩

def retained (s : Store) := (s 0x51, s 0x67, s 0x80, s 0x49e)

theorem preserved (g d : Direction) (sp : UInt8) (s : Store) (n : Nat) :
    retained (ticks g d sp s n) = retained s := by
  induction n generalizing s with
  | zero => rfl
  | succ n ih =>
    rw [ticks, ih]
    change retained (pixel g d (saved sp s)) = retained s
    unfold retained
    rw [pixel_other _ _ _ 0x51 (by decide), pixel_other _ _ _ 0x67 (by decide),
      pixel_other _ _ _ 0x80 (by decide), pixel_other _ _ _ 0x49e (by decide),
      saved_other _ _ 0x51 (by decide), saved_other _ _ 0x67 (by decide),
      saved_other _ _ 0x80 (by decide), saved_other _ _ 0x49e (by decide)]

/-- The finite instruction blocks meet at the actual intervening machine states. -/
theorem walk_to_stairs (g d : Direction) (r : Registers) (s : Store)
    (hg : s 0x372 = orientation g) (hd : s 0x67 = dir d)
    (fresh : Fresh r s) (hp : playerX s < 32768) (ha : ∀ i, actorX i s < 32768)
    (ok : Geometry.permitted (some d) (playerX s) (fun i ↦ actorX i s) (kind s) = some d)
    (valid : (observe s).Valid g) :
    let (f,n) := Walk.advance (s 0x49e)
    let expected := Camera.step ((observe s).camera g) (displacement g d n)
    ∃ i j, ∃ z : Registers, ∃ t : Store,
      let allowed := scan (startGate r s) i
      let ready := run walkBus allowed (7+n)
      let done := run bus ready j
      let check := run exitBus done (if t 5 == 0 then 2 else if matched t then 9 else 5)
      allowed.cpu.pc = 0xa6d1 ∧ ready.cpu.pc = 0xa6e3 ∧ ready.bus = request s f n.toUInt8 ∧
      done = here d 0xa6f6 z t ∧ (observe t).Valid g ∧ (observe t).camera g = expected.1 ∧
      t 0x49e = f ∧ matched t = expected.2 ∧
      exits check = if expected.2 then (0xa708, false, s 0x51 + 1, 0, 0)
        else (0xa716, false, s 0x51, s 0x67, s 0x80) := by
  obtain ⟨i,a,h, _⟩ := request_exact r s d hd fresh hp ha ok
  obtain ⟨b,w,hn⟩ := written a s
  let n := (Walk.advance (s 0x49e)).2
  let v := request s (Walk.advance (s 0x49e)).1 n.toUInt8
  have count : v 0 ≠ 0 ∧ (v 0).toNat = n := by
    change n.toUInt8 ≠ 0 ∧ n.toUInt8.toNat = n
    change n = 1 ∨ n = 2 at hn
    rcases hn with e|e <;> rw [e] <;> decide
  obtain ⟨j,z,t,loop,data,good,cam,exit⟩ := camera_exact g d b v hg hd count.1 valid
  have hold : retained t = (s 0x51, s 0x67, s 0x80, (Walk.advance (s 0x49e)).1) := by
    rw [data,preserved]
    rfl
  simp only [retained,Prod.mk.injEq] at hold
  rw [count.2] at cam exit
  refine ⟨i,j,{z with sp := b.sp},t,?_⟩
  dsimp only
  erw [h,w,loop]
  refine ⟨rfl,rfl,rfl,rfl,good,cam,hold.2.2.2,exit,?_⟩
  have check := stairs_exact (here d 0xa6f6 {z with sp := b.sp} t).cpu t
  conv at check => rhs; rw [exit,hold.1,hold.2.1,hold.2.2.1]
  exact check

end Pixel
