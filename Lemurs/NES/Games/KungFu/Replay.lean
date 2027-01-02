import Lemurs.Core.Fixture
import Lemurs.NES.FrameReplay
import Lemurs.NES.ReplayProfile
import Lemurs.NES.Games.KungFu.Timing

namespace Lemurs.NES.Games.KungFu.Replay
open Timing

private structure CartridgeId where
  name : String
  mapper : Nat
  file_sha256 : String
  payload_sha256 : String
  deriving Lean.FromJson

private def decode (format : String) (bytes : ByteArray) : IO (Nat × ByteArray) := do
  let env ← cargoEnv
  let child ← do
    let (input, child) ← (← IO.Process.spawn {
      cmd := "cargo", env
      args := #["run", "--quiet", "--release", "--locked", "-p", "lemurs-nes-kungfu-search",
        "--bin", "decode", "--", format]
      stdin := .piped, stdout := .piped
    }).takeStdin
    input.write bytes
    input.flush
    pure child
  let packet ← child.stdout.readBinToEnd
  unless (← child.wait) == 0 && packet.size > 1 do
    throw <| IO.userError "invalid Game A recording"
  return (packet[0]!.toNat, packet.extract 1 packet.size)

/-- Use native 256 × 240 palette indices. The QuickNES reference suppresses
    eight rows at each edge. All rectangles here use uncropped coordinates. -/
private def ink (pixels : ByteArray) (first x y width height : Nat) : Nat := Id.run do
  let bg := pixels[256 * (115 - first) + 38]!
  let mut total := 0
  for r in [y-first:y-first+height] do
    for col in [x:x+width] do
      if pixels[r*256+col]! != bg then total := total + 1
  return total

private def observe (f : FrameReplay.Picture) (first : Nat) (p : Progress) (wantExit : Bool) : Sample :=
  let r := f.ram
  let mode := r[0x51]!.toNat
  let floor := r[0x5f]!.toNat
  { mode, floor, lives := r[0x5c]!.toNat, boss := r[0x4a5]!.toNat
    x := r[0xd4]!.toNat + 256*r[0xe5]!.toNat, health := r[0x4a6]!.toNat
    readyInk := if mode == 2 && (p.previous.mode == 1 || p.firstBlankDue) then
      ink f.colors first 56 120 144 16 else 0
    enemyInk := if wantExit then ink f.colors first 88 138 127 44 else 0 }

/-- A digest of the 180 × 28 palette indices on the first rescue card.
    The original cartridge and rendered pixels stay local. -/
private def rescueLine (pixels : ByteArray) (first : Nat) : ByteArray := Id.run do
  let mut line := ByteArray.emptyWithCapacity 5040
  for y in [76-first:104-first] do
    line := line ++ pixels.extract (y*256+38) (y*256+218)
  return line

private def rescueSha := "7055360b6392cb91a081c729fc57162cf3f6548da8c53955331d50ce98fe86ad"

structure Receipt where
  game_sha256 : String
  input_sha256 : String
  engine : String
  headless : Bool
  clock : String := "Game A / first blank READY to enemies gone at final stairs"
  movie_rows : Nat
  startup_pictures : Nat
  ready : Array Nat
  boss_defeats : Array Nat
  stairs : Array Nat
  health_at_stairs : Array Nat
  floor_loads : Array Nat
  finish : Nat
  rescue : Nat
  elapsed_frames : Nat
  elapsed_ms : Nat
  deriving Lean.ToJson

