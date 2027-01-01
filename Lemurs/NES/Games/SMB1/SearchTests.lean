import Lemurs.NES.Games.SMB1.Search

/-! Every test runs without a commercial image. The small model uses
    the same replay loop, two-line font check and proposal order. -/
namespace Lemurs.NES.Games.SMB1.Search.Tests
open FullGame

private def flags := ["--from-row","5","--to-row","8","--budget","5"]
private def both := ["--port","2","--buttons","a,B"]

#guard (parse (flags ++ both)).toOption.any fun p ↦
  edits p == #[⟨5,2,"A",1⟩,⟨5,2,"B",2⟩,⟨6,2,"A",1⟩,⟨6,2,"B",2⟩,⟨7,2,"A",1⟩]
#guard (parse (flags ++ ["--delete-row","--cold"])).toOption.any (·.cold)
#guard !(parse (flags ++ ["--port","2","--buttons","A,a"])).isOk
#guard !(parse (flags ++ ["--port","3","--buttons","A"])).isOk
#guard !(parse (flags ++ ["--port","1","--buttons","Up,X"])).isOk
#guard !(parse (flags ++ both ++ ["--delete-row"])).isOk
#guard !(parse (["--from-row","2","--to-row","4","--budget","4097"] ++ both)).isOk

private def raw : ByteArray := ⟨#[1,0,0,0,8,0,0,1,2,0,4,8]⟩
#guard change raw ⟨3,2,"A",1⟩ == ⟨#[1,0,0,0,8,0,0,1,3,0,4,8]⟩
#guard change raw ⟨3,1,"A",1⟩ == ⟨#[1,0,0,0,8,0,0,0,2,0,4,8]⟩
#guard change raw ⟨3,0,"delete-row",0⟩ == ⟨#[1,0,0,0,8,0,0,4,8]⟩
#guard !improves .movie ⟨8,7,0,0,0⟩ ⟨7,7,0,0,0⟩
#guard !improves .movie ⟨8,6,0,0,0⟩ ⟨7,7,0,0,0⟩
#guard !improves .movie ⟨8,7,0,0,0⟩ ⟨8,6,0,0,0⟩

