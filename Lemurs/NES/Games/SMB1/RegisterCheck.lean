import Lemurs.NES.FrameEnd

/-! The observed differences belong to these three recordings, never to the console model. -/
namespace Lemurs.NES.Games.SMB1.RegisterCheck

structure Summary where
  equal : Nat := 0
  cpuVisible : Nat := 0
  rawOnly : Nat := 0
  first : Option String := none
  recovered : Option String := none
  firstRawOnly : Option String := none

-- The same status poll occurs before any of the three scripts presses a button.
private def poll : FrameEnd := ⟨2, 0x800f, 57063, 240, 7, 0x10, 255, 0, 0x24, 255⟩

/-- Require exactly the two recorded differences. The full digests also catch shared drift. -/
def check (summary : Summary) (lean ref : FrameEnd) : Except String Summary := do
  let delta := lean.differences ref
  let allowed := if lean.frame == 2 then
      lean == poll && ref == { poll with a := 0, p := 0x26 }
    else if lean.frame ≥ 7 then
      lean.p &&& 0x20 != 0 && ref == { lean with p := lean.p ^^^ 0x20 }
    else lean == ref
  unless allowed do
    if lean == ref then
      let expected := if lean.frame == 2 then "A=$10/$00 P=$24/$26" else "P bit 5=1/0"
      throw <| s!"expected (Lean/TetaNES) {expected}, both reported " ++
        s!"A=${lean.a.toUInt8.toBitVec.toHex} P=${lean.p.toUInt8.toBitVec.toHex}"
    throw s!"unexpected difference (Lean/TetaNES) {delta}"
  if lean.architectural != ref.architectural then
    return { summary with
      cpuVisible := summary.cpuVisible + 1,
      first := summary.first.or (some s!"{lean.location} {delta}") }
  let recovered := if summary.first.isSome then summary.recovered.or (some lean.location)
                   else summary.recovered
  if lean != ref then
    return { summary with
      recovered, rawOnly := summary.rawOnly + 1,
      firstRawOnly := summary.firstRawOnly.or (some s!"{lean.location} {delta}") }
  return { summary with recovered, equal := summary.equal + 1 }

def Summary.report (s : Summary) : String :=
  String.intercalate "\n" <| [
    some s!"Register rows: {s.equal} identical, {s.cpuVisible} CPU-visible, {s.rawOnly} raw P only",
    s.first.map (s!"First CPU-visible difference (Lean/TetaNES) {·}"),
    s.recovered.map (s!"CPU registers agree again at {·}"),
    s.firstRawOnly.map (s!"First raw P only (Lean/TetaNES) {·}")
  ].filterMap id

-- Change each field separately, including the direction and onset of the raw bit.
#guard Id.run do
  let r := { poll with frame := 7, p := 0xa5 }
  let t := { r with p := 0x85 }
  let ok := fun a b ↦ (check {} a b).isOk
  unless ok r t && !ok t r && !ok r r && !ok { r with frame := 6 } { t with frame := 6 } do
    return false
  for other in [{ t with frame := 8 }, { t with pc := t.pc + 1 }, { t with cycles := t.cycles + 1 },
                { t with scanline := 241 }, { t with dot := 8 }, { t with a := 0 },
                { t with x := 0 }, { t with y := 1 }, { t with sp := 0 }] do
    if ok r other then return false
  for bit in [:8] do
    let other := { t with p := t.p ^^^ (1 <<< bit) }
    if ok r other || ((other.flags == t.flags) != (bit == 4 || bit == 5)) then return false
  return true

#guard Id.run do
  let t := { poll with a := 0, p := 0x26 }
  let next := { poll with frame := 3 }
  let .error reason := check {} next { next with dot := 8 } | return false
  unless reason == "unexpected difference (Lean/TetaNES) dot=7/8" do return false
  let .ok mismatch := check {} poll t | return false
  let .ok recovered := check mismatch next next | return false
  return recovered.cpuVisible == 1 && recovered.equal == 1 &&
    recovered.recovered == some next.location &&
    !(check {} poll poll).isOk && !(check {} poll { t with p := 0x24 }).isOk &&
    !(check {} next { t with frame := 3 }).isOk

end Lemurs.NES.Games.SMB1.RegisterCheck
