import Lean.Data.Json
import Lemurs.Toy.Games.Dash.Model

open Lean Dash

structure Request where
  version : Nat
  irq : Bool
  inputs : List Bool
  deriving FromJson

structure Response where
  version : Nat
  reference : List Nat
  checked : List Nat
  unguarded : List Nat
  deriving ToJson

def main : IO Unit := do
  let line ← (← IO.getStdin).getLine
  let json ← IO.ofExcept (Json.parse line)
  let obj ← IO.ofExcept json.getObj?
  unless obj.size == 3 do throw (IO.userError "expected version, irq and inputs")
  let req : Request ← IO.ofExcept (fromJson? json)
  unless req.version == 1 do throw (IO.userError "unsupported request version")
  let init : State := ⟨0, []⟩
  let reply : Response :=
    ⟨1, fullTrace req.irq init req.inputs, observedTrace req.irq init req.inputs,
      positions init.x req.inputs⟩
  IO.println (toJson reply).compress