#guard Id.run do
  let ref : Reference := ⟨"reused",8,3,#[8,8]⟩
  let a : Listing := {id := "first", metric := "any", replay := some ref, elapsedFrames := some 6}
  let b : Listing := {id := "second", metric := "warps", replay := some ref, movieFrames := some 8}
  let slower := {ref with inputSha256 := "old", finishes := #[9,9], movieRows := 9}
  let catalog : Catalog := ⟨#[⟨"any","NTSC","elapsed","ms"⟩,⟨"warps","NTSC","movie","ms"⟩],
    #[a,b,{a with id := "old", replay := some slower, elapsedFrames := some 7}]⟩
  return (reviewed catalog "any" "reused").toOption.any (·.id == "first") &&
    (reviewed catalog "warps" "reused").toOption.any (·.id == "second") &&
    !(reviewed catalog "warps" "old").isOk && !(reviewed catalog "any" "old").isOk

-- A blank font over black pixels suffices for the two ending lines.
private def font : ByteArray := ⟨Array.replicate 40976 0⟩
private def pixels : ByteArray := ⟨Array.replicate (256*24) 15⟩
private def rows : ByteArray :=
  ⟨#[1,0,0, 0,0,0, 0,8,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,1]⟩

private structure Machine where
  last : Nat := 0
  mode : UInt8 := 0

-- Start on row 3. A on pad 2 enters victory. B on pad 2 misses the route.
private def core : Core Machine := ⟨fun _ ↦ {}, fun initial ↦ do
  let state ← IO.mkRef initial
  let advance : FrameReplay.BranchStep := fun i one two capture ↦ do
    let old ← state.get
    unless old.last + 1 == i do throw <| IO.userError "incorrect fork point"
    if two &&& 4 != 0 then throw <| IO.userError "machine failure"
    if two &&& 16 != 0 then return .error (i * 100)
    let mode := if one == 8 then 1 else if two &&& 1 != 0 then 2 else old.mode
    state.set ⟨i,mode⟩
    let ram : ByteArray := ⟨Array.replicate 2048 0⟩
    let world := if two &&& 2 != 0 then 8 else if i > 2 then 7 else 0
    let ram := ((ram.set! 0x770 mode).set! 0x75f world).set! 0x75c (if i > 2 then 3 else 0)
    let timing := {(default : FrameEnd) with frame := i, cycles := i*100, scanline := 240}
    return .ok ⟨timing, ram, if capture == .rows 144 168 then pixels else ⟨#[]⟩, ⟨#[]⟩⟩
  return (advance, state.get)⟩

private def seed : Target := ⟨"test","any","fake",.elapsed,some ⟨"fake",8,3,#[8,8]⟩⟩

private def test : IO Unit := do
  let plan ← IO.ofExcept (parse (flags ++ both))
  let shared ← campaign core font rows seed plan
  let cold ← campaign core font rows seed {plan with cold := true}
  unless shared.best == cold.best && shared.edit == cold.edit &&
      shared.trials.map (·.timing) == cold.trials.map (·.timing) &&
      shared.trials.map (·.comparison) == #["faster","rejected","faster","rejected","faster"] &&
      shared.trials.map (·.reason) == cold.trials.map (·.reason) &&
      shared.edit == some ⟨5,2,"A",1⟩ && shared.best.value == 3 &&
      shared.best.start_to_victory_ppu_dots == 900 &&
      shared.checkpoint_frames == 2 && cold.checkpoint_frames == 0 &&
      shared.trials.all (·.emulated_frames < 8) && cold.trials[0]?.any (·.emulated_frames == 7) do
    throw <| IO.userError "checkpoint and cold search disagree"
  let deletion ← IO.ofExcept (parse (flags ++ ["--delete-row"]))
  let removed ← campaign core font rows {seed with metric := "warps", clock := .movie} deletion
  unless removed.best.victory_row == 7 && removed.best.value == 7 &&
      removed.edit == some ⟨5,0,"delete-row",0⟩ && removed.trials.back?.any (·.timing.isNone) do
    throw <| IO.userError "expected the earliest tied deletion, and rejection at EOF"
  let tie ← campaign core font rows seed {plan with actions := #[⟨0,1,"A",1⟩]}
  unless tie.seed == tie.best && tie.edit.isNone do throw <| IO.userError "lost seed on tie"
  let jam ← campaign core font rows seed
    (← IO.ofExcept (parse (flags ++ ["--port","2","--buttons","Up,A"])))
  unless jam.trials[0]?.bind (·.reason) ==
      some "pad 2 Up on row 5 picture 4, FM2 row 5: CPU jam after 400 cycles" &&
      jam.edit == some ⟨5,2,"A",1⟩ do
    throw <| IO.userError "lost the jam evidence or the next branch"
  for (bad, expected) in [({plan with first := 3}, "after Start"),
      ({plan with last := 9}, "through victory"),
      ({plan with actions := #[⟨0,2,"Select",4⟩]}, "machine failure")] do
    try
      discard <| campaign core font rows seed bad
      throw <| IO.userError "a failing search returned a result"
    catch e => unless e.toString.contains expected do throw e

  -- The seed and the separate verification replay must each complete.
  for failBoot in [1,2] do
    let boots ← IO.mkRef 0
    let unstable : Core Machine := {core with resume := fun initial ↦ do
      if initial.last == 0 then
        boots.modify (· + 1)
        if (← boots.get) == failBoot then return (fun _ _ _ _ ↦ pure (.error 123),pure initial)
      core.resume initial}
    try
      discard <| campaign unstable font rows seed plan
      throw <| IO.userError "a jammed seed or verification returned a result"
    catch e => unless e.toString.contains "CPU jam after 123 cycles" do throw e

#eval test

-- Real CPU reads of both controllers just before the next picture. The
-- second branch changes both pads and cannot pollute the first snapshot.
private def fork : IO Unit := do
  let machine := Console.powerWith {} FCEUX.profile false
  let program : ByteArray := ⟨#[0xa9,1,0x8d,0x16,0x40,0xa9,0,0x8d,0x16,0x40,
    0xad,0x16,0x40,0x85,0x80,0xad,0x17,0x40,0x85,0x81,0x4c,20,0]⟩
  let ram := program.copySlice 0 machine.bus.ram 0 program.size
  let boot := {machine with
    cpu.pc := 0, bus.ram := ram,
    bus.ppu.scanline := 239, bus.ppu.dot := 240}
  let (cold, snapshot) ← FrameReplay.resume boot
  let saved ← snapshot
  let .ok first ← cold 1 1 0 .ram | throw <| IO.userError "unexpected CPU jam"
  let (other, _) ← FrameReplay.resume saved
  let .ok second ← other 1 0 1 .ram | throw <| IO.userError "unexpected CPU jam"
  let (repeatStep, _) ← FrameReplay.resume saved
  let .ok again ← repeatStep 1 1 0 .ram | throw <| IO.userError "unexpected CPU jam"
  IO.ofExcept (FrameReplay.check first again 0 "restored")
  unless first.ram[0x80]! &&& 1 == 1 && first.ram[0x81]! &&& 1 == 0 &&
      second.ram[0x80]! &&& 1 == 0 && second.ram[0x81]! &&& 1 == 1 do
    throw <| IO.userError "two-pad fork did not read the intended controllers"
  let invalid := {boot with bus.ram := ram.set! 0 0x02}
  let (jam, _) ← FrameReplay.resume invalid
  let .error cycle ← jam 1 0 0 .ram | throw <| IO.userError "jam produced a picture"
  let .error why := Console.runFrame invalid 0 0 | throw <| IO.userError "jam accepted"
  unless why == s!"CPU jam after {cycle} cycles" do throw <| IO.userError "jam counter changed"

#eval fork
end Lemurs.NES.Games.SMB1.Search.Tests
