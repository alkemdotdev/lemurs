import Lemurs.Core.ReplayClock
import Lemurs.Core.Route

/-! Public synthetic recordings. Each example reduces in the kernel. -/
namespace Lemurs.ReplayTests
open ReplayClock Route

-- Skip rows 0 and 2. Five source rows give four frames and six polls.
private def recording : List (Row Bool) :=
  [⟨true, []⟩, ⟨false, [1]⟩, ⟨false, []⟩, ⟨true, [0, 4]⟩, ⟨false, [1]⟩]

example : frames recording =
    [⟨⟨1⟩, false, 1⟩, ⟨⟨3⟩, true, 0⟩, ⟨⟨3⟩, true, 4⟩, ⟨⟨4⟩, false, 1⟩] := by decide

-- A one-based capture needs offset -1 to match the zero-based poll stream.
example : lookup recording ⟨2⟩ (-1) = some ⟨⟨2⟩, ⟨3⟩, true⟩ := by decide
example : lookup recording ⟨5⟩ (-1) = some ⟨⟨2⟩, ⟨3⟩, true⟩ := by decide
example : lookup recording ⟨5⟩ 0 = some ⟨⟨3⟩, ⟨4⟩, false⟩ := by decide
example : lookup recording ⟨0⟩ (-1) = none := by decide
example : lookup recording ⟨6⟩ 0 = none := by decide

-- At a declared 60 ticks/s, 3 ticks convert exactly to 50ms. One tick cannot.
private def milliseconds : Ratio := ⟨1000, 60, by decide, by decide⟩
example : milliseconds.convert 0 = some 0 := by decide
example : milliseconds.convert 3 = some 50 := by decide
example : milliseconds.convert 1 = none := by decide

-- Require a neutral first frame. Finish on two consecutive frames holding A.
private def rules : Rules (Bool × Bool) Bool Bool where
  machine := ⟨fun (previous, _) a ↦ (a, previous && a), Prod.snd⟩
  start := (false, false)
  legal := fun xs ↦ xs.head? == some false
  finish := id

private def winner : Certificate Bool Bool :=
  ⟨[false, true, true, false], [false, false, true, false], 3⟩
private def delayed : Certificate Bool Bool :=
  ⟨[false, false, true, true], [false, false, false, true], 4⟩
private def miss := [false, true, false, true]
private def illegal := [true, true]
private def domain := [delayed.inputs, miss, illegal, winner.inputs]

example : (frames recording).map Frame.input = winner.inputs := by decide
example : score rules miss = none := by decide
example : score rules illegal = none := by decide
example : replay rules delayed = true := by decide
example : optimal rules domain delayed = false := by decide
example : optimal rules domain winner = true := by decide
example : replay rules { winner with elapsed := 4 } = false := by decide
example : replay rules { winner with observations := [false, false, true, true] } = false := by
  decide

-- A shorter recording ties at the finish. The verifier must explicitly admit it.
private def tie : Certificate Bool Bool := ⟨[false, true, true], [false, false, true], 3⟩
example : optimal rules domain tie = false := by decide
example : optimal rules (tie.inputs :: domain) tie = true := by decide
example : optimal rules (tie.inputs :: domain) winner = true := by decide

end Lemurs.ReplayTests
