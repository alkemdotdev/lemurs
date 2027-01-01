import Lemurs.NES.Games.SMB1.Search
import Lemurs.NES.Games.SMB1.ReplayIO
import Lemurs.Core.Fixture
import Lemurs.NES.Games.SMB1.RegisterCheck

/-! Replay the World 1-1 opening from power-on. The ROM and comparison streams stay local.
    See LeanReplay.md for the independent capture and the exact sampling boundary. -/
namespace Lemurs.NES.Games.SMB1.LeanReplay
open ReplayIO

-- SHA-256 of the 17,584 UTF-8 bytes of opening.json from #16, including its final LF.
-- This identifies the paired chart, independently of the 40,976-byte game image above.
private def openingJsonSHA := "e861c8be9e729445930d4082bddb1be8b966926773959b7abf70c9b11404ab86"
private def frames := 365
private def area := 256 * 240

private inductive Trial where
  | neutral | right | nostart
  deriving BEq

private structure Reference where
  name : String
  ram : String
  pixels : String
  timing : String
  leanRegisters : String
  tetaRegisters : String

-- Work RAM comes from the original TetaNES replay. The independent capture
-- checked the RGBA digests and supplied palette indices and aligned PC/clock rows.
-- The last two digests pin the complete raw register streams, including known differences.
private def reference : Trial → Reference
  | .neutral => ⟨"neutral",
      "4ebe84345e0e7b9b2d87e44e6cde32fee0cca79790d392ee1def3b1e46ea773a",
      "83fc73ff1040007451d56489a5df6edb5619b1f0a71c670240a07d8acf2a8f2b",
      "a9dfdc5e814bb5614ea4ff0949e8959dcd55a7ae6fc0c3ac50078faf2e7446ca",
      "d231763ff5f13e78b929695b8aa5d1d680101375622eaabefd37b7202deb1749",
      "ba4d7fd2655cb47c21b04115cbfff7c92fefe0216f46e63b87970f9d2ec37e99"⟩
  | .right => ⟨"right",
      "cac7a03d5cadd570b9aff27d5f82b3e894ad393d0c91c8cd8fa2e27e67833c7c",
      "0e34bd45e3fe4dd51825974dd598f5444c68e1ad9829ee92019d88a18787b6a8",
      "a9afdacecd42767d210e92b1242840876dc13a9020c0da6933a015418ab0fe97",
      "1867a46800779aa5c6bf8f695dfefc02a8cb7cfef6f865abfe3473ae3e8c03b6",
      "a3c5e061a84c02ee5163ce448e9d57d10ce1dc418f7129723eca5df5f3a38ba6"⟩
  | .nostart => ⟨"nostart",
      "82601ebd55ffaa454d271f444cfbb32eb1377e7e0caa3078b6b3c85e667decf9",
      "b86e293eb122c02ede7aca99a2074e9cfc0c704bf525b7d54082d0db81e304bd",
      "621059d67bba5aa8e9abeafa7bfc8e7516cea9cd53a039e77bb9fa894216fba8",
      "6f0f8187ddf25f88d205fb0b7d1274fd0516ff50e3b25d94f0dd3222b0214add",
      "1814f291ceeeae72e93a42e62655c5ed2bea0935dfa67256cd462929169d3900"⟩

private structure Pads where
  neutral : UInt8
  right : UInt8
  nostart : UInt8
  deriving Inhabited

private def Pads.input (p : Pads) : Trial → UInt8
  | .neutral => p.neutral
  | .right => p.right
  | .nostart => p.nostart

-- A strict numeric subset of CSV. Reject missing frames, wraparound and extra columns.
private def parseInputs (text : String) : Option (Array Pads) := do
  let header :: lines := text.lines.toList | none
  guard (header.toString == "frame,neutral,right,nostart")
  let mut rows := #[]
  for line in lines do
    let [f, n, r, c] := line.toString.splitOn "," | none
    guard (f == toString (rows.size + 1))
    let byte := fun (field : String) ↦ do
      let value ← field.toNat?
      guard (value ≤ 255 && field == toString value)
      pure value.toUInt8
    rows := rows.push ⟨← byte n, ← byte r, ← byte c⟩
  guard (rows.size == frames)
  return rows

