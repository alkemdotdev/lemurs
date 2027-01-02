import Lemurs.Core.Fixture
import Lemurs.NES.Games.PunchOut.Timing
import Lemurs.NES.Games.PunchOut.Mechanics.Chip
import Lemurs.NES.Games.PunchOut.Mechanics.Hit
import Lemurs.NES.Games.PunchOut.Mechanics.Knockdown
import Lemurs.NES.Games.PunchOut.Mechanics.Seconds
import Lemurs.NES.Games.PunchOut.Mechanics.Tyson

/-! Run the cartridge's own routines on the shared 6502 and compare each model
    with them. The image is yours and stays local. Each check stops at its first
    difference and prints the inputs, the expected value and the value it saw. -/
namespace Lemurs.NES.Games.PunchOut.Mechanics.Verify
open Mechanics

/-- A check returns how many calls it compared. -/
abbrev Check := Except String Nat

private def hex (n : Nat) : String :=
  let digits := (Nat.toDigits 16 n).map Char.toUpper
  "$" ++ String.ofList (if digits.length < 2 then '0' :: digits else digits)

private def set (ram : ByteArray) (cells : List (Nat × Nat)) : ByteArray :=
  cells.foldl (fun r (a, v) ↦ r.set! a v.toUInt8) ram

private def expect (name : String) (model seen : Nat) (inputs : Unit → String) : Except String Unit :=
  unless model == seen do throw s!"{name}: model {model}, cartridge {seen}, for {inputs ()}"

private def called (name : String) (inputs : Unit → String) :
    Option (Hardware.MOS6502.Machine Chip.Memory) → Except String (Hardware.MOS6502.Machine Chip.Memory)
  | some m => .ok m
  | none => .error s!"{name}: the routine did not return for {inputs ()}"

private def cell (m : Hardware.MOS6502.Machine Chip.Memory) (a : Nat) : Nat := (m.bus.ram.get! a).toNat

/-- The random byte. Cover both pairs of inputs that share an addition and a fixed
    sequence of all three. -/
private def checkByte (m : Chip.Memory) : Check := do
  let m := { m with bank := 7 }
  let one := fun (frame sum buttons : Nat) ↦ do
    let inputs := fun _ ↦ s!"counter {frame}, sum {sum} and buttons {buttons}"
    let ram := set m.ram [(0x1e, frame), (0x19, sum), (0xd0, buttons)]
    let out ← called "$85E9" inputs (Chip.call { m with ram } 0x85e9 0 (frame.testBit 0))
    -- The interrupt advances the counter before this routine.
    let model := Luck.step ⟨(frame + 255) % 256, sum⟩ buttons
    expect "$18" model.byte (cell out 0x18) inputs
    expect "$19" model.sum (cell out 0x19) inputs
  for a in [0:256] do
    for b in [0:256] do
      one a b 0
      one 0 a b
  let mut x := 1
  for _ in [0:65536] do
    x := (x * 1103515245 + 12345) % 2 ^ 32
    one (x / 2 ^ 8 % 256) (x / 2 ^ 16 % 256) (x / 2 ^ 24)
  return 3 * 65536

/-! ## The 14 fights as the cartridge sets them up -/

structure Fight where
  name : String
  /-- Work RAM after the setup and the first timed events, with the fight's bank. -/
  start : Chip.Memory
  rates : List Nat
  /-- Five rows of eight bytes, one per fall. -/
  rows : List (List Nat)
  counts : List Nat
  /-- Round 1 events as second, script, pending script and follow-up damage. -/
  events : List (Nat × Nat × Nat × Nat)
  /-- Every script that any of the eight slots holds in three rounds. -/
  scripts : List Nat
  deriving Inhabited

/-- The same fight with another program. -/
private def Fight.patched (fight : Fight) (m : Chip.Memory) : Fight :=
  { fight with start := { fight.start with program := m.program } }

private def word (ram : ByteArray) (a : Nat) : Nat := (ram.get! a).toNat + 256 * (ram.get! (a + 1)).toNat

/-- The slot for script `k` in the table at `$0500`. -/
private def slot (k : Nat) : Nat := 0x500 + k / 2 * 32 + k % 2 * 2

