import Lemurs.NES.Boards.Parts.PIC16C54

/-!
# Random states of the PIC16C54

Run each of the 4,096 words from a few random states, and digest what the chip holds
afterwards. A Rust test draws the same states and has to reach the same digests.
-/
namespace Lemurs.NES.Accelerator.Microcontroller
open Lemurs.NES.Boards

private abbrev Draw := StateM UInt64

private def roll : Draw UInt32 := do
  let seed := (← get) * 6364136223846793005 + 1442695040888963407
  set seed
  return (seed >>> 33).toUInt32

/-- A chip in the middle of a program that only holds `word`. The register of a file instruction
often holds 0, 1 or 255, and W often equals it. -/
private def chip (word : UInt16) : Draw PIC16C54 := do
  let mut files : Array UInt8 := .replicate 32 0
  for f in [:32] do
    files := files.set! f (← roll).toUInt8
  let f := (word &&& 31).toNat
  let edge ← roll
  if edge % 4 == 0 then files := files.set! f (#[(0 : UInt8), 1, 255, 16][(edge >>> 8).toNat % 4]!)
  let w ← roll
  let w := if w % 4 == 0 then files[f]! else (w >>> 8).toUInt8
  return {
    program := .replicate 512 word, files, w
    pc := (← roll).toUInt16 &&& 0x1ff
    stack1 := (← roll).toUInt16 &&& 0x1ff
    stack2 := (← roll).toUInt16 &&& 0x1ff
    option := (← roll).toUInt8 &&& 0x3f
    trisA := (← roll).toUInt8 &&& 15
    trisB := (← roll).toUInt8
    prescaler := (← roll).toUInt8
    timerRests := (← roll).toUInt8 &&& 3
    quarter := (← roll).toUInt8 &&& 3
    seen := (← roll) &&& 0xfff
    flush := (← roll) % 8 == 0
    asleep := (← roll) % 16 == 0 }

/-- FNV-1a over 32-bit words. -/
private def digest (c : PIC16C54) : UInt32 :=
  let flag := fun (b : Bool) ↦ if b then (1 : UInt32) else 0
  let words := [c.w.toUInt32, c.pc.toUInt32, c.stack1.toUInt32, c.stack2.toUInt32, c.option.toUInt32,
    c.trisA.toUInt32, c.trisB.toUInt32, c.prescaler.toUInt32, c.timerRests.toUInt32,
    c.quarter.toUInt32, c.seen, flag c.flush, flag c.asleep, c.ask 0] ++
    c.files.toList.map (·.toUInt32)
  words.foldl (fun hash n ↦ (hash ^^^ n) * 16777619) 2166136261

/-- Clocks that each state runs for. They end up to three instructions. -/
private def clocks : Nat := 9

/-- Six states for each word, in order. -/
def vectors : ByteArray := Id.run do
  let draw : Draw ByteArray := do
    let mut out := ByteArray.empty
    for word in [:4096] do
      for _ in [:6] do
        let mut c ← chip word.toUInt16
        for _ in [:clocks] do
          c := c.clock ((← roll) &&& 0xfff)
        let n := digest c
        out := (((out.push n.toUInt8).push (n >>> 8).toUInt8).push (n >>> 16).toUInt8).push (n >>> 24).toUInt8
    return out
  return (draw.run 355).1

end Lemurs.NES.Accelerator.Microcontroller
