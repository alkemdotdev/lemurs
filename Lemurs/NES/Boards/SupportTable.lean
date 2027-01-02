import Lemurs.NES.Boards

/-! Print Support.md from the boards that the engines know. -/
open Lemurs.NES.Boards

private def submappers (ids : List Nat) : String :=
  String.intercalate ", " (ids.map toString)

private def evidence : Evidence → String
  | .page => "its page"
  | .program => "its program"
  | .emulators => "several emulators"
  | .oneEmulator => "one emulator"

private def features (b : Board) : String :=
  let counts := b.parts.contains .a12Counter
  let irq := match b.irq with | .const 0 => false | _ => true
  let sound := b.parts.any fun p ↦ p != .a12Counter && p != .eeprom && p != .pic16c54
  String.intercalate ", " <| [(counts || irq, "interrupt"), (sound, "sound"),
    (b.parts.contains .eeprom, "serial memory"),
    (b.parts.contains .pic16c54, "microcontroller"), (b.conflicts, "bus conflicts"),
    (!b.read.isEmpty, "readable registers"), (!b.reset.isEmpty, "reset")].filterMap
      fun (used, text) ↦ if used then some text else none

def main : IO Unit := do
  let entries := all.mergeSort fun a b ↦
    a.mapper * 16 + a.submappers.headD 0 ≤ b.mapper * 16 + b.submappers.headD 0
  let numbers := (entries.map (·.mapper)).eraseDups.length
  IO.println "# NES mapper numbers that Lemurs runs\n"
  IO.println <| s!"**TL;DR** Lean and both Rust engines run {numbers} mapper numbers " ++
    "with the submappers listed here.\n"
  IO.println "An [NES 2.0 header](https://www.nesdev.org/wiki/NES_2.0) names a mapper and a submapper."
  IO.println "An old iNES header means submapper 0. Each link opens the page that the board follows."
  IO.println "The [guide](README.md) explains how to read and add a description. Where the page"
  IO.println "names no registers, [these notes](Evidence.md) say what we know instead.\n"
  IO.println "| Mapper | Submappers | Board | Rests on | Beyond banks |"
  IO.println "| ---: | --- | --- | --- | --- |"
  for e in entries do
    IO.println <| s!"| {e.mapper} | {submappers e.submappers} | " ++
      s!"[{e.board.name}]({e.board.source}) | {evidence e.board.evidence} | {features e.board} |"