private def setup (m : Chip.Memory) (i : Nat) : Except String Fight := do
  let name := Timing.opponentName (i + 1)
  let out ← called "$AAED" (fun _ ↦ name) (Chip.call { m with ram := set m.ram [(1, i)] } 0xaaed)
  let (bank, offset) := (Timing.roster.getD i default).2
  let first := out.bus
  unless first.ram.get! 2 == bank.toUInt8 && first.ram.get! 3 == offset.toUInt8 do
    throw s!"{name}: expected bank {bank} and offset {offset}"
  let first := { first with bank := (first.ram.get! 2).toNat, ram := set first.ram [(0x30, 1)] }
  let mut now := first
  let mut start := first
  let mut events := []
  let mut scripts := []
  for round in [1:4] do
    for second in [0:180] do
      for _ in [0:8] do
        let before := now.ram
        let out ← called "$B069" (fun _ ↦ s!"{name}, round {round}, second {second}")
          (Chip.call { now with ram := set before [(0x311, 0xc0 - second)] } 0xb069)
        now := { out.bus with bank := first.bank }
        if word now.ram 0x31 == word before 0x31 then break
        let event := (second, word now.ram 0x500, (now.ram.get! 0x37).toNat, (now.ram.get! 0x5c5).toNat)
        let old := (word before 0x500, (before.get! 0x37).toNat, (before.get! 0x5c5).toNat)
        if round == 1 && old != event.2 then events := events ++ [event]
      if round == 1 && second == 0 then start := now
      -- An empty slot holds a zero or a pointer outside the bank.
      for k in [0:8] do
        let script := word now.ram (slot k)
        if 0x8000 ≤ script && script < 0xa000 && !scripts.contains script then
          scripts := scripts ++ [script]
  let byte := fun a ↦ (first.peek a).toNat
  let refill := word first.ram 0x5d5
  return { name, start, events, scripts
           rates := (List.range 3).map fun r ↦ byte (0x5da + 2 * r) * 256 + byte (0x5db + 2 * r)
           rows := (List.range 5).map fun r ↦ (List.range 8).map fun c ↦ byte (refill + 8 * r + c)
           counts := (List.range 8).map fun c ↦ byte (0x5e0 + c) - 0x99 }

/-! ## Compare the routines -/

private def checkChance (m : Chip.Memory) : Check := do
  for (pc, bank, mask) in [(0xaeab, 7, 15), (0xaec8, 7, 127), (0xaece, 7, 255), (0x910b, 7, 15)] do
    for level in [0:256] do
      for luck in [0:256] do
        let inputs := fun _ ↦ s!"level {level} and random byte {luck}"
        let out ← called (hex pc) inputs
          (Chip.call { m with bank, ram := set m.ram [(0x18, luck)] } pc level)
        expect (hex pc) (chance mask level luck).toNat (out.cpu.p &&& 1).toNat inputs
        expect "$18" (if level == mask then luck else turn (level > mask) luck) (cell out 0x18) inputs
  return 4 * 65536

private def checkChoice (fight : Fight) : Check := do
  let mut cases := 0
  for act in [0:256] do
    let all := act == 1 || act == 0x81
    for flags in [0:256] do
      for pending in (if all then List.range 256 else [0, 0x80, 0x83, 0xff]) do
        let inputs := fun _ ↦ s!"act {act}, flags {flags} and pending {pending}"
        let ram := set fight.start.ram [(0x90, act), (0x36, flags), (0x37, pending), (0x35, 0xee), (0x39, 9), (0x3a, 9)]
        let out ← called "$B10A" inputs (Chip.call { fight.start with ram } 0xb10a)
        cases := cases + 1
        match choose act flags pending with
        | none => expect "$35" 0xee (cell out 0x35) inputs
        | some k =>
          expect "$35" k (cell out 0x35) inputs
          expect "$36" 0x80 (cell out 0x36) inputs
          expect "$37" 0 (cell out 0x37) inputs
          expect "$39" 1 (cell out 0x39) inputs
          expect "$3A" 0 (cell out 0x3a) inputs
          expect "$3B" (word fight.start.ram (slot k)) (word out.bus.ram 0x3b) inputs
  return cases

