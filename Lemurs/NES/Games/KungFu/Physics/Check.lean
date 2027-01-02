import Lemurs.NES.Games.KungFu.Physics
import Lemurs.Core.Fixture
import Lean.Data.Json

/-! Private, post-frame QuickNES trace check. No playback, ranking or state restoration. -/
open Lemurs.NES.Games.KungFu.Physics

private abbrev Row := Nat → UInt8

private def word (lo hi : UInt8) : UInt16 :=
  lo.toUInt16 + 256 * hi.toUInt16

private def playerX (r : Row) := word (r 0xd4) (r 0xe5)

private def actorX (r : Row) (slot : Fin 6) :=
  word (r (0xce + slot.val)) (r (0xdf + slot.val))

private def actor (r : Row) (slot : Fin 6) : Walk.Actor :=
  let i := slot.val
  ⟨r (0x87 + i), r (0x4ea + i) &&& 1 == 1, word (r (0x4dc + i)) (r (0x4e3 + i))⟩

/-- Predict movement without reading the stored sides or distances. -/
private def fromPositions (r : Row) (direction : Option Walk.Direction) : Option Walk.Direction :=
  Geometry.permitted direction (playerX r) (actorX r) (fun i => r (0x87 + i.val))

private def check (frame : Nat) (what : String) (expected actual : Int) : IO Unit := do
  unless expected == actual do
    throw <| IO.userError s!"frame {frame}, {what}: expected {expected}, saw {actual}"

private def camera (goal : Walk.Direction) (r : Row) : Camera.State :=
  let scroll := (word (r 0x12) (r 0x65)).toNat
  let byte : Int := (r 0x64).toNat
  Camera.normalize goal scroll (if byte < 128 then byte else byte - 256)

/-- Check both camera bytes and the edge signal, including attempts that clip
the last pixel. Floor numbering starts at zero in RAM. -/
private def cameraStep (frame : Nat) (prev next : Row) (dx : Int) : IO Bool := do
  let left := prev 0x5f % 2 == 0
  let goal := if left then Walk.Direction.left else .right
  let oriented (x : Int) := if left then x else 1792 - x
  let state := camera goal prev
  unless state.legal do throw <| IO.userError s!"frame {frame-1}: invalid camera {repr state}"
  check (frame-1) "floor direction" (if left then 0 else 1) (prev 0x372).toNat
  check (frame-1) "world X from camera" (oriented state.x) (playerX prev).toNat
  let (after, stairs) := Camera.step state (if left then dx else -dx)
  let actual := camera goal next
  check frame "scroll toward stairs" after.scroll actual.scroll
  check frame "signed offset toward stairs" after.offset actual.offset
  check frame "clipped world X" (oriented after.x) (playerX next).toNat
  check frame "mode after walking" (if stairs then 3 else 2) (next 0x51).toNat
  return stairs