private def inputCSV := include_str "opening-inputs.csv"
private def inputs := parseInputs inputCSV

#guard (parseInputs ("frame,neutral,right,nostart\n" ++ inputCSV)).isNone
#guard (parseInputs (inputCSV.replace "\n1,0,0,0\n" "\n1,0,256,0\n")).isNone
#guard (parseInputs (inputCSV.replace "\n2,0,0,0\n" "\n1,0,0,0\n")).isNone

-- These assertions check the experimental controls. The replay uses the actual file bytes.
#guard inputs.any fun rows ↦ Id.run do
  for i in [:rows.size] do
    let p := rows[i]!
    let frame := i + 1
    if p.neutral != (if frame == 120 then 8 else 0) then return false
    if p.nostart != (if frame ≥ 300 then 128 else 0) then return false
    if p.right != (p.neutral ||| p.nostart) then return false
  return true

private structure Trace where
  ram : ByteArray
  pixels : ByteArray
  x : Array Nat := #[]
  registers : Option (Array FrameEnd) := none

private def row (stream : ByteArray) (size i : Nat) : ByteArray :=
  stream.extract (i * size) ((i + 1) * size)

private def observe (s : Console.State) (trial : Trial) (i : Nat) (ref : Option Trace) :
    Except String Nat := do
  let p := s.bus.ppu.pixels
  unless s.bus.ram.size == 2048 && p.framebuffer.size == area do throw "incomplete frame"
  unless p.emphasis == ByteArray.mk (Array.replicate area 0) do throw "unexpected color emphasis"
  if let some r := ref then
    compareRow "RAM" s.bus.ram (row r.ram 2048 i)
    compareRow "pixel" p.framebuffer (row r.pixels area i)
  let mode := Console.peek s 0x0770
  if trial == .nostart then
    unless mode == 0 do throw "entered gameplay without Start"
  else if i + 1 ≥ 300 then
    unless mode == 1 && Console.peek s 0x075f == 0 && Console.peek s 0x075c == 0 do
      throw "expected World 1-1"
  return 256 * (Console.peek s 0x006d).toNat + (Console.peek s 0x0086).toNat

private inductive Comparison where
  | stored
  | localFiles (directory : System.FilePath)
  | fresh
  deriving BEq

/-- The reference gets only the verified cartridge and the same controller bytes.
    Collect RAM, palette indices and aligned registers in memory without a dump on disk. -/
private def freshReference (rom : ByteArray) (pads : Array Pads) (trial : Trial) : IO Trace := do
  let env ← cargoEnv
  let child ← do
    let (input, child) ← (← IO.Process.spawn {
      cmd := "cargo", env
      args := #["run", "--quiet", "--release", "--locked", "-p", "lemurs-nes-smb1-reference"]
      stdin := .piped, stdout := .piped
    }).takeStdin
    input.write rom
    input.write (ByteArray.mk (pads.map (·.input trial)))
    input.flush
    pure child
  let bytes ← child.stdout.readBinToEnd
  unless (← child.wait) == 0 do throw <| IO.userError "TetaNES reference replay failed"
  let boundary := frames * 2048
  let endPixels := boundary + frames * area
  unless bytes.size > endPixels do
    throw <| IO.userError "incomplete TetaNES reference stream"
  let registers ← IO.ofExcept (FrameEnd.decode (bytes.extract endPixels bytes.size) frames)
  return {
    ram := bytes.extract 0 boundary, pixels := bytes.extract boundary endPixels
    registers := some registers
  }

