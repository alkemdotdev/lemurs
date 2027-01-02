import Lemurs.NES.Games.PunchOut.Mechanics.Luck

/-! An opponent's script, which decides when he throws which punch. The program
    steps it once per picture while he stands ready (`$B196`). A script is at most
    256 bytes. Targets count bytes from its start. -/
namespace Lemurs.NES.Games.PunchOut.Mechanics

/-- One script entry. `$39` counts down the pictures until the next entry. -/
inductive Op where
  /-- Start an act. After it ends, wait `rest` pictures. -/
  | act (rest act : Nat)
  /-- Jump with the chance `level` in 16. Level 15 always jumps. -/
  | maybe (level target : Nat)
  /-- Start one of eight acts at random. -/
  | pick (rest : Nat) (acts : List Nat)
  | wait (pictures : Nat)
  /-- Wait one of two delays. Bit 1 of the random byte takes the first. -/
  | coin (first second : Nat)
  | write (address : Nat) (bytes : List Nat)
  /-- Load the script that `$0584` names. -/
  | reload
  /-- Let the fight choose another script again. -/
  | allow
  /-- Jump if a zero-page byte has this value. -/
  | branch (address value target : Nat)
  | loop (times : Nat)
  /-- Count down the loop and jump until it reaches 0. -/
  | again (target : Nat)
  deriving BEq, DecidableEq, Repr

/-- The bytes of an entry. Short waits that are multiples of 4 have a one-byte form
    (`short`). -/
def Op.encode (short : Bool := false) : Op → List Nat
  | .act rest a => [rest, a]
  | .maybe level target => [0x10 + level, target]
  | .pick rest acts => (0x20 + rest) :: acts
  | .wait n => if short then [0x80 + n / 4] else [0x80, n]
  | .coin a b => [0x81, a, b]
  | .write address bytes => [0x90 + bytes.length, address % 256, address / 256] ++ bytes
  | .reload => [0xf0]
  | .allow => [0xf1]
  | .branch address value target => [0xf2, address, value, target]
  | .loop n => [0xf3, n]
  | .again target => [0xf4, target]

/-- Read the entry at byte `i`. Also return where the next one starts.
    `none` marks a byte that no shipped script uses. -/
def decode (code : Nat → Nat) (i : Nat) : Option (Op × Nat) :=
  let low := code i % 16
  let arg := fun k ↦ code (i + k)
  match code i / 16, low with
  | 0, _ => some (.act low (arg 1), i + 2)
  | 1, _ => some (.maybe low (arg 1), i + 2)
  | 2, _ => some (.pick low ((List.range 8).map fun k ↦ arg (k + 1)), i + 9)
  | 8, 0 => some (.wait (arg 1), i + 2)
  | 8, 1 => some (.coin (arg 1) (arg 2), i + 3)
  | 8, _ => some (.wait (low * 4), i + 1)
  | 9, 0 => none
  | 9, _ => some (.write (arg 1 + 256 * arg 2) ((List.range low).map fun k ↦ arg (k + 3)), i + 3 + low)
  | 15, 0 => some (.reload, i + 1)
  | 15, 1 => some (.allow, i + 1)
  | 15, 2 => some (.branch (arg 1) (arg 2) (arg 3), i + 4)
  | 15, 3 => some (.loop (arg 1), i + 2)
  | 15, 4 => some (.again (arg 1), i + 2)
  | _, _ => none

structure Script where
  /-- `$3A`, the next entry. -/
  index : Nat := 0
  /-- `$39`, the pictures until it runs. Zero means 256. -/
  timer : Nat := 1
  /-- `$90`. Act 1 is standing ready. An act that starts has bit 7 set. -/
  act : Nat := 1
  /-- `$36`. Bit 7 keeps the current script. Lower bits ask for another one. -/
  flags : Nat := 0x80
  /-- `$3D` -/
  loops : Nat := 0
  /-- `$18` -/
  luck : Nat := 0
  writes : List (Nat × Nat) := []
  /-- Set when the script ends and asks for the one in `$0584`. -/
  reload : Bool := false
  deriving BEq, DecidableEq, Repr

