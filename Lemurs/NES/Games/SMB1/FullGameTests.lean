import Lemurs.NES.Games.SMB1.FullGame

/-! No cartridge needed. Exercise both clocks and reject near misses. -/
namespace Lemurs.NES.Games.SMB1.FullGame.Tests

#guard (firstStart ⟨#[1,0,0,0,0,0,0,8,0]⟩).toOption == some 2
#guard (firstStart ⟨#[1,0,0,0,0,8]⟩).toOption.isNone
#guard (firstStart ⟨#[1,0,0,0,8,0,2,0,0]⟩).toOption.isNone
#guard (firstStart ⟨#[1,0,0,0,8,0,0]⟩).toOption.isNone
#guard FCEUX.movieRow 41 == 42 && FCEUX.movieRow 3456 == 3457
#guard nanoseconds 189 == 35200
#guard scoreMilliseconds true 302778405 3389 == 56390
#guard scoreMilliseconds false 0 17868 == 297310
#guard scoreMilliseconds false 0 67117 == 1116777
#guard Id.run do
  let row := { (default : FrameEnd) with scanline := 241, dot := 8, cycles := 483 }
  let plane := ByteArray.empty
  return FrameReplay.Picture.boundary ⟨row, plane, plane, plane⟩ == 1100

private def check (category : Route) (samples : List (Sample × Bool)) :
    Except String Progress := do
  let mut p : Progress := {}
  let mut i := 0
  for (sample, ending) in samples do
    i := i + 1
    p ← step category p i sample ending
  return p

private def play (w s : Nat) : Sample × Bool := (⟨1,w,s⟩,false)
private def win (w s : Nat) : Sample × Bool := (⟨2,w,s⟩,false)
private def confirm : Sample × Bool := (⟨2,8,4⟩,true)
private def castle := [play 1 1, play 1 4, win 1 4]
private def ending := castle ++ [play 8 4, win 8 4]
private def allStages := (List.range 32).map fun n ↦ play (1+n/4) (1+n%4)

#guard (check .axe castle).toOption.any (·.victory.isNone)
#guard (check .axe ending).toOption.any fun p ↦ p.victory == some 5 && !p.confirmed
#guard (check .axe (ending ++ [confirm])).toOption.any (!·.confirmed)
#guard (check .axe (ending ++ [confirm, win 8 4, confirm])).toOption.any (!·.confirmed)
#guard (check .axe (ending ++ [confirm,confirm])).toOption.any fun p ↦
  p.confirmed && p.victory == some 5 && p.prompt == some 6
#guard (check .axe (ending ++ [play 8 4])).toOption.isNone
#guard (check .warpless ending).toOption.isNone
#guard (check .warpless (allStages ++ [win 8 4,confirm,confirm])).toOption.any (·.confirmed)
#guard (check .any [play 1 1,play 1 2,win 8 2]).toOption.any (·.victory == some 3)
#guard (check .axe [play 1 1,play 1 2,win 8 2]).toOption.isNone

#guard (needsConfirmation {} 100).toOption.isNone
#guard (needsConfirmation { victory := some 99 } 100).toOption == some true
#guard (needsConfirmation { victory := some 99, confirmed := true } 100).toOption == some false

private def ref : Reference := ⟨"input", 12, 3, #[10,10]⟩
private def item : Listing :=
  { id := "test", metric := "any", replay := some ref, elapsedFrames := some 8 }
private def rule : Metric := ⟨"any", .elapsed⟩
private def catalog : Catalog := ⟨#[rule], #[item]⟩

#guard (Lean.fromJson? (α := Listing) (Lean.Json.mkObj [("id","test"),("metric","any")])).isOk
#guard (lookup catalog "input").isOk
#guard (lookup {catalog with runs := #[item,item]} "input").toOption.isNone
#guard (lookup catalog "other").toOption.isNone
#guard (lookup {catalog with runs := #[{item with replay := some {ref with finishes := #[10,11]}}]}
  "input").toOption.isNone
#guard (clockFor {catalog with metrics := #[{rule with clock := .movie}]} item).toOption.isNone
#guard (clockFor catalog {item with movieFrames := some 12}).toOption.isNone
#guard (clockFor {catalog with metrics := #[{rule with clock := .movie}]}
  {item with movieFrames := some 12, elapsedFrames := none}).toOption.isNone
#guard (firstStart ⟨#[0,0,0,0,0,0,0,8,0]⟩).toOption == some 2
#guard (leader catalog "warps").toOption.isNone
#guard (leader catalog "unknown").toOption.isNone
#guard (leader {catalog with runs := #[{item with excluded := some true}]} "any").toOption.isNone
#guard (leader {catalog with runs := #[{item with elapsedFrames := some 7}]} "any").toOption.isNone
#guard (leader {catalog with runs := #[{item with replay := some {ref with finishes := #[13,13]}}]}
  "any").toOption.isNone
#guard Id.run do
  let evidence := {ref with inputSha256 := "new", finishes := #[9,9]}
  let faster := {item with id := "next", elapsedFrames := some 7, replay := some evidence}
  let some b := (leader {catalog with runs := #[item,faster]} "any").toOption | return false
  return b.id == "next" && comparison b 7 11 == "tie" && comparison b 6 11 == "faster" &&
    comparison b 8 8 == "slower"
#guard Id.run do
  let film := {item with metric := "warps", movieFrames := some 12, elapsedFrames := none}
  -- One recording can qualify for two categories under different clocks.
  let both := Catalog.mk #[rule,⟨"warps",.movie⟩] #[item,film]
  let some b := (leader both "warps").toOption | return false
  return b.frames == 12 && comparison b 11 10 == "shorter_input" &&
    comparison b 11 11 == "later_victory" && comparison b 11 9 == "faster" &&
    comparison b 12 10 == "tie"

-- An invented solid font checks both line positions, scrolling and the
-- one-pixel near miss without redistributing the game's font or screen.
private def panel (start : Nat) : ByteArray := Id.run do
  let mut pixels : ByteArray := ⟨Array.replicate (256 * 240) 15⟩
  for y in [:8] do
    for x in [:136] do
      pixels := pixels.set! ((160+y)*256 + start + x) 48
      if 16 ≤ x && x < 120 then
        pixels := pixels.set! ((144+y)*256 + start + x) 48
  return pixels

#guard Id.run do
  let font : ByteArray := ⟨Array.replicate 40976 255⟩
  let pixels := panel 52
  let strip := pixels.extract (144 * 256) (168 * 256)
  return hasEnding font pixels && hasEnding font (panel 64) &&
    hasEnding font strip 144 && !hasEnding font strip 143 &&
    !hasEnding font (strip.set! 75 15) 144 &&
    !hasEnding font (pixels.set! (160 * 256 + 140) 15) &&
    !hasEnding font (pixels.set! (144 * 256 + 111) 15) &&
    !hasEnding font ⟨#[]⟩

end Lemurs.NES.Games.SMB1.FullGame.Tests
