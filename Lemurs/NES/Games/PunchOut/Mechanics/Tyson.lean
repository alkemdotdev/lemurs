import Lemurs.NES.Games.PunchOut.Mechanics.Pattern

/-! Mike Tyson's two scripts of round 1 before 3:00, and the odds they give.
    Every chance here is a count of the 65,536 pairs of two random bytes. -/
namespace Lemurs.NES.Games.PunchOut.Mechanics.Tyson
open Mechanics

/-- Uppercuts. Act bit 7 says that the act starts. `0x17` comes at Mac's left side
    and `0x1d` at his right side. -/
def early : List Op := [
  .allow, .wait 64,
  .act 1 0x97, .coin 16 24,
  .act 1 0x9d, .coin 32 8, .maybe 5 3,
  .act 8 0x97,
  .act 1 0x97, .coin 32 8,
  .act 2 0x9d,
  .act 1 0x9d, .coin 1 128, .coin 1 32, .maybe 15 3]

/-- Hooks. The fight loads this script when the clock reaches 1:30. `0x1c` comes at
    Mac's right side and `0x15` at his left side. -/
def late : List Op := [
  .allow, .wait 16,
  .act 1 0x9c, .coin 16 24,
  .act 1 0x95, .coin 12 20, .maybe 4 3,
  .act 8 0x95,
  .act 8 0x95, .coin 2 24, .coin 16 24,
  .act 15 0x9c,
  .act 4 0x9c, .maybe 15 3]

def bytes (script : List Op) : List Nat := script.flatMap (Op.encode false)

/-- He stands ready for `wait` pictures after the punch at byte `source` ends, then
    throws the one at byte `target`. `weight` counts 65,536ths. -/
structure Edge where
  source : Nat
  wait : Nat
  target : Nat
  weight : Nat
  deriving BEq, DecidableEq, Repr

private def add (w : Nat × Nat × Nat) : List (Nat × Nat × Nat) → List (Nat × Nat × Nat)
  | [] => [w]
  | e :: es => if e.1 == w.1 && e.2.1 == w.2.1 then (e.1, e.2.1, e.2.2 + w.2.2) :: es else e :: add w es

/-- Follow every random byte until the next punch. Each entry that waits hands over
    to the next picture, so no two chances share a byte. -/
private def follow (code : Nat → Nat) : Nat → Script → Nat → Nat → List (Nat × Nat × Nat)
  | 0, _, _, _ => []
  | fuel + 1, s, waited, weight =>
    let waited := waited + if s.timer == 0 then 256 else s.timer
    let ends := (List.range 256).filterMap fun luck ↦
      (perform code (fun _ ↦ 0) 64 { s with timer := 1, luck, flags := 0 }).map ({ · with luck := 0 })
    let kinds := ends.eraseDups.map fun e ↦ (e, ends.count e)
    kinds.foldl (init := []) fun all (e, n) ↦
      let weight := weight * n / 256
      let more := if e.act != 1 then [(waited, e.index - 2, weight)] else follow code fuel e waited weight
      more.foldl (fun all w ↦ add w all) all

/-- All ways to reach the next punch from byte `index` with `timer` on the counter. -/
def nextPunch (code : Nat → Nat) (index timer : Nat) : List (Nat × Nat × Nat) :=
  follow code 6 { index, timer } 0 65536

/-- Every punch of a script with the byte it starts at. -/
def punches (script : List Op) : List (Nat × Nat × Nat) :=
  (script.foldl (init := (0, [])) fun (i, all) op ↦
    (i + (op.encode).length, match op with | .act rest a => all ++ [(i, rest, a % 128)] | _ => all)).2

def edges (script : List Op) : List Edge :=
  (punches script).flatMap fun (i, rest, _) ↦
    (nextPunch (codeOf (bytes script)) (i + 2) rest).map fun (wait, target, weight) ↦ ⟨i, wait, target, weight⟩

