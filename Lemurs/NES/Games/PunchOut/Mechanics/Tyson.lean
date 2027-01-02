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

/-! ## The random choices in three recordings -/

/-- One choice. `picture` counts from the picture on which the bell rings. -/
structure Choice where
  picture : Nat
  afterSwitch : Bool
  /-- The script byte that asks. -/
  index : Nat
  /-- The random state of that picture in TASVideos 4226M, in cycle-perfect's run and
      in danielx's run. -/
  luck : List Luck
  /-- The script's next byte and delay after the choice, or the delay after the punch. -/
  next : Nat
  timer : Nat

/-- Every choice Tyson's scripts make from the bell to his last fall. The three
    recordings make the same ones on the same pictures with different bytes. -/
def replayed : List Choice := [
  ⟨199, false, 5, [⟨19, 176⟩, ⟨115, 231⟩, ⟨243, 3⟩], 8, 16⟩,
  ⟨311, false, 10, [⟨131, 40⟩, ⟨227, 157⟩, ⟨99, 245⟩], 13, 8⟩,
  ⟨319, false, 13, [⟨139, 46⟩, ⟨235, 37⟩, ⟨107, 31⟩], 17, 8⟩,
  ⟨518, false, 19, [⟨82, 40⟩, ⟨178, 110⟩, ⟨50, 117⟩], 22, 8⟩,
  ⟨720, false, 26, [⟨28, 96⟩, ⟨124, 128⟩, ⟨252, 231⟩], 29, 1⟩,
  ⟨721, false, 29, [⟨29, 96⟩, ⟨125, 192⟩, ⟨253, 231⟩], 32, 1⟩,
  ⟨819, false, 5, [⟨127, 32⟩, ⟨223, 49⟩, ⟨95, 140⟩], 8, 16⟩,
  ⟨931, false, 10, [⟨239, 152⟩, ⟨79, 165⟩, ⟨207, 135⟩], 13, 8⟩,
  ⟨939, false, 13, [⟨247, 190⟩, ⟨87, 232⟩, ⟨215, 14⟩], 17, 8⟩,
  ⟨1851, false, 5, [⟨135, 88⟩, ⟨231, 244⟩, ⟨103, 65⟩], 8, 16⟩,
  ⟨1963, false, 10, [⟨247, 224⟩, ⟨87, 159⟩, ⟨215, 236⟩], 13, 8⟩,
  ⟨1971, false, 13, [⟨255, 230⟩, ⟨95, 249⟩, ⟨223, 56⟩], 17, 8⟩,
  ⟨2170, false, 19, [⟨198, 192⟩, ⟨38, 38⟩, ⟨166, 68⟩], 22, 8⟩,
  ⟨3179, true, 5, [⟨183, 184⟩, ⟨23, 150⟩, ⟨151, 112⟩], 8, 16⟩,
  ⟨3273, true, 10, [⟨21, 16⟩, ⟨117, 116⟩, ⟨245, 124⟩], 13, 12⟩,
  ⟨3285, true, 13, [⟨33, 38⟩, ⟨129, 97⟩, ⟨1, 64⟩], 5, 1⟩,
  ⟨3363, true, 5, [⟨111, 106⟩, ⟨207, 215⟩, ⟨79, 136⟩], 8, 16⟩,
  ⟨3457, true, 10, [⟨205, 194⟩, ⟨45, 205⟩, ⟨173, 77⟩], 13, 12⟩,
  ⟨3469, true, 13, [⟨217, 198⟩, ⟨57, 88⟩, ⟨185, 129⟩], 17, 8⟩]

/-- What the script model does with a random byte at this choice. -/
def Choice.run (c : Choice) (luck : Nat) : Option (Nat × Nat) :=
  let code := codeOf (bytes (if c.afterSwitch then late else early))
  (Script.step code (fun _ ↦ 0) { index := c.index, luck }).map fun s ↦ (s.index, s.timer)

def Choice.agrees (c : Choice) (luck : Nat) : Bool := c.run luck == some (c.next, c.timer)

#guard replayed.length == 19 && replayed.all fun c ↦ c.luck.length == 3 && c.luck.all (c.agrees ·.byte)

-- All 42 coins take the short delay. The TASVideos strategy page gives the short delay
-- to odd bytes, and 19 of these 42 bytes are even.
#guard
  let coins := (replayed.filter (·.index != 13)).flatMap (·.luck)
  coins.length == 42 && coins.countP (·.byte % 2 == 0) == 19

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
