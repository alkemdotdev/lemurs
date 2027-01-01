import Lemurs.NES.Games.KungFu.Timing

namespace Lemurs.NES.Games.KungFu.Timing.Tests

private def active : Sample := {mode := 2, floor := 4, x := 80}
private def playing : Progress := {
  previous := active, loads := #[10,20,30,40], ready := #[1,11,21,31,41]
  kills := #[4,14,24,34], stairs := #[6,16,26,36]}

private def defeated : Sample := {active with boss := 255}
private def stairs : Sample := {defeated with mode := 3, enemyInk := 720}
private def clear : Sample := {stairs with enemyInk := 0}

private def finish (last : Sample) : Except String Progress := do
  let p ← step playing 44 defeated
  let p ← step p 45 defeated -- Empty during play.
  unless p.finish.isNone do throw "early finish"
  let p ← step p 46 stairs
  let p ← step p 47 stairs
  let p ← step p 48 clear
  step p 49 last

#guard ((finish clear).toOption.bind (·.finish)) == some 48
#guard !(finish stairs).isOk
#guard !(step playing 44 stairs).isOk
#guard !(step playing 44 {defeated with lives := 2}).isOk
#guard !(step {} 1 {mode := 1, floor := 2}).isOk
#guard !(step {playing with kills := playing.kills.push 44} 46 {stairs with x := 81}).isOk
private def approach (x : Nat) : Progress :=
  {playing with previous := {defeated with x}, kills := playing.kills.push 44}
#guard (step (approach 81) 46 stairs).isOk
#guard !(step (approach 82) 46 stairs).isOk

private def opening (ink : Nat) : Except String Progress := do
  let p ← step {} 1 {mode := 1}
  let p ← step p 2 {mode := 2, readyInk := 1600}
  step p 3 {mode := 2, readyInk := ink}

#guard ((opening 0).toOption.map (·.ready)) == some #[3]
#guard !(opening 1).isOk

end Lemurs.NES.Games.KungFu.Timing.Tests
