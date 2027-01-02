import Lemurs.NES.Games.PunchOut.Timing

/-! Synthetic fights for the judge. Each rejected case changes one thing. -/
namespace Lemurs.NES.Games.PunchOut.Timing.Tests
open Clock

private def waiting (fight : Nat) : Sample :=
  { opponent := ((roster[fight]?.map (·.2)).getD (9, 9)), over := 255 }

/-- Ring the bell, let the clock run for 10 frames and knock the opponent out. -/
private def fightRows (fight : Nat) : Array Sample := Id.run do
  let idle := waiting fight
  let mut rows := #[idle]
  for n in [1:11] do
    rows := rows.push { idle with started := 1, clock := run 1273 n {} }
  let hit := { idle with started := 1, clock := run 1273 11 {}, halted := 1, down := 1,
                         falls := 1, opponentHealth := 0 }
  return (rows.push hit).push { hit with over := 1 }

private def play (rows : Array Sample) : Except String Progress :=
  (rows.toList.zipIdx 1).foldlM (init := {}) fun p (s, row) ↦ step p row s

private def career : Array Sample :=
  (Array.range roster.size).flatMap fightRows

/-- Stand still for `n` pictures after the bell in the first fight. -/
private def stalled (n : Nat) : Array Sample :=
  let rows := career
  rows.extract 0 2 ++ Array.replicate n { rows[1]! with halted := 1 } ++ rows.extract 2 rows.size

private def value (category : Category) (rows : Array Sample) (inputs : Nat) : Option Nat :=
  ((play rows).bind fun p ↦ score category inputs p rows.size).toOption.map (·.value)

#guard career.size == 182
-- The last knockdown is on row 181 and the win on row 182.
#guard value .realTime career 182 == some 181
-- 11 clock frames read 0.54 and the game draws 0.61.
#guard value .gameClock career 182 == some (14 * 61)
-- A recording may end up to 1,200 pictures before the win.
#guard value .realTime career 1 == some 181
#guard value .realTime (stalled 1018) 1 == some 1199
#guard value .realTime (stalled 1019) 1 == none

-- Near miss: 14 fights where Tyson falls and the recording stops before the win.
#guard value .realTime career.pop 181 == none
-- 13 wins do not finish the game.
#guard value .realTime ((Array.range 13).flatMap fightRows) 169 == none
-- A password start skips Glass Joe.
#guard !(play (fightRows 13)).isOk

/-- Change one sample of the first fight. -/
private def edit (i : Nat) (f : Sample → Sample) : Except String Progress :=
  play ((fightRows 0).modify i f)

#guard (edit 0 id).isOk
-- The clock skips one frame.
#guard !(edit 5 fun s ↦ { s with clock := run 1273 7 {} }).isOk
-- The same readings at Mr. Sandman's rate.
#guard !(edit 5 fun s ↦ { s with rate := 954 }).isOk
-- Little Mac is the one on the floor.
#guard !(edit 12 fun s ↦ { s with down := 2 }).isOk
-- The opponent falls with 1 health left.
#guard !(edit 11 fun s ↦ { s with opponentHealth := 1 }).isOk
-- Round 2 is outside this judge.
#guard !(edit 5 fun s ↦ { s with round := 2 }).isOk

-- The halt limit only applies to the game's clock.
#guard value .gameClock (stalled 120) 400 == some (14 * 61)
#guard value .gameClock (stalled 121) 400 == none
#guard value .realTime (stalled 121) 400 == some 302

-- A jump to the next second counts no clock frame by itself.
#guard ((edit 5 fun s ↦ { s with clock := finishSecond (run 1273 4 {}) }).toOption).isNone
#guard (do
  let p ← step {} 1 (waiting 0)
  let p ← step p 2 { waiting 0 with started := 1, clock := finishSecond (run 1273 1 {}) }
  let p ← step p 3 { waiting 0 with started := 1, clock := tick 1273 (finishSecond (run 1273 1 {})) }
  return (p.clockFrame, p.previous.clock.memory, p.events.size)).toOption == some (2, 105, 2)

end Lemurs.NES.Games.PunchOut.Timing.Tests