/-- Every entry a script can reach from its start. -/
private def reach (code : Nat → Nat) : Except String (List (Nat × Op)) := do
  let mut found := []
  let mut queue := [0]
  for _ in [0:512] do
    let i :: rest := queue | return found
    queue := rest
    if found.any (·.1 == i) then continue
    let some (op, next) := decode code i | throw s!"no entry at byte {i}"
    unless next < 256 do throw s!"the entry at byte {i} passes byte 255"
    found := found ++ [(i, op)]
    queue := queue ++ match op with
      | .reload => []
      | .maybe level target => if level == 15 then [target] else [next, target]
      | .branch _ _ target | .again target => [next, target]
      | _ => [next]
  throw "the script has too many entries"

/-- Scratch cells, the stack and the act timer. Everything else in work RAM must match. -/
private def scratch (a : Nat) : Bool := 0xe0 ≤ a && a ≤ 0xef || 0x100 ≤ a && a < 0x200 || a == 0x4c9

private def checkScripts (fight : Fight) : Check := do
  let mut cases := 0
  let base := fight.start
  for script in fight.scripts do
    let code := fun i ↦ (base.peek (script + i % 256)).toNat
    let entries ← (reach code).mapError fun e ↦ s!"{fight.name}, script {hex script}: {e}"
    for (index, _) in entries do
      for (loops, last) in [(1, 0), (2, 0), (1, 1), (1, 3)] do
        for luck in [0:256] do
          if (loops, last) != (1, 0) && luck % 16 != 5 then continue
          let inputs := fun _ ↦ s!"{fight.name}, script {hex script}, byte {index}, loop {loops}, last punch {last} and random byte {luck}"
          let ram := set base.ram [(0x38, 1), (0x39, 1), (0x3a, index), (0x3b, script % 256), (0x3c, script / 256),
            (0x3d, loops), (0x90, 1), (0x92, 7), (0x36, 0x80), (0xbd, last), (0x18, luck)]
          let out ← called "$B196" inputs (Chip.call { base with ram } 0xb196)
          let some s := Script.step code (fun a ↦ (ram.get! a).toNat) { index, loops, luck }
            | throw s!"$B196: the model has no result for {inputs ()}"
          cases := cases + 1
          if s.reload then
            expect "$35" ((ram.get! 0x584).toNat % 8) (cell out 0x35) inputs
            expect "$36" 0x80 (cell out 0x36) inputs
            expect "$3A" 0 (cell out 0x3a) inputs
            expect "$3B" (word ram (slot ((ram.get! 0x584).toNat % 8))) (word out.bus.ram 0x3b) inputs
            continue
          let cells := [(0x39, s.timer), (0x3a, s.index), (0x90, s.act), (0x36, s.flags), (0x3d, s.loops),
            (0x18, s.luck), (0x92, if s.act == 1 then 7 else 1)] ++ s.writes
          let want := set ram cells
          -- Compare all of work RAM once per entry and the script's own cells each time.
          if luck % 16 == 5 then
            for a in [0:2048] do
              unless scratch a do expect (hex a) (want.get! a).toNat (cell out a) inputs
          else for (a, _) in cells do expect (hex a) (want.get! a).toNat (cell out a) inputs
  return cases

private def checkRise (fight : Fight) : Check := do
  let mut cases := 0
  -- King Hippo never gets up, so the program only ever reads his first row.
  for row in [0:if fight.counts.all (· == 0) then 1 else 5] do
    for number in [1, 2, 3] do
      if number == 3 && row > 0 then continue
      for (round, minute) in [(1, 0), (1, 1), (2, 0)] do
        for macHealth in [1, 28, 95, 96] do
          for macAct in [0x0b, 0x0d, 0x0e] do
            for luck in [0:256] do
              let f : Fall := { number, round, minute, macHealth, macAct, luck }
              let inputs := fun _ ↦ s!"{fight.name}, row {row}, {repr f}"
              let ram := set fight.start.ram [(5, 1), (6, round), (0x302, minute), (0x391, macHealth),
                (0x50, macAct), (0x18, luck), (0x3c9, 8 * row), (0x3ca, number - 1), (0xba, 0), (0x39e, 0xee)]
              let out ← called "$B2EB" inputs (Chip.call { fight.start with ram } 0xb2eb)
              cases := cases + 1
              match rise (fight.rows.getD row []) fight.counts f with
              | none => expect "$C4" 0 (cell out 0xc4) inputs
              | some r =>
                expect "$39E" r.health (cell out 0x39e) inputs
                expect "$C4" (r.count + 0x99) (cell out 0xc4) inputs
  return cases