private def capture (rom : ByteArray) (trial : Trial) (mode : Comparison)
    (summary : Bool) : IO Trace := do
  let r := reference trial
  let some pads := inputs | throw <| IO.userError "invalid opening-inputs.csv"
  let ref ← match mode with
    | .stored => pure none
    | .fresh =>
      try
        some <$> freshReference rom pads trial
      catch e =>
        let detail := match e with
          | .userError message => message
          | _ => "check the Rust build and the reference stream"
        throw <| IO.userError s!"{r.name}: TetaNES cross-check failed, {detail}"
    | .localFiles root => do
      let ram ← Lemurs.Fixture.load (root / s!"{r.name}.wram") "RAM" (frames * 2048) r.ram
      let pixels ← Lemurs.Fixture.load (root / s!"{r.name}.pixels") "pixels"
        (frames * area) r.pixels
      pure (some { ram, pixels })
  let mut s ← IO.ofExcept (Console.load rom)
  let mut ram := ByteArray.emptyWithCapacity (frames * 2048)
  let mut pixels := ByteArray.emptyWithCapacity (frames * area)
  let mut x := #[]
  let mut timing := ByteArray.empty
  let mut registers := ByteArray.empty
  let mut tetaRegisters := ByteArray.empty
  let mut result : RegisterCheck.Summary := {}
  for i in [:frames] do
    let label := s!"{r.name} frame {i + 1}"
    s ← IO.ofExcept ((Console.runFrame s (pads[i]!.input trial) 0).mapError fun e ↦ s!"{label} {e}")
    let sample := FrameEnd.observe (i + 1) s
    let contextualize := fun e ↦ s!"{r.name} {sample.location} {e}"
    if let some rows := ref.bind (·.registers) then
      let other := rows[i]!
      result ← IO.ofExcept ((RegisterCheck.check result sample other).mapError contextualize)
      tetaRegisters := tetaRegisters ++ (other.row ++ "\n").toUTF8
    let pos ← IO.ofExcept ((observe s trial i ref).mapError contextualize)
    timing := timing ++ (sample.timing ++ "\n").toUTF8
    registers := registers ++ (sample.row ++ "\n").toUTF8
    x := x.push pos
    ram := ram ++ s.bus.ram
    pixels := pixels ++ s.bus.ppu.pixels.framebuffer
  Lemurs.Fixture.verify ram s!"{r.name} RAM" r.ram
  Lemurs.Fixture.verify pixels s!"{r.name} pixels" r.pixels
  Lemurs.Fixture.verify timing s!"{r.name} aligned TetaNES PC and clocks" r.timing
  Lemurs.Fixture.verify registers s!"{r.name} Lean registers" r.leanRegisters
  if mode == .fresh then
    Lemurs.Fixture.verify tetaRegisters s!"{r.name} TetaNES registers" r.tetaRegisters
  if summary then
    IO.println s!"{r.name} matched {frames} frames of inputs, work RAM and palette indices"
    if mode == .fresh then
      IO.println "Fresh aligned TetaNES 1.0.0 matched RAM, pixels, PC and clocks"
      IO.println result.report
    else
      IO.println s!"Stored aligned TetaNES trace matched PC and clocks for {frames} frames"
    if trial == .nostart then IO.println "No-Start control stayed out of gameplay"
  return { ram, pixels, x }

private inductive Output where
  | summary | chart | report
  deriving BEq

private def different (a b : ByteArray) : Nat := Id.run do
  if a == b then return 0
  let mut count := 0
  for i in [:a.size] do
    if a[i]! != b[i]! then count := count + 1
  return count

#guard different ⟨#[1, 2, 3]⟩ ⟨#[3, 2, 1]⟩ == 2

private def reportHeader := "frame,neutralX_px,rightX_px,differentPixels_px,differentRamBytes_B"

private def chartRow (a b : Nat) (same : Bool) : String :=
  "  {" ++ s!"\"neutralX\":{a},\"rightX\":{b},\"sameScreen\":{same}" ++ "}"

#guard chartRow 40 41 false == "  {\"neutralX\":40,\"rightX\":41,\"sameScreen\":false}"