private def run (rom pads : ByteArray) (startup : Nat) (gameSha movieSha : String)
    (engine : FrameReplay.Engine) (headless : Bool) (profile : Option System.FilePath) :
    IO Receipt := do
  let (receipt, data) ← FrameReplay.withEngine engine rom fun advance ↦ do
    let mut p : Progress := {}
    let mut costs : ReplayProfile.Data := {}
    let mut rescue := none
    let mut reference := ByteArray.empty
    let mut started := false
    -- A release can leave Thomas in a jump. Run the neutral tail long enough
    -- to see the exit, rescue and 40 more consecutive pictures of the card.
    for i in [1:startup + pads.size + 1201] do
      let row := i - startup
      let pad := if row ≥ 1 && row ≤ pads.size then pads[row-1]! else 0
      let wantReady := p.previous.mode == 1 || p.firstBlankDue
      let wantExit := p.previous.floor == 4 && p.kills.size == 5 &&
        p.finish.all (fun t => row ≤ t + 2)
      let wantCard := rescue.isSome || (p.finish.isSome && p.previous.mode == 6)
      let need := wantReady || wantExit || wantCard
      let capture : FrameReplay.Capture :=
        if !headless then (if need then .video else .state)
        else if wantReady || wantExit then .rows 115 182
        else if wantCard then .rows 76 104 else .ram
      let first := (← IO.ofExcept capture.range).1
      let label := s!"picture {i}, movie clock {row}"
      let begin ← if profile.isSome then IO.monoNanosNow else pure 0
      let f ← try advance i pad 0 capture catch e => throw <| IO.userError s!"{label}: {e}"
      let after ← if profile.isSome then IO.monoNanosNow else pure 0
      if !started then
        if pad == 8 then
          unless f.ram[0x51]! == 1 && f.ram[0x5f]! == 0 && f.ram[0x5c]! == 3 do
            throw <| IO.userError s!"{label}: Start did not enter 1P Game A"
          started := true
        else if i > 4 && f.ram[0x51]! != 0 then
          throw <| IO.userError s!"{label}: game started before Start"
      if started then
        let s := observe f first p wantExit
        p ← IO.ofExcept ((step p row s).mapError fun e => s!"{label}: {e}")
        if wantCard then
          let line := rescueLine f.colors first
          if rescue.isSome then
            unless s.mode == 6 && line == reference do
              throw <| IO.userError s!"{label}: unstable rescue text"
          else if s.mode == 6 && (← Lemurs.Fixture.sha256 line) == rescueSha then
            rescue := some row
            reference := line
      if profile.isSome then
        costs := ReplayProfile.record costs i (after - begin) ((← IO.monoNanosNow) - after)
      if let some shown := rescue then
        if row == shown + 40 then
          let some finish := p.finish | throw <| IO.userError "missing final stairs"
          let elapsed := finish - p.ready[0]!
          let receipt : Receipt := {
            game_sha256 := gameSha, input_sha256 := movieSha, engine := engine.name, headless
            movie_rows := pads.size, startup_pictures := startup
            ready := p.ready, boss_defeats := p.kills, stairs := p.stairs
            health_at_stairs := p.health, floor_loads := p.loads
            finish, rescue := shown, elapsed_frames := elapsed, elapsed_ms := milliseconds elapsed }
          return (receipt, costs)
    throw <| IO.userError s!"no confirmed rescue after {pads.size} inputs and 1200 neutral frames ({p.kills.size} bosses, {p.stairs.size} stairs)"
  if let some path := profile then ReplayProfile.save path engine.name "kungfu" headless data
  return receipt

def cli (args : List String) : IO Unit := do
  let usage := "usage: nes-kungfu IMAGE --movie FILE [--engine lean|native|event-driven|compare|compare-event-driven] [--profile FILE] [--headless]"
  let image :: "--movie" :: movie :: flags := args | throw <| IO.userError usage
  let (engine, rest) ← match flags with
    | "--engine" :: name :: tail => do pure (← IO.ofExcept (FrameReplay.parse name), tail)
    | _ => pure (FrameReplay.Engine.lean, flags)
  let (profile, rest) := match rest with
    | "--profile" :: path :: tail => (some (System.FilePath.mk path), tail)
    | _ => (none, rest)
  unless rest.isEmpty || rest == ["--headless"] do throw <| IO.userError usage
  let json ← IO.FS.readFile "Lemurs/NES/Games/KungFu/cartridge.json"
  let id ← IO.ofExcept <| (Lean.Json.parse json).bind (Lean.fromJson? (α := CartridgeId))
  unless id.mapper == 0 do throw <| IO.userError "expected mapper 0"
  let rom ← Lemurs.Fixture.load image id.name 40976 id.file_sha256
  Lemurs.Fixture.verify (rom.extract 16 rom.size) "PRG and CHR" id.payload_sha256
  let limit := 32 * 1024 * 1024
  let bytes ← IO.FS.withFile movie .read fun h => h.read (limit + 1).toUSize
  unless bytes.size ≤ limit do throw <| IO.userError "recording exceeds 32 MiB"
  let (startup, pads) ← decode ((System.FilePath.mk movie).extension.getD "") bytes
  let receipt ← run rom pads startup id.file_sha256 (← Lemurs.Fixture.sha256 bytes)
    engine (!rest.isEmpty) profile
  IO.println (Lean.toJson receipt).compress

end Lemurs.NES.Games.KungFu.Replay

def main (args : List String) : IO UInt32 := do
  try
    Lemurs.NES.Games.KungFu.Replay.cli args
    return 0
  catch e =>
    match e with
    | .userError message => IO.eprintln message
    | _ => IO.eprintln "cannot read local cartridge or movie"
    return 1