private def checkHit (m : Chip.Memory) : Check := do
  let mut cases := 0
  for kind in [0:4] do
    for strength in List.range 16 ++ [127] do
      for guard in [0:256] do
        for (followUp, stun) in [(false, 0), (false, 5), (true, 0), (true, 1), (true, 200)] do
          for (health, combo) in [(1, 1), (5, 2), (96, 2)] do
            let p : Punch := { strength, guard, followUp, stun, combo }
            let inputs := fun _ ↦ s!"punch {kind}, health {health}, {repr p}"
            let ram := set m.ram [(0x58, 0x80 + followUp.toNat), (0x74, kind), (0x75, strength),
              (0xb6, 0xff), (0xb7, 0xff), (0xb8, 0xff), (0xb9, 0xff), (0xb6 + kind, guard), (0x4a, stun), (0x4b, 1),
              (0x5c5, combo), (0x398, health), (0x399, health), (0x391, 96), (0x392, 96), (0x90, 0x17), (0x3d2, 0x81)]
            let out ← called "$81B2" inputs (Chip.call { m with bank := 7, ram } 0x81b2)
            cases := cases + 1
            expect "$398" (healthAfter health p) (cell out 0x398) inputs
  return cases

/-- Run the clock routine from the bell to 2:59 at every rate in the game. -/
private def checkClock (m : Chip.Memory) (fights : List Fight) : Check := do
  let mut cases := 0
  for rate in (fights.flatMap (·.rates)).eraseDups do
    let mut now := { m with bank := 7, ram := set m.ram [(0x300, 1), (0x308, rate / 256), (0x309, rate % 256), (0x311, 0xc0)] }
    let mut reading : Clock.Reading := {}
    for n in [1:secondStarts rate 180] do
      let inputs := fun _ ↦ s!"rate {rate} and clock frame {n}"
      let out ← called "$8759" inputs (Chip.call now 0x8759)
      now := out.bus
      reading := Clock.tick rate reading
      cases := cases + 1
      expect "seconds" reading.seconds (cell out 0x302 * 60 + cell out 0x304 * 10 + cell out 0x305) inputs
      expect "$306" reading.hundredths (cell out 0x306) inputs
      expect "$307" reading.parts (cell out 0x307) inputs
      expect "$311" (0xc0 - reading.seconds) (cell out 0x311) inputs
      if n == secondStarts rate reading.seconds then
        unless (n - 1) * rate / 25600 + 1 == reading.seconds do throw s!"second {reading.seconds} at {inputs ()}"
  return cases

private def checkTyson (fight : Fight) : Check := do
  let want : List (Nat × List Op) := [(0, Tyson.early), (90, Tyson.late)]
  for (second, script) in want do
    let some (_, address, _, _) := fight.events.reverse.find? (·.1 ≤ second) | throw "no script"
    for (v, i) in (Tyson.bytes script).zipIdx do
      expect s!"script at second {second}, byte {i}" v (fight.start.peek (address + i)).toNat (fun _ ↦ hex address)
  unless fight.rows.take 2 == tysonRows && fight.counts == tysonCounts && fight.rates.head? == some 1273 do
    throw s!"Mike Tyson: falls {fight.rows}, counts {fight.counts}, rates {fight.rates}"
  let combos := (fight.events.filter (·.1 ≤ 90)).map fun (second, _, _, combo) ↦ (second, combo)
  unless combos.getLast? == some (90, 2) && combos.any (· == (0, 1)) do throw s!"Mike Tyson: follow-up damage {combos}"
  return 2

/-! ## Fights from your own dump of work RAM -/

/-- `$D0` has Right in bit 0. The controller sends A first. -/
private def serial (buttons : Nat) : Nat :=
  ((List.range 8).map fun i ↦ ((buttons >>> i) &&& 1) <<< (7 - i)).sum

private def left : Nat := 2
private def down : Nat := 4
private def up : Nat := 8

private def advance (m : Chip.Memory) (i buttons : Nat) : Except String Chip.Memory :=
  match Chip.picture m (serial buttons) with
  | some m => .ok m
  | none => .error s!"picture {i} after the bell did not return"