/-- The Markov chain before 1:30. -/
def earlyEdges : List Edge := [
  ⟨3, 25, 8, 32768⟩, ⟨3, 17, 8, 32768⟩,
  ⟨8, 9, 3, 10240⟩, ⟨8, 9, 15, 22528⟩, ⟨8, 33, 3, 10240⟩, ⟨8, 33, 15, 22528⟩,
  ⟨15, 8, 17, 65536⟩,
  ⟨17, 9, 22, 32768⟩, ⟨17, 33, 22, 32768⟩,
  ⟨22, 2, 24, 65536⟩,
  ⟨24, 161, 3, 16384⟩, ⟨24, 130, 3, 16384⟩, ⟨24, 34, 3, 16384⟩, ⟨24, 3, 3, 16384⟩]

/-- The Markov chain from 1:30 on. -/
def lateEdges : List Edge := [
  ⟨3, 25, 8, 32768⟩, ⟨3, 17, 8, 32768⟩,
  ⟨8, 21, 3, 8192⟩, ⟨8, 21, 15, 24576⟩, ⟨8, 13, 3, 8192⟩, ⟨8, 13, 15, 24576⟩,
  ⟨15, 8, 17, 65536⟩,
  ⟨17, 56, 25, 16384⟩, ⟨17, 48, 25, 16384⟩, ⟨17, 34, 25, 16384⟩, ⟨17, 26, 25, 16384⟩,
  ⟨25, 15, 27, 65536⟩, ⟨27, 4, 3, 65536⟩]

/-- Running the script model on every random byte gives exactly these edges. -/
theorem early_edges : edges early = earlyEdges := by decide +kernel
theorem late_edges : edges late = lateEdges := by decide +kernel

/-- Every punch has a successor for each pair of random bytes. -/
theorem whole : ∀ chain ∈ [earlyEdges, lateEdges], ∀ e ∈ chain,
    ((chain.filter (·.source == e.source)).map (·.weight)).sum = 65536 := by decide

/-- The shortest total wait over `n` more punches after the one at `source`, and its
    weight in units of `65536 ^ n`. The sum assumes independent random bytes. -/
def fastest (chain : List Edge) : Nat → Nat → Nat × Nat
  | 0, _ => (0, 1)
  | n + 1, source =>
    (chain.filter (·.source == source)).foldl (init := (0, 0)) fun best e ↦
      let (wait, weight) := fastest chain n e.target
      let (wait, weight) := (wait + e.wait, weight * e.weight)
      if best.2 == 0 || wait < best.1 then (wait, weight)
      else if wait == best.1 then (wait, best.2 + weight) else best

/-- Ten uppercuts come before the first knockdown if Mac takes 10 points after each.
    Their nine waits total at least 82 pictures. All nine are shortest with
    probability 121 / 32768. -/
theorem first_fall : (fastest earlyEdges 9 3).1 = 82 ∧
    (fastest earlyEdges 9 3).2 * 2 ^ 15 = 121 * 65536 ^ 9 := by decide +kernel

/-- Six uppercuts take his 56 points after that, with probability 11 / 128. -/
theorem second_fall : (fastest earlyEdges 5 3).1 = 45 ∧
    (fastest earlyEdges 5 3).2 * 2 ^ 7 = 11 * 65536 ^ 5 := by decide +kernel

/-- Six hooks take 30 points at 5 points each, with probability 3 / 256. -/
theorem third_fall : (fastest lateEdges 5 3).1 = 68 ∧
    (fastest lateEdges 5 3).2 * 2 ^ 8 = 3 * 65536 ^ 5 := by decide +kernel

/-- Every total wait over `n` more punches with its weight, shortest first. -/
def waits (chain : List Edge) (n source : Nat) : List (Nat × Nat) := Id.run do
  -- Weigh each punch and wait after k steps, with waits below 2,048 pictures.
  let mut now : Array Nat := (Array.replicate (64 * 2048) 0).set! (source * 2048) 1
  for _ in [0:n] do
    let mut after := Array.replicate (64 * 2048) 0
    for e in chain do
      for wait in [0:2048 - e.wait] do
        let weight := now[e.source * 2048 + wait]!
        if weight != 0 then
          after := after.modify (e.target * 2048 + wait + e.wait) (· + weight * e.weight)
    now := after
  let total := (List.range 2048).map fun wait ↦
    (wait, ((List.range 64).map fun node ↦ now[node * 2048 + wait]!).sum)
  return total.filter (·.2 != 0)

