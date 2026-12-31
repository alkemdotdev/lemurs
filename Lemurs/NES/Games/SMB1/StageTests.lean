import Lemurs.NES.Games.SMB1.Stage

/-! Synthetic observations exercise the grading boundary without a cartridge. -/
namespace Lemurs.NES.Games.SMB1.Stage.Tests

#guard (startFrame ⟨#[0, 0, 8, 0xf3]⟩).toOption == some 3
#guard (startFrame ⟨#[0, 0]⟩).toOption.isNone
#guard (startFrame ⟨#[1, 8]⟩).toOption.isNone
#guard (startFrame ⟨#[0, 9]⟩).toOption.isNone
#guard (startFrame ⟨#[0, 8, 0, 8]⟩).toOption.isNone
#guard (startFrame ⟨#[0, 8, 0, 4]⟩).toOption.isNone
#guard (startFrame ⟨Array.replicate (limit + 1) 0⟩).toOption.isNone

private def title : Sample := ⟨0, 3, 0, 0, 0, 0, 2, 0, 0, false⟩
private def launch := {title with mode := 1, task := 0}
private def play := {launch with task := 3, routine := 8}
private def castle := {play with routine := 5}
private def changed := {castle with level := 1, area := 1, task := 0}
private def intermission := {changed with task := 1, routine := 0}
private def card := {intermission with card := true}
private def playingNext := {play with level := 1, area := 1}

private def run (samples : List Sample) : Except String (Nat × Nat) := do
  let j ← samples.foldlM (fun j s => Judge.step j 2 s) {}
  j.result

private def throughCastle := [title, launch, play, castle]
private def finish := throughCastle ++ [changed, card, card]

#guard (run finish).toOption == some (5, 6)
#guard (run (finish ++ [title, card])).toOption == some (5, 6)
#guard (run (finish.dropLast)).toOption.isNone
#guard (run (throughCastle ++ [changed, card, changed, card, card])).toOption.isNone
#guard (run (throughCastle ++ [changed, changed])).toOption.isNone
#guard (run [title, launch, play, changed, card, card]).toOption.isNone
#guard (run [title, launch, castle, changed, card, card]).toOption.isNone
#guard (run [title, title, play, castle, changed, card, card]).toOption.isNone
#guard (run [title, launch, play, castle, card, card]).toOption.isNone
#guard (run [title, launch, play, castle, changed, play, card, card]).toOption.isNone

private def withGap (gap : List Sample) :=
  (run (throughCastle ++ [changed] ++ gap ++ [card, card])).toOption

#guard withGap [changed, intermission, intermission] == some (5, 9)
#guard (withGap [playingNext]).isNone
#guard (withGap [intermission, playingNext, intermission]).isNone
#guard (withGap [intermission, changed]).isNone
#guard (withGap [{intermission with routine := 8}]).isNone
#guard (withGap [{changed with card := true}]).isNone

private def rejected (sample : Sample) : Bool :=
  (run ([title, launch, play, sample, castle, changed, card, card])).toOption.isNone

#guard rejected {play with lives := 1}
#guard rejected {play with routine := 11}
#guard rejected {play with player := 1}
#guard rejected {play with twoPlayer := 1}
#guard rejected {play with world := 1}
#guard rejected {play with mode := 0}
#guard rejected {play with card := true}
#guard rejected {play with area := 1}

/- Only tile 2 has ink in this synthetic font. Move one pixel or change one
   palette index and the center label must fail to match. -/
private def font := (ByteArray.mk (Array.replicate 40976 0)).set! (16 + 32768 + 4096 + 32) 128
private def blank := ByteArray.mk (Array.replicate (256 * 240) 15)
private def ink := 80 * 256 + 152

#guard hasCard font (blank.set! ink 48)
#guard !hasCard font (blank.set! (ink + 1) 48)
#guard !hasCard font (blank.set! ink 47)
#guard !hasCard font blank
#guard !hasCard font ByteArray.empty

end Lemurs.NES.Games.SMB1.Stage.Tests