/-- Replay the dumps. The main program owns `$1F`, and it does not run here. -/
private def checkDumps (bell : Chip.Memory) (dumps : ByteArray) : Check := do
  let mut m := bell
  let pictures := dumps.size / 2048
  for i in [1:pictures] do
    let want := dumps.extract (i * 2048) (i * 2048 + 2048)
    m ← advance m i (want.get! 0xd0).toNat
    for a in [0:2048] do
      unless a == 0x1f || 0x100 ≤ a && a < 0x200 do
        expect (hex a) (want.get! a).toNat (m.ram.get! a).toNat (fun _ ↦ s!"picture {i} after the bell")
  return pictures - 1

/-- Duck Tyson's first uppercut, punch once at picture 130 and again at `second`.
    Return the picture, the damage and the stun before each hit. -/
private def hits (bell : Chip.Memory) (second : Nat) : Except String (List (Nat × Nat × Nat)) := do
  let mut m := bell
  let mut found := []
  for i in [1:second + 20] do
    let held := fun start ↦ start ≤ i && i < start + 2
    let buttons := if held 130 then 0x40 ||| up else if held second then 0x80 ||| up
      else if 98 ≤ i && i < 101 || 103 ≤ i && i < 106 then down else 0
    let (stun, health) := ((m.ram.get! 0x4a).toNat, (m.ram.get! 0x398).toNat)
    m ← advance m i buttons
    let now := (m.ram.get! 0x398).toNat
    if now < health then found := found ++ [(i, health - now, stun)]
  return found

/-- Dodge every uppercut until just before 1:30 and let the script model call each one. -/
private def checkWaits (bell : Chip.Memory) (code : Nat → Nat) (frame sum : Nat) : Except String (Nat × Nat) := do
  let mut m := { bell with ram := set bell.ram [(0x1e, frame), (0x19, sum)] }
  let mut luck : Luck := ⟨frame, sum⟩
  let mut script : Script := { flags := 0, timer := (bell.ram.get! 0x39).toNat, index := (bell.ram.get! 0x3a).toNat }
  let mut since := 0
  let mut thrown := 0
  for i in [1:1800] do
    let inputs := fun _ ↦ s!"picture {i} after the bell, counter {frame} and sum {sum}"
    let ram := m.ram
    luck := luck.step (ram.get! 0xd0).toNat
    script := { script with act := (ram.get! 0x90).toNat, luck := luck.byte }
    if let some _ := choose script.act script.flags (ram.get! 0x37).toNat then
      script := { script with index := 0, timer := 1, flags := 0x80 }
    let some next := Script.step code (fun a ↦ (ram.get! a).toNat) script | throw s!"no model at {inputs ()}"
    script := next
    m ← advance m i (if since == 5 || since == 6 then left else 0)
    since := if script.act ≥ 128 && script.act != 0x81 then 1 else since + 1
    if since == 1 then
      thrown := thrown + 1
      expect "$90" (script.act % 128) (m.ram.get! 0x90).toNat inputs
    expect "$39" script.timer (m.ram.get! 0x39).toNat inputs
    expect "$3A" script.index (m.ram.get! 0x3a).toNat inputs
    unless m.ram.get! 0x391 == 96 do throw s!"Mac was hit at {inputs ()}"
  return (1799, thrown)

/-! ## Reports -/

/-- Press one legal pad for 3 to 12 pictures, release it for 5 to 40, and repeat.
    Count the starting states that give the fastest waits to the first knockdown. -/
private def hands (seed : Nat) : Nat := Id.run do
  let mut x := seed
  let mut sum := 0
  let mut until_ := 0
  let mut pad := 0
  let mut sums := #[]
  for _ in [0:960] do
    sums := sums.push sum
    sum := (sum + wire buttonWire pad) % 256
    if until_ == 0 then
      x := (x * 6364136223846793005 + 1442695040888963407) % 2 ^ 64
      let draw := fun (shift n : Nat) ↦ x / 2 ^ shift % n
      -- One of eight directions or none, with A, B, Start or nothing.
      pad := if pad == 0 then
          [0, 1, 2, 4, 8, 5, 6, 9, 10].getD (draw 20 9) 0 ||| [0, 0x80, 0x40, 0x10].getD (draw 30 4) 0
        else 0
      until_ := if pad == 0 then 5 + draw 40 36 else 3 + draw 40 10
    else until_ := until_ - 1
  return Tyson.fastStarts ((Tyson.replayed.take 9).map fun c ↦ sums.getD c.picture 0)