/-- The article uses one-based post-frame readings. The gate on this row governs
the following step, including the hypothetical Left during the Giant wait. -/
private def checkSpacing (pads : ByteArray) (post : Nat → Row) : IO Unit := do
  let reading (frame floor x fraction bossX : Nat) := do
    let r := post frame
    check frame "dispatch" 1 (r 0x50).toNat
    check frame "mode" 2 (r 0x51).toNat
    check frame "floor" floor ((r 0x5f).toNat + 1)
    check frame "Thomas X" x (playerX r).toNat
    check frame "fraction" fraction (r 0x49e).toNat
    check frame "saved direction" (if frame < 7317 then 0 else 2) (r 0x67).toNat
    check frame "recovery timer" 0 (r 0x23).toNat
    let kind : UInt8 := if floor == 3 then 5 else 7
    let bosses := (List.finRange 6).filter fun i =>
      r (0x80 + i.val) != 0 && (actor r i).kind == kind
    unless bosses == [5] do
      throw <| IO.userError s!"frame {frame}: expected kind {kind} in slot 5 only, saw {bosses}"
    check frame "boss X" bossX (actorX r 5).toNat
    let blockers := (List.finRange 6).filter fun i => Walk.blocks .left (actor r i)
    let expected : List (Fin 6) := if 12911 ≤ frame && frame < 12915 then [5] else []
    unless blockers == expected do
      throw <| IO.userError s!"frame {frame}: expected Left blockers {expected}, saw {blockers}"
  -- Frame 7292 supplies the saved direction for the first stationary update.
  for frame in [7292:7318] do reading frame 3 299 224 281
  let left := (List.range' 7293 25).countP fun frame => pads[frame - 1]! &&& 64 != 0
  check 7317 "Left inputs over 25 updates" 7 left
  reading 7318 3 297 0 281
  reading 7319 3 296 32 281
  reading 12910 5 282 192 263
  for frame in [12911:12915] do reading frame 5 281 224 263
  reading 12915 5 281 224 254
  reading 12916 5 279 0 254

/-- The camera article pairs the same projected positions on opposite floors. -/
private def checkEdgeFrames (post : Nat → Row) : IO Unit := do
  let sample (frame floor scroll : Nat) (edge : Int) (x fraction mode : Nat) := do
    let r := post frame
    let raw := camera .left r
    check frame "floor" floor ((r 0x5f).toNat + 1)
    check frame "camera scroll" scroll raw.scroll
    check frame "signed offset" edge raw.offset
    check frame "world X" x (playerX r).toNat
    check frame "walking fraction" fraction (r 0x49e).toNat
    check frame "mode" mode (r 0x51).toNat
  sample 7429 3 64 0 192 128 2
  sample 7486 3 64 64 128 160 2
  sample 7528 3 64 111 81 224 2
  sample 7529 3 64 112 80 0 3
  sample 9985 4 1472 0 1600 192 2
  sample 10042 4 1472 (-64) 1664 224 2
  sample 10083 4 1472 (-111) 1711 0 2
  sample 10084 4 1472 (-112) 1712 32 2
  sample 10085 4 1472 (-112) 1712 64 3

private def inspectRows (pads ram : ByteArray) (skim : Bool) : IO String := do
  let row (i : Nat) : Row := fun offset => ram[2048*i + offset]!
  if skim then
    checkSpacing pads (fun frame => row (frame - 1))
    checkEdgeFrames (fun frame => row (frame - 1))
  let walkStart := if skim then 12978 else 13011
  let start := row (walkStart - 1)
  check walkStart "final approach X" 242 (playerX start).toNat
  check walkStart "final approach fraction" 32 (start 0x49e).toNat
  let mut launch := none
  let mut active := 0
  let mut blocked := 0
  let mut skipped := 0
  let mut attacks := 0
  let mut positions := 0
  let mut entries := 0
  let mut actors := 0
  let mut ties := 0
  let mut left256 := 0
  let mut right256 := 0
  let mut padMisses := 0
  let mut firstPadMiss := none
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
    let x := playerX prev
    unless x < 32768 do
      throw <| IO.userError s!"frame {i}: expected player X below 32768, saw {x}"
    for slot in List.finRange 6 do
      let s := slot.val
      let other := actorX prev slot
      unless other < 32768 do
        throw <| IO.userError s!"frame {i}: expected slot {s} X below 32768, saw {other}"
      let cached := actor prev slot
      if prev (0x80 + s) == 0 then
        check i s!"inactive slot {s} kind" 0 cached.kind.toNat
        continue
      let left := Walk.leftOfPlayer x other
      check i s!"actor {s} side" (if left then 1 else 0) (prev (0x4ea + s)).toNat
      check i s!"actor {s} distance" (Geometry.stored x other).toNat cached.distance.toNat
      actors := actors + 1
      if x == other then ties := ties + 1
      if x.toNat == other.toNat + 256 then left256 := left256 + 1
      if other.toNat == x.toNat + 256 then right256 := right256 + 1
    let motion := fromPositions prev prior
    let cached := Walk.permitted prior (actor prev)
    unless motion == cached do
      throw <| IO.userError s!"frame {frame}: positions predict {repr motion}, stored gate gave {repr cached}"
    if lastWalk && motion != some .left then
      throw <| IO.userError s!"frame {frame}: expected uninterrupted leftward walk"
    if prior.isSome && motion.isNone then blocked := blocked + 1
    let (fraction, displacement) := Walk.step motion (prev 0x49e)
    check frame "walk fraction" fraction.toNat (next 0x49e).toNat
    if ← cameraStep frame prev next displacement then entries := entries + 1
    if next 0x51 == 2 then
      positions := positions + 1
      check frame "player X" (x.toNat + displacement) (playerX next).toNat
      -- Negative control: substitute this frame's horizontal input for the prior direction.
      let current := match pad &&& 192 with
        | 128 => some Walk.Direction.right
        | 64 => some Walk.Direction.left
        | _ => none
      let (_, wrongStep) := Walk.step (fromPositions prev current) (prev 0x49e)
      if wrongStep != displacement then
        if padMisses == 0 then firstPadMiss := some frame
        padMisses := padMisses + 1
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
  let some first := firstPadMiss | throw <| IO.userError "current pad predicted every position"
  check pads.size "first-clear stair entries" 5 entries
  return s!"{active} gameplay steps, {blocked} blocks, {positions} X checks, " ++
    s!"{active} camera predictions including {entries} stairs, " ++
    s!"{actors} actor sides and distances, {ties} ties, 256 px away ({left256} left, {right256} right), " ++
    s!"{padMisses} current-pad X errors (first on frame {first}), " ++
    s!"{skipped} skipped calls, {attacks} airborne attacks"

private def loadImage (image : String) : IO ByteArray := do
  let manifest ← IO.FS.readFile "Lemurs/NES/Games/KungFu/cartridge.json"
  let id ← IO.ofExcept (Lean.Json.parse manifest)
  let sha ← IO.ofExcept (id.getObjValAs? String "file_sha256")
  Lemurs.Fixture.load image "Kung Fu (USA)" 40976 sha

def main (args : List String) : IO Unit := do
  let usage := "expected onyx|skim PADS RAM [--rom ROM] [--pixels RGBA]"
  let route :: input :: trace :: opts := args | throw <| IO.userError usage
  let (image, rest) ← match opts with
    | "--rom" :: file :: tail => do pure (some (← loadImage file), tail)
    | _ => pure (none, opts)
  let pixels ← match rest with
    | ["--pixels", file] => pure (some file)
    | [] => pure none
    | _ => throw <| IO.userError usage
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
  Lemurs.Fixture.verify ram "RAM stream" ramHash
  let report ← inspectRows pads ram (route == "skim")
  IO.println s!"{route}: {report}"
  IO.println (← Modes.checkTrace pads ram)
  IO.println (← Arc.checkTrace pads ram)
  IO.println (← Spawns.checkTrace pads ram image)
  IO.println (← Knife.checkTrace pads ram)
  IO.println (← Boss.checkTrace route pads ram)
  IO.println (← Score.checkTrace pads ram)
  if let some path := pixels then
    IO.println (← Display.checkPixels pads ram path)
  else
    IO.println (← Display.checkTrace pads ram)