#guard (waits earlyEdges 2 3).head? == some (fastest earlyEdges 2 3)
#guard ((waits earlyEdges 2 3).map (·.2)).sum == 65536 ^ 2

/-! ## The random choices in TASVideos 4226M -/

/-- One choice. `picture` counts from the picture on which the bell rings. -/
structure Choice where
  picture : Nat
  afterSwitch : Bool
  /-- The script byte that asks, and the random state of that picture. -/
  index : Nat
  luck : Luck
  /-- The script's next byte and delay after the choice, or the delay after the punch. -/
  next : Nat
  timer : Nat

/-- Every choice Tyson's scripts make in that fight, from the bell to his last fall. -/
def replayed : List Choice := [
  ⟨199, false, 5, ⟨115, 231⟩, 8, 16⟩, ⟨311, false, 10, ⟨227, 157⟩, 13, 8⟩,
  ⟨319, false, 13, ⟨235, 37⟩, 17, 8⟩, ⟨518, false, 19, ⟨178, 110⟩, 22, 8⟩,
  ⟨720, false, 26, ⟨124, 128⟩, 29, 1⟩, ⟨721, false, 29, ⟨125, 192⟩, 32, 1⟩,
  ⟨819, false, 5, ⟨223, 49⟩, 8, 16⟩, ⟨931, false, 10, ⟨79, 165⟩, 13, 8⟩,
  ⟨939, false, 13, ⟨87, 232⟩, 17, 8⟩,
  ⟨1851, false, 5, ⟨231, 244⟩, 8, 16⟩, ⟨1963, false, 10, ⟨87, 159⟩, 13, 8⟩,
  ⟨1971, false, 13, ⟨95, 249⟩, 17, 8⟩, ⟨2170, false, 19, ⟨38, 38⟩, 22, 8⟩,
  ⟨3179, true, 5, ⟨23, 150⟩, 8, 16⟩, ⟨3273, true, 10, ⟨117, 116⟩, 13, 12⟩,
  ⟨3285, true, 13, ⟨129, 97⟩, 5, 1⟩, ⟨3363, true, 5, ⟨207, 215⟩, 8, 16⟩,
  ⟨3457, true, 10, ⟨45, 205⟩, 13, 12⟩, ⟨3469, true, 13, ⟨57, 88⟩, 17, 8⟩]

/-- What the script model does with a random byte at this choice. -/
def Choice.run (c : Choice) (luck : Nat) : Option (Nat × Nat) :=
  let code := codeOf (bytes (if c.afterSwitch then late else early))
  (Script.step code (fun _ ↦ 0) { index := c.index, luck }).map fun s ↦ (s.index, s.timer)

def Choice.agrees (c : Choice) (luck : Nat) : Bool := c.run luck == some (c.next, c.timer)

#guard replayed.length == 19 && replayed.all fun c ↦ c.agrees c.luck.byte

-- All 14 coins take the short delay. The TASVideos strategy page gives the short delay
-- to odd bytes, and 9 of these 14 bytes are even.
#guard ((replayed.filter (·.index != 13)).countP fun c ↦ c.luck.byte % 2 == 0) == 9
#guard (replayed.filter (·.index != 13)).length == 14

/-- How many of the 65,536 starting states give the fastest waits up to the first
    knockdown, for one fixed sequence of buttons. `sums` holds the change of the
    button sum before each of the nine choices. -/
def fastStarts (sums : List Nat) : Nat :=
  let tests := ((replayed.take 9).zip sums).map fun (c, sum) ↦
    (c.picture, sum, ((List.range 256).map c.agrees).toArray)
  ((List.range 256).map fun frame ↦ (List.range 256).countP fun sum ↦
    tests.all fun (picture, change, good) ↦
      good.getD (Luck.mk ((frame + picture) % 256) ((sum + change) % 256)).byte false).sum

end Lemurs.NES.Games.PunchOut.Mechanics.Tyson