/-- Run entries until one of them starts an act or a wait. `read` is zero page. -/
def perform (code read : Nat → Nat) : Nat → Script → Option Script
  | 0, _ => none
  | fuel + 1, s => do
    let (op, next) ← decode code s.index
    match op with
    | .act rest a => return { s with index := next, timer := rest, act := a }
    | .maybe level target =>
      perform code read fuel { s with
        index := if chance 15 level s.luck then target else next
        luck := if level == 15 then s.luck else turn false s.luck }
    | .pick rest acts =>
      return { s with index := next, timer := rest, act := acts.getD (eighth s.luck) 0
                      luck := turn false s.luck }
    | .wait n => return { s with index := next, timer := n }
    | .coin a b =>
      return { s with index := next, timer := if coin s.luck then a else b, luck := turn true s.luck }
    | .write address bytes =>
      let cells := bytes.zipIdx.map fun (v, k) ↦ (address / 256 * 256 + (address + k) % 256, v)
      perform code read fuel { s with index := next, writes := s.writes ++ cells }
    | .reload => return { s with index := next, reload := true }
    | .allow => perform code read fuel { s with index := next, flags := s.flags % 128 }
    | .branch address value target =>
      perform code read fuel { s with index := if read address == value then target else next }
    | .loop n => perform code read fuel { s with index := next, loops := n }
    | .again target =>
      let loops := (s.loops + 255) % 256
      perform code read fuel { s with index := if loops == 0 then next else target, loops }

/-- One picture of the script. It stands still during every act but the ready one. -/
def Script.step (code read : Nat → Nat) (s : Script) : Option Script :=
  if s.act != 1 then some s
  else
    let timer := (s.timer + 255) % 256
    if timer != 0 then some { s with timer } else perform code read 64 { s with timer := 1 }

/-- The script the fight switches to (`$B10A`). A knockdown of the opponent sets bit 0
    of `$36`, one of Mac sets bit 1, and hearts that run out or return set bits 2 and 3.
    A timed event or the bell sets bit 7 of `pending` (`$37`). -/
def choose (act flags pending : Nat) : Option Nat :=
  if act % 128 != 1 || flags ≥ 128 then none
  else if flags == 0 then if pending ≥ 128 then some (pending % 8) else none
  else if flags.testBit 0 then some 1
  else if flags.testBit 1 then some 7
  else if flags.testBit 2 then some 6
  else if flags.testBit 3 then some 2
  else none

/-- Look up bytes past the end as 0. -/
def codeOf (bytes : List Nat) (i : Nat) : Nat := bytes.getD i 0

-- A wait of 0 lasts 256 pictures, because the counter wraps.
#guard (Script.step (codeOf []) (fun _ ↦ 0) { timer := 0 }).map (·.timer) == some 255
-- Loop twice around one punch.
#guard
  let code := codeOf ([Op.loop 2, .act 5 0x97, .again 2, .wait 9].flatMap (Op.encode false))
  let first := Script.step code (fun _ ↦ 0) {}
  let second := first.bind fun s ↦ Script.step code (fun _ ↦ 0) { s with act := 1, timer := 1 }
  let third := second.bind fun s ↦ Script.step code (fun _ ↦ 0) { s with act := 1, timer := 1 }
  first.map (fun s ↦ (s.index, s.act, s.timer, s.loops)) == some (4, 0x97, 5, 2) &&
  second.map (fun s ↦ (s.index, s.act, s.loops)) == some (4, 0x97, 1) &&
  third.map (fun s ↦ (s.index, s.act, s.timer, s.loops)) == some (8, 1, 9, 0)
#guard [Op.act 1 0x97, .maybe 5 3, .pick 2 [1, 2, 3, 4, 5, 6, 7, 8], .wait 64, .coin 16 24, .write 0x5af [9],
  .reload, .allow, .branch 0xbd 1 40, .loop 3, .again 7].all fun op ↦
    decode (codeOf (op.encode)) 0 == some (op, op.encode.length)
#guard choose 1 0 0x80 == some 0 && choose 1 1 0x80 == some 1 && choose 0x97 1 0 == none

end Lemurs.NES.Games.PunchOut.Mechanics
