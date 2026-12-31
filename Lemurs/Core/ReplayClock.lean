import Std

/-! A recording specifies how long each input is held and when the machine samples it.
No constant rate between source rows, emulated frames and controller polls is assumed. -/
namespace Lemurs.ReplayClock

inductive Clock where
  | source | frame | poll

/-- Zero-based index on a specific stream. -/
structure Index (clock : Clock) where
  val : Nat
  deriving Repr, DecidableEq

/-- An empty schedule skips the source row. A zero entry advances one frame without a poll. -/
structure Row (I : Type) where
  input : I
  pollsPerFrame : List Nat
  deriving Repr, DecidableEq

structure Frame (I : Type) where
  source : Index .source
  input : I
  polls : Nat
  deriving Repr, DecidableEq

structure Poll (I : Type) where
  frame : Index .frame
  source : Index .source
  input : I
  deriving Repr, DecidableEq

variable {I : Type}

/-- Attach the source index before dropping skipped rows or expanding holds. -/
def frames (rows : List (Row I)) : List (Frame I) :=
  rows.zipIdx.flatMap fun (row, i) ↦ row.pollsPerFrame.map (⟨⟨i⟩, row.input, ·⟩)

/-- Number the frames before dropping lag frames or expanding repeated polls. -/
def polls (fs : List (Frame I)) : List (Poll I) :=
  fs.zipIdx.flatMap fun (f, i) ↦ List.replicate f.polls ⟨⟨i⟩, f.source, f.input⟩

/-- Each frame in the hold has the requested input, source index and exact poll count. -/
theorem held_frame (before after : List (Row I)) (row : Row I) (k : Nat)
    (hk : k < row.pollsPerFrame.length) :
    (frames (before ++ row :: after))[(frames before).length + k]? =
      some ⟨⟨before.length⟩, row.input, row.pollsPerFrame[k]⟩ := by
  unfold frames
  rw [List.zipIdx_append, List.zipIdx_cons, List.flatMap_append,
    List.getElem?_append_right (Nat.le_add_right _ _), Nat.add_sub_cancel_left,
    List.flatMap_cons, List.getElem?_append_left (by simpa using hk)]
  simp [hk]

/-- Every poll within a frame sees that frame's held input, even after a lag frame. -/
theorem sampled_input (before after : List (Frame I)) (f : Frame I) (k : Nat)
    (hk : k < f.polls) :
    (polls (before ++ f :: after))[(polls before).length + k]? =
      some ⟨⟨before.length⟩, f.source, f.input⟩ := by
  unfold polls
  rw [List.zipIdx_append, List.zipIdx_cons, List.flatMap_append,
    List.getElem?_append_right (Nat.le_add_right _ _), Nat.add_sub_cancel_left,
    List.flatMap_cons, List.getElem?_append_left (by simpa using hk)]
  simp [hk]

/-- Translate an index between origins on the same clock. Reject underflow. -/
def Index.shift (i : Index c) (offset : Int) : Option (Index c) :=
  let j := (i.val : Int) + offset
  if j < 0 then none else some ⟨j.toNat⟩

theorem shift_iff (i j : Index c) (offset : Int) :
    i.shift offset = some j ↔ (j.val : Int) = i.val + offset := by
  cases j
  simp only [Index.shift]
  split <;> simp <;> omega

/-- A capture's poll label plus its origin offset must identify the recorded sample exactly. -/
def lookup (rows : List (Row I)) (label : Index .poll) (offset : Int) : Option (Poll I) :=
  (label.shift offset).bind fun i ↦ (polls (frames rows))[i.val]?

theorem lookup_iff (rows : List (Row I)) (label : Index .poll) (offset : Int) (p : Poll I) :
    lookup rows label offset = some p ↔
      ∃ i : Index .poll, (i.val : Int) = label.val + offset ∧
        (polls (frames rows))[i.val]? = some p := by
  simp only [lookup, Option.bind_eq_some_iff, shift_iff]

/-- Every successful lookup points back to the original held input and a frame with polls.
Neither an empty source row nor a zero-poll frame can supply a sample. -/
theorem lookup_source {rows : List (Row I)} {label : Index .poll} {offset : Int} {p : Poll I}
    (found : lookup rows label offset = some p) :
    ∃ schedule n, rows[p.source.val]? = some ⟨p.input, schedule⟩ ∧
      (frames rows)[p.frame.val]? = some ⟨p.source, p.input, n⟩ ∧ n ∈ schedule ∧ n ≠ 0 := by
  obtain ⟨_, _, hit⟩ := (lookup_iff _ _ _ _).mp found
  obtain ⟨⟨f, i⟩, frameAt, polled⟩ := List.mem_flatMap.mp (List.mem_of_getElem? hit)
  obtain ⟨nonzero, rfl⟩ := List.mem_replicate.mp polled
  have frame := List.mem_zipIdx_iff_getElem?.mp frameAt
  obtain ⟨⟨row, j⟩, sourceAt, held⟩ := List.mem_flatMap.mp (List.mem_of_getElem? frame)
  obtain ⟨n, member, rfl⟩ := List.mem_map.mp held
  exact ⟨row.pollsPerFrame, n, List.mem_zipIdx_iff_getElem?.mp sourceAt, frame, member, nonzero⟩

/-- Convert elapsed ticks only when the supplied positive ratio gives a whole target tick.
Use a fixed ratio only for clocks known to run at that ratio. -/
structure Ratio where
  target : Nat
  original : Nat
  target_pos : 0 < target
  original_pos : 0 < original

def Ratio.convert (rate : Ratio) (ticks : Nat) : Option Nat :=
  let n := ticks * rate.target
  if n % rate.original = 0 then some (n / rate.original) else none

theorem convert_iff (rate : Ratio) (ticks result : Nat) :
    rate.convert ticks = some result ↔ ticks * rate.target = result * rate.original := by
  constructor
  · simp only [Ratio.convert]
    split
    · simp only [Option.some.injEq]
      rintro rfl
      exact (Nat.div_mul_cancel (Nat.dvd_iff_mod_eq_zero.mpr ‹_›)).symm
    · simp
  · intro h
    simp [Ratio.convert, h, Nat.mul_mod_left, Nat.mul_div_cancel _ rate.original_pos]

/-- Comparing exact conversions cannot reverse a result or turn a lead into a tie. -/
theorem convert_lt_iff (rate : Ratio) {a b x y : Nat}
    (ha : rate.convert a = some x) (hb : rate.convert b = some y) :
    x < y ↔ a < b := by
  rw [← Nat.mul_lt_mul_right rate.original_pos, ← (convert_iff _ _ _).mp ha,
    ← (convert_iff _ _ _).mp hb, Nat.mul_lt_mul_right rate.target_pos]

end Lemurs.ReplayClock