/-- Verify both products from the measured paths before printing either file. -/
private def compareOpening (neutral right : Trace) (output : Output) : IO Unit := do
  let mut rows := #[]
  let mut csv := #[reportHeader]
  let mut screen := none
  let mut position := none
  for i in [:frames] do
    let a := neutral.x[i]!
    let b := right.x[i]!
    let pixels := different (row neutral.pixels area i) (row right.pixels area i)
    let ram := different (row neutral.ram 2048 i) (row right.ram 2048 i)
    if pixels != 0 && screen.isNone then screen := some (i + 1)
    if a != b && position.isNone then position := some (i + 1)
    rows := rows.push (chartRow a b (pixels == 0))
    csv := csv.push s!"{i + 1},{a},{b},{pixels},{ram}"
  let json := "[\n" ++ String.intercalate ",\n" rows.toList ++ "\n]\n"
  let report := String.intercalate "\n" csv.toList ++ "\n"
  Lemurs.Fixture.verify json.toUTF8 "opening.json" openingJsonSHA
  unless report == (include_str "opening-comparison.csv") do
    throw <| IO.userError "measured frame differences disagree with opening-comparison.csv"
  let some f := screen | throw <| IO.userError "expected a screen difference"
  let some g := position | throw <| IO.userError "expected a position difference"
  match output with
  | .chart => IO.print json
  | .report => IO.print report
  | .summary =>
    IO.println s!"World 1-1 first screen difference on frame {f}, first X difference on frame {g}"
    IO.println s!"Frame {frames} neutral {neutral.x.back!}px, Right {right.x.back!}px"

private def options (args : List String) :
    Option (Option Trial × Comparison × Output) := do
  let (trial, rest) ← match args with
    | "--trial" :: name :: tail => do
      let t ← [Trial.neutral, .right, .nostart].find? fun t ↦ (reference t).name == name
      pure (some t, tail)
    | _ => pure (none, args)
  let (mode, flags) : Comparison × List String := match rest with
    | "--compare" :: root :: tail => (.localFiles (System.FilePath.mk root), tail)
    | "--cross-check" :: tail => (.fresh, tail)
    | _ => (.stored, rest)
  match flags with
  | [] => return (trial, mode, .summary)
  | ["--report"] => guard trial.isNone; return (trial, mode, .report)
  | ["--chart"] => guard trial.isNone; return (trial, mode, .chart)
  | _ => none

#guard options [] == some (none, .stored, .summary)
#guard options ["--trial", "nostart"] == some (some .nostart, .stored, .summary)
#guard (options ["--trial", "right", "--report"]).isNone
#guard (options ["--compare", "dir", "--chart"]).isSome
#guard (options ["--report", "--chart"]).isNone
#guard (options ["--trial", "right", "--compare", "dir"]).isSome
#guard (options ["--trial", "wrong"]).isNone && (options ["--compare"]).isNone

#guard options ["--cross-check"] == some (none, .fresh, .summary)
#guard (options ["--cross-check","--compare","dir"]).isNone

/-- Decode the same verified bytes and preserve the second port connection. -/
private def decodeMovie (bytes : ByteArray) : IO (Bool × ByteArray) := do
  let env ← cargoEnv
  let child ← do
    let (input, child) ← (← IO.Process.spawn {
      cmd := "cargo", env
      args := #["run", "--quiet", "--release", "--locked", "-p", "lemurs-nes-smb1-reference",
        "--", "--decode-fm2"]
      stdin := .piped, stdout := .piped
    }).takeStdin
    input.write bytes
    input.flush
    pure child
  let rows ← child.stdout.readBinToEnd
  unless (← child.wait) == 0 do throw <| IO.userError "could not decode NTSC FM2"
  unless rows.size > 0 && rows[0]! ≤ 1 do throw <| IO.userError "invalid FM2 controller header"
  return (rows[0]! == 1, rows.extract 1 rows.size)

