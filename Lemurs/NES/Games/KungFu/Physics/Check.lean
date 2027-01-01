import Lemurs.NES.Games.KungFu.Physics
import Lemurs.Core.Fixture

/-! Private, post-frame QuickNES trace check. No playback, ranking or state restoration. -/
open Lemurs.NES.Games.KungFu.Physics

private abbrev Row := Nat → UInt8

private def word (lo hi : UInt8) : UInt16 :=
  lo.toUInt16 + 256 * hi.toUInt16

private def playerX (r : Row) := word (r 0xd4) (r 0xe5)

private def actor (r : Row) (slot : Fin 6) : Walk.Actor :=
  let i := slot.val
  ⟨r (0x87 + i), r (0x4ea + i) &&& 1 == 1, word (r (0x4dc + i)) (r (0x4e3 + i))⟩

private def check (frame : Nat) (what : String) (expected actual : Int) : IO Unit := do
  unless expected == actual do
    throw <| IO.userError s!"frame {frame}, {what}: expected {expected}, saw {actual}"

private def inspectRows (pads ram : ByteArray) (walkStart : Nat) : IO String := do
  let row (i : Nat) : Row := fun offset => ram[2048*i + offset]!
  let start := row (walkStart - 1)
  check walkStart "final approach X" 242 (playerX start).toNat
  check walkStart "final approach fraction" 32 (start 0x49e).toNat
  let mut launch := none
  let mut active := 0
  let mut blocked := 0
  let mut skipped := 0
  let mut attacks := 0
  let mut positions := 0
  let mut sides := 0
  for i in [1:pads.size] do
    let frame := i + 1
    let prev := row (i-1)
    let next := row i
    let lastWalk := walkStart < frame && frame ≤ walkStart + 145
    if lastWalk then
      check frame "approach dispatch" 1 (prev 0x50).toNat
      check frame "approach mode" 2 (prev 0x51).toNat
      check frame "exit mode" (if frame == walkStart + 145 then 3 else 2) (next 0x51).toNat
      if frame == walkStart + 145 then
        check frame "X before exit" 80 (playerX prev).toNat
        check frame "X after exit" 80 (playerX next).toNat
    if prev 0x50 != 1 || prev 0x51 != 2 then
      launch := none
      continue
    active := active + 1
    let pad := pads[i]!
    unless prev 0x537 == 0 && prev 0x366 == 0 && prev 0x367 == 0 &&
        prev 0x5f < 5 && prev 0x4a6 ≤ 48 && pad &&& 12 == 0 &&
        pad &&& 48 != 48 && pad &&& 192 != 192 && prev 0x67 ≤ 2 do
      throw <| IO.userError s!"frame {frame}: expected ordinary Game A play"
    let prior := match prev 0x67 with
      | 1 => some Walk.Direction.right
      | 2 => some Walk.Direction.left
      | _ => none
    let motion := Walk.permitted prior (actor prev)
    if lastWalk && motion != some .left then
      throw <| IO.userError s!"frame {frame}: expected uninterrupted leftward walk"
    if prior.isSome && motion.isNone then blocked := blocked + 1
    let (fraction, displacement) := Walk.step motion (prev 0x49e)
    check frame "walk fraction" fraction.toNat (next 0x49e).toNat
    if next 0x51 == 2 then
      positions := positions + 1
      check frame "player X" ((playerX prev).toNat + displacement) (playerX next).toNat
    if prev 0x5f == 1 then
      for slot in [:6] do
        if prev (0x80 + slot) == 0 then continue
        let x := word (prev (0xce + slot)) (prev (0xdf + slot))
        let left := Walk.leftOfPlayer (playerX prev) x
        check i s!"actor {slot} side" (if left then 1 else 0) (prev (0x4ea + slot)).toNat
        sides := sides + 1
    let sent := Jump.dispatch (prev 0x36f) (prev 0x36e) (prev 0x69) (prev 0x68) (prev 0x38f)
    if !sent then
      skipped := skipped + 1
      let a := Jump.poll (pad &&& 1 != 0) (prev 0x36b &&& 128 != 0)
      let b := Jump.poll (pad &&& 2 != 0) (prev 0x36b &&& 64 != 0)
      check frame "attack latch" ((if a then 128 else 0) + (if b then 64 else 0))
        (next 0x36b).toNat
    if prev 0x69 &&& 0x34 == 4 && next 0x69 &&& 0x30 != 0 then
      let some start := launch | throw <| IO.userError s!"frame {frame}: missing launch"
      let kick := next 0x69 &&& 0x10 != 0
      let held := pad &&& (if kick then 2 else 1) != 0
      let latched := prev 0x36b &&& (if kick then 64 else 128) != 0
      unless sent && Jump.strike (frame - start) held latched do
        throw <| IO.userError s!"frame {frame}: unexpected attack {frame - start} frames after launch"
      attacks := attacks + 1
    if next 0x69 &&& 4 == 0 then launch := none
    else if prev 0x69 &&& 4 == 0 then launch := some frame
  return s!"{active} gameplay steps, {blocked} blocks, {positions} X checks, {sides} sides, " ++
    s!"{skipped} skipped calls, {attacks} airborne attacks"

def main (args : List String) : IO Unit := do
  let [route, input, trace] := args
    | throw <| IO.userError "expected onyx|skim PADS RAM"
  let (padHash, ramHash) ← match route with
    | "onyx" => pure ("8a654a5aae849b0f7562cbba324d5f4a1a3d0b07967869bf5aa3a69591e2c517",
                      "21eee5868327446f67bf28a0a91a7de957e4f9322ad22c14e4f0818c119da7bc")
    | "skim" => pure ("24e620e48508a4fecc593b56c6c349ab9aaea666c6c4882f875c48bbfb3b3ac8",
                      "2d2a4056a2ea41bff45b89dc44066e8f6c94fa9c0d7c833a841ffed2bee7126c")
    | _ => throw <| IO.userError "expected onyx or skim"
  let pads ← Lemurs.Fixture.load input "controller stream" 14256 padHash
  let ram ← IO.FS.withFile trace .read fun f => f.read (2048 * 14256 + 1)
  unless ram.size == 2048 * pads.size do
    throw <| IO.userError s!"expected {pads.size} complete 2,048-byte RAM rows, saw {ram.size} bytes"
  let report ← inspectRows pads ram (if route == "onyx" then 13011 else 12978)
  Lemurs.Fixture.verify ram "RAM stream" ramHash
  IO.println s!"{route}: {report}"