private def Fight.columns : String :=
  "fight,opponent,rate_1,rate_2,rate_3,opening_wait,opening_act,round_1_changes,fall_1_rule,fall_1_fixed,fall_1_random,fall_2_rule,fall_2_fixed,fall_2_random,counts"

private def ruleName (condition : Nat) : String :=
  if condition == 0 then "star punch"
  else if condition % 128 > 96 then "never"
  else if condition < 128 then s!"{condition} health"
  else s!"{condition % 128} health in minute 0"

private def entryName (entry : Nat) : String :=
  if entry == 0 then "out" else if entry < 16 then toString (entry * 8) else s!"{entry % 16 * 8}@{entry / 16}"

private def randomName (row : List Nat) : String :=
  let entries := (List.range 8).map fun luck ↦ entryName (row.getD (entryIndex luck) 0)
  "/".intercalate (entries.eraseDups.map fun e ↦ s!"{e}:{entries.count e}")

/-- One line of `fights.csv`. The wait counts pictures from the first picture of the script.
    Changes are the seconds of round 1 at which the fight loads another first script, asks
    for a script or changes the follow-up damage. Random falls count eighths. -/
private def Fight.csv (fight : Fight) (number : Nat) : Except String String := do
  let some (_, script, _, _) := fight.events.reverse.find? (·.1 == 0) | throw s!"{fight.name}: no script"
  let code := fun i ↦ (fight.start.peek (script + i % 256)).toNat
  -- No opening script leaves the first wait to luck. Glass Joe's never starts an act.
  let opening ← match Tyson.nextPunch code 0 1 with
    | [] => pure ["", ""]
    | [(wait, index, 65536)] => pure [toString wait, hex (code (index + 1) % 128)]
    | found => throw s!"{fight.name}: the opening has {found.length} results"
  let changes := (fight.events.map (·.1)).eraseDups.filter (· > 0)
  let falls := (fight.rows.take 2).flatMap fun row ↦
    [ruleName (row.getD 0 0), if ruleName (row.getD 0 0) == "never" then "" else entryName (row.getD 1 0), randomName row]
  return ",".intercalate ([toString number, fight.name] ++ fight.rates.map toString ++
    opening ++ ["/".intercalate (changes.map toString)] ++ falls ++ ["/".intercalate (fight.counts.map toString)])

private structure CartridgeId where
  name : String
  file_sha256 : String
  deriving Lean.FromJson

