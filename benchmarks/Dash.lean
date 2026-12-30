import Lemurs.Toy.Games.Dash.Model

open Dash

/-- Time one trace. Keep correctness comparisons and printing outside the timed region. -/
@[noinline] def timed (run : Bool → State → List Bool → List Nat)
    (bs : List Bool) : IO (Nat × List Nat) := do
  let result ← IO.mkRef ([] : List Nat)
  let start ← IO.monoNanosNow
  result.set (run false ⟨0, []⟩ bs)
  let stop ← IO.monoNanosNow
  return (stop - start, ← result.get)

def main (args : List String) : IO Unit := do
  let [arg] := args | throw (IO.userError "expected one step count")
  let some steps := arg.toNat? | throw (IO.userError "expected step count")
  unless steps > 0 && steps ≤ 100000 do throw (IO.userError "step count out of range")
  for i in [:13] do
    let inputs := (List.range steps).map (fun j ↦ (j+i)%3 == 0)
    let (a, b) := if i%2 == 0 then (fullTrace, observedTrace) else (observedTrace, fullTrace)
    let x ← timed a inputs
    let y ← timed b inputs
    unless x.2 == y.2 && x.2.length == steps do throw (IO.userError "trace mismatch")
    if i > 1 then
      let (ref, opt) := if i%2 == 0 then (x.1, y.1) else (y.1, x.1)
      IO.println s!"{ref} {opt}"