private def replayMovie (image movie : String) (category : Option String) (engine : FrameReplay.Engine)
    (profile : Option System.FilePath) (headless : Bool) (search : Option Search.Plan := none) : IO Unit := do
  let (revision, rom) ← loadImage image
  unless (← (System.FilePath.mk movie).metadata).type == .file do
    throw <| IO.userError "expected a regular movie file"
  let limit := 128 * 1024 * 1024
  let bytes ← IO.FS.withFile movie .read fun file ↦ file.read (limit + 1).toUSize
  unless bytes.size ≤ limit do throw <| IO.userError "FM2 exceeds 128 MiB"
  let sha ← Lemurs.Fixture.sha256 bytes
  let text ← IO.FS.readFile "Lemurs/NES/Games/SMB1/runs.json"
  let json ← IO.ofExcept (Lean.Json.parse text)
  let runs ← IO.ofExcept (Lean.fromJson? (α := FullGame.Catalog) json)
  if let some plan := search then
    let some metric := category | throw <| IO.userError "search requires a category"
    let (connected, rows) ← decodeMovie bytes
    let report ← Search.run rom rows revision.file_sha256 sha metric runs connected plan
    IO.println report.compress
    return
  let (target, baseline) : FullGame.Target × Option FullGame.Leader ←
    match category with
    | none => do
      let (listing, ref, clock) ← IO.ofExcept (FullGame.lookup runs sha)
      pure (⟨listing.id, listing.metric, sha, clock, some ref⟩, none)
    | some metric => do
      let b ← IO.ofExcept (FullGame.leader runs metric)
      pure (⟨"candidate", metric, sha, b.clock, none⟩, some b)
  let (connected, rows) ← decodeMovie bytes
  let result ← FullGame.replay rom rows revision.file_sha256 target connected engine profile headless
  let receipt := match baseline with
    | none => Lean.toJson result
    | some b => FullGame.grade b result
  IO.println receipt.compress

def cli (args : List String) : IO UInt32 := do
  let usage := "usage: nes-smb1 IMAGE (--movie FM2 | --candidate FM2 --category any|warps|warpless) [--engine lean|native|batched|compare|compare-batched] [--profile FILE] [--headless], " ++
    "or IMAGE --search FM2 --category CATEGORY --from-row N --to-row N --budget N " ++
    "(--port 1|2 --buttons A,B,... | --delete-row) [--cold], " ++
    "or IMAGE [--trial neutral|right|nostart]" ++
    " [--cross-check | --compare DIRECTORY] [--chart|--report]"
  let path :: rest := args | do IO.eprintln usage; return 2
  try
    if let "--search" :: movie :: "--category" :: metric :: flags := rest then
      let plan ← IO.ofExcept (Search.parse flags)
      replayMovie path movie (some metric) .lean none true (some plan)
      return 0
    let replayArgs := match rest with
      | "--movie" :: movie :: flags => some (movie, none, flags)
      | "--candidate" :: movie :: "--category" :: metric :: flags => some (movie, some metric, flags)
      | _ => none
    if let some (movie, category, flags) := replayArgs then
      let (engine, rest) ← match flags with
        | "--engine" :: name :: tail => do pure (← IO.ofExcept (FrameReplay.parse name), tail)
        | _ => pure (FrameReplay.Engine.lean, flags)
      let (profile, rest) := match rest with
        | "--profile" :: path :: tail => (some (System.FilePath.mk path), tail)
        | _ => (none, rest)
      unless rest.isEmpty || rest == ["--headless"] do throw (IO.userError usage)
      replayMovie path movie category engine profile (!rest.isEmpty)
      return 0
    let some (trial, mode, output) := options rest | do IO.eprintln usage; return 2
    let (_, rom) ← loadImage path
    if let some t := trial then
      discard <| capture rom t mode true
    else
      let summary := output == .summary
      let neutral ← capture rom .neutral mode summary
      let right ← capture rom .right mode summary
      discard <| capture rom .nostart mode summary
      compareOpening neutral right output
    return 0
  catch e =>
    match e with
    | .userError message => IO.eprintln message
    | _ => IO.eprintln "failed to read or hash local input"
    return 1

end Lemurs.NES.Games.SMB1.LeanReplay

def main := Lemurs.NES.Games.SMB1.LeanReplay.cli