def cli (args : List String) : IO Unit := do
  let usage := "usage: nes-punchout-mechanics IMAGE [--fights | --bell RAM]"
  let image :: rest := args | throw <| IO.userError usage
  let id ← IO.ofExcept <| (Lean.Json.parse (← IO.FS.readFile "Lemurs/NES/Games/PunchOut/cartridge.json")).bind
    (Lean.fromJson? (α := CartridgeId))
  let rom ← Fixture.load image id.name 262160 id.file_sha256
  let m : Chip.Memory := ⟨rom.extract 16 (16 + 131072), ⟨Array.replicate 2048 0⟩, 7, 0, 0, false⟩
  let fights ← IO.ofExcept ((List.range 14).mapM (setup m))
  let table ← IO.ofExcept ((fights.zipIdx 1).mapM fun (f, i) ↦ f.csv i)
  let csv := "\n".intercalate (Fight.columns :: table) ++ "\n"
  let tyson := fights.getD 13 default
  match rest with
  | ["--fights"] => IO.print csv
  | [] =>
    let run := fun (name : String) (parts : Nat) (check : Nat → Check) ↦ do
      let start ← IO.monoMsNow
      let tasks ← (List.range parts).mapM fun i ↦ IO.asTask do
        -- Read the clock first. A pure task would run before the fork.
        discard IO.monoMsNow
        IO.ofExcept (check i)
      let counts ← tasks.mapM fun t ↦ IO.ofExcept t.get
      IO.println s!"{name}: {counts.sum} cases agree, {(← IO.monoMsNow) - start}ms"
    unless (← IO.FS.readFile "Lemurs/NES/Games/PunchOut/Mechanics/fights.csv") == csv do
      throw <| IO.userError "fights.csv differs from the cartridge. Compare it with --fights"
    run "Mike Tyson's scripts" 1 fun _ ↦ checkTyson tyson
    run "Random byte" 1 fun _ ↦ checkByte m
    run "Chance" 1 fun _ ↦ checkChance m
    run "Clock" 1 fun _ ↦ checkClock m fights
    run "Script choice" 1 fun _ ↦ checkChoice tyson
    run "Scripts" 14 fun i ↦ checkScripts (fights.getD i default)
    run "Getting up" 14 fun i ↦ checkRise (fights.getD i default)
    run "Damage" 1 fun _ ↦ checkHit m
    let tasks := (List.range 512).map fun i ↦ Task.spawn fun _ ↦ hands (i + 1)
    let starts := tasks.map (·.get)
    IO.println s!"Luck up to the first knockdown: {starts.sum} of {starts.length} x 65,536 starts are fastest, and {starts.countP (· == 0)} button sequences never are"
    -- Change one program byte. The same check has to notice it.
    let controls : List (String × Nat × Nat × Nat × (Chip.Memory → Check)) := [
      ("Random byte", 7, 0x8690, 0x04, checkByte),
      ("Chance", 7, 0xaeae, 0x0f, checkChance),
      ("Clock", 7, 0x8794, 0x64, fun m ↦ checkClock m fights),
      ("Script choice", 7, 0xb130, 0x07, fun m ↦ checkChoice (tyson.patched m)),
      ("Scripts", 7, 0xb215, 0x30, fun m ↦ checkScripts (tyson.patched m)),
      ("Getting up", 7, 0xb34a, 0x06, fun m ↦ checkRise (tyson.patched m)),
      ("Damage", 7, 0x822b, 0xc5, checkHit)]
    for (name, bank, address, old, check) in controls do
      let offset := if address < 0xa000 then bank * 8192 + address - 0x8000 else 0x10000 + address
      unless (m.program.get! offset).toNat == old do throw <| IO.userError s!"expected {hex old} at {hex address}"
      let changed := { m with program := m.program.set! offset (old ^^^ (if old == 0x30 then 0x20 else 1)).toUInt8 }
      match check changed with
      | .ok _ => throw <| IO.userError s!"{name}: the check missed a changed byte at {hex address}"
      | .error e => IO.println s!"{name}, changed byte at {hex address}: {e}"
  | ["--bell", path] =>
    let dumps ← IO.FS.readBinFile path
    unless dumps.size ≥ 2048 && dumps.size % 2048 == 0 && dumps.get! 2 == 5 && dumps.get! 3 == 64 do
      throw <| IO.userError "expected work RAM from Mike Tyson's bell, 2,048 bytes per picture"
    let ram := dumps.extract 0 2048
    let bell := { m with ram, bank := (ram.get! 0x0d).toNat }
    IO.println s!"Dumps: {← IO.ofExcept (checkDumps bell dumps)} pictures agree"
    for second in [155:167] do
      let found ← IO.ofExcept (hits bell second)
      let text := found.map fun (i, damage, stun) ↦ s!"{damage} at picture {i} with stun {stun}"
      IO.println s!"Second punch pressed at picture {second}: {", ".intercalate text}"
    let script := word tyson.start.ram 0x500
    let code := fun i ↦ (tyson.start.peek (script + i % 256)).toNat
    let tasks := (List.range 32).map fun i ↦ Task.spawn fun _ ↦ checkWaits bell code (i * 73 % 256) (i * 151 % 256)
    let counts ← tasks.mapM fun t ↦ IO.ofExcept t.get
    IO.println s!"Waits: {(counts.map (·.1)).sum} pictures and {(counts.map (·.2)).sum} uppercuts agree in {counts.length} fights"
  | _ => throw <| IO.userError usage

end Lemurs.NES.Games.PunchOut.Mechanics.Verify

def main (args : List String) : IO UInt32 := do
  try
    Lemurs.NES.Games.PunchOut.Mechanics.Verify.cli args
    return 0
  catch e =>
    IO.eprintln e
    return 1
