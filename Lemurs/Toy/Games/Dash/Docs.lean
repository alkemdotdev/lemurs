import Lean.DeclarationRange
import Lean.CoreM
import Lean.Data.Json
import Lean.Util.FoldConsts
import Lemurs.Toy.Games.Dash.TraceExample

/-! Run after building the Dash modules with `lake env lean Lemurs/Toy/Games/Dash/Docs.lean`.
    The site can read the result without installing Lean on the publishing host. -/
open Lean

private def entries : List Name := [
  ``Dash.State, ``Dash.tick, ``Dash.fullTrace, ``Dash.positions,
  ``Dash.withoutIRQ, ``Dash.observedTrace, ``Dash.specialized, ``Dash.useSpecialized,
  ``Dash.counterexample, ``Lemurs.DashExample.full, ``Lemurs.DashExample.compact,
  ``Lemurs.DashExample.noIRQ, ``Lemurs.DashExample.equivalent, ``Lemurs.DashExample.irqCounterexample
]

private def declaration (name : Name) : CoreM Json := do
  let some range ← findDeclarationRanges? name | throwError "Missing location for {name}"
  let mut used := (← getConstInfo name).getUsedConstantsAsSet
  -- Recursive definitions may put the body in a generated helper such as fullTrace._f.
  for aux in used.toList do
    if name.isPrefixOf aux && aux != name then
      for dep in (← getConstInfo aux).getUsedConstantsAsSet.toList do
        used := used.insert dep
  let deps := entries.filter fun dep ↦ dep != name && used.contains dep
  let file := if (`Dash).isPrefixOf name then "Model" else "TraceExample"
  return Json.mkObj [
    ("name", toJson name.getString!), ("file", toJson file),
    ("line", toJson range.selectionRange.pos.line), ("end", toJson range.range.endPos.line),
    ("uses", toJson (deps.map Name.getString!))
  ]

#eval show CoreM Unit from do
  let decls ← entries.mapM declaration
  IO.println (Json.mkObj [("declarations", toJson decls)]).pretty
