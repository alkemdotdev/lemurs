import Lemurs.NES.Accelerator.Synthetic
import Std.Data.HashMap

/-!
# Board descriptions as Rust

Print each description as a few Rust functions. `c` holds the registers and the
wires, `m` the memory chips, `p` the parts and `x` the current access, as in
`crates/accelerator/src/board/table.rs`. `vectors` runs random accesses on the
Lean boards, and a Rust test repeats them.
-/
namespace Lemurs.NES.Accelerator.Boards
open Lemurs.NES.Boards

private def memory : Memory → String
  | .prg => "Memory::Prg" | .work => "Memory::Work" | .chr => "Memory::Chr"
  | .chrRam => "Memory::ChrRam" | .names => "Memory::Names" | .inner => "Memory::Inner"
  | .disk => "Memory::Disk"

private def part : Part → String
  | .a12Counter => "Part::A12Counter" | .eeprom => "Part::Eeprom"
  | .mmc5Sound => "Part::Mmc5Sound" | .vrc6Sound => "Part::Vrc6Sound"
  | .vrc7Sound => "Part::Vrc7Sound" | .namco163Sound => "Part::Namco163Sound"
  | .sunsoft5BSound => "Part::Sunsoft5BSound" | .fdsSound => "Part::FdsSound"
  | .pic16c54 => "Part::Pic16C54"

/-- The expression is always 0 or 1. -/
private def isTruth : Expr → Bool
  | .bin .eq .. | .bin .lt .. | .pin .vertical | .pin .fourScreen | .pin .battery
  | .pin .chrRom | .pin .trainer => true
  | .bin .and a b | .bin .or a b => isTruth a && isTruth b
  | .const n => n ≤ 1
  | _ => false

/-- Addresses and masks read better in hexadecimal. -/
private def number (n : UInt32) : String :=
  if n < 16 then toString n else "0x" ++ String.ofList (Nat.toDigits 16 n.toNat)

private def element (base : Nat) (index : String) (count : Nat) : String :=
  (if base == 0 then "" else s!"{base} + ") ++ s!"{index} as usize % {count}"

mutual
private partial def value : Expr → String
  | .const n => number n
  | .reg i => s!"c.r[{i}]"
  | .regAt base i count => s!"c.r[{element base (value i) count}]"
  | .addr => "x.addr" | .data => "x.data" | .cycle => "x.cycle" | .before => "x.before"
  | .mapped => "x.mapped" | .openBus => "x.open"
  | .pin .switches => "c.pins.switches"
  | .banks m shift => s!"c.banks({memory m}, {shift})"
  | .peek m offset => s!"m.peek({memory m}, {value offset})"
  | .ask q port => s!"p.ask({part q}, {value port})"
  | .pick c a b => s!"(if {truth c} \{ {value a} } else \{ {value b} })"
  | .bin .and a b => s!"({value a} & {value b})"
  | .bin .or a b => s!"({value a} | {value b})"
  | .bin .xor a b => s!"({value a} ^ {value b})"
  | .bin .add a b => s!"{operand a}.wrapping_add({value b})"
  | .bin .sub a b => s!"{operand a}.wrapping_sub({value b})"
  | .bin .mul a b => s!"{operand a}.wrapping_mul({value b})"
  | .bin .mod a b => s!"{operand a}.checked_rem({value b}).unwrap_or({value a})"
  | .bin .shl a (.const n) => s!"({value a} << {n % 32})"
  | .bin .shr a (.const n) => s!"({value a} >> {n % 32})"
  | .bin .shl a b => s!"{operand a}.wrapping_shl({value b})"
  | .bin .shr a b => s!"{operand a}.wrapping_shr({value b})"
  | e => s!"u32::from({truth e})"
/-- A receiver of a method call needs a type. -/
private partial def operand : Expr → String
  | .const n => s!"{number n}u32"
  | e => value e
private partial def truth : Expr → String
  | .const n => if n == 0 then "false" else "true"
  | .pin .vertical => "c.pins.vertical"
  | .pin .fourScreen => "c.pins.four_screen"
  | .pin .battery => "c.pins.battery"
  | .pin .chrRom => "c.pins.chr_rom"
  | .pin .trainer => "c.pins.trainer"
  | .bin .eq (.bin .lt a b) (.const 0) => s!"({value a} >= {value b})"
  | .bin .eq (.bin .eq a b) (.const 0) =>
    if isTruth (.bin .eq a b) && b == .const 0 && isTruth a then truth a
    else s!"({value a} != {value b})"
  | .bin .eq a (.const 0) => if isTruth a then s!"!{truth a}" else s!"({value a} == 0)"
  | .bin .eq a b => s!"({value a} == {value b})"
  | .bin .lt a b => s!"({value a} < {value b})"
  | .bin .and a b => if isTruth a && isTruth b then s!"({truth a} && {truth b})"
      else s!"(({value a} & {value b}) != 0)"
  | .bin .or a b => if isTruth a && isTruth b then s!"({truth a} || {truth b})"
      else s!"(({value a} | {value b}) != 0)"
  | e => s!"({value e} != 0)"
end

private def block (lines : List String) : List String := lines.map ("    " ++ ·)

private def both (c : Expr) (yes no : List String) : List String :=
  if no.isEmpty then [s!"if {truth c} \{"] ++ block yes ++ ["}"]
  else if yes.isEmpty then [s!"if !{truth c} \{"] ++ block no ++ ["}"]
  else match no with
    | first :: rest =>
      -- A chain of cases reads better without deeper and deeper blocks.
      if first.startsWith "if " && rest.getLast? == some "}" && rest.all (fun l ↦ l.startsWith " " ||
          l.startsWith "}") then
        [s!"if {truth c} \{"] ++ block yes ++ ["} else " ++ first] ++ rest
      else [s!"if {truth c} \{"] ++ block yes ++ ["} else {"] ++ block no ++ ["}"]
    | [] => []

/-- The bits of register `i` that an expression uses. -/
private def usedBits (i : Nat) : Expr → UInt32
  | .bin .and (.reg j) (.const mask) => if i == j then mask else 0
  | .bin .and (.bin .shr (.reg j) (.const n)) (.const mask) => if i == j then mask <<< n else 0
  | .reg j => if i == j then 0xffffffff else 0
  | .regAt base e count =>
    usedBits i e ||| if base ≤ i && i < base + count then 0xffffffff else 0
  | .peek _ e | .ask _ e => usedBits i e
  | .bin _ a b => usedBits i a ||| usedBits i b
  | .pick c a b => usedBits i c ||| usedBits i a ||| usedBits i b
  | _ => 0

private def sourceBits (i : Nat) : Source → UInt32
  | .bank _ n writable => usedBits i n ||| usedBits i writable
  | .nothing => 0
  | .pick c a b => usedBits i c ||| sourceBits i a ||| sourceBits i b

private def videoSources (b : Board) : List Source := b.ppu.map (·.source) ++ b.names ++ b.upper

/-- For each register, the bits that move the CPU's map and the PPU's map. -/
private def moveTable (b : Board) : List (UInt32 × UInt32) :=
  let any := fun sources i ↦ sources.foldl (fun bits s ↦ bits ||| sourceBits i s) 0
  let all := (List.range State.registerCount).map fun i ↦
    (any (b.cpu.map (·.source)) i, any (videoSources b) i)
  (all.reverse.dropWhile (· == (0, 0))).reverse

/-- Whether a change of these registers can move a map. -/
private def moves (b : Board) (regs : Nat) : Bool := regs &&& State.windowRegs b != 0

private def range (base count : Nat) : Nat := ((1 <<< count) - 1) <<< base

/-- Statements that run the actions. `moved` collects the maps to rebuild. -/
private partial def statements (b : Board) : List Action → List String
  | [] => []
  | .set i e :: rest =>
    let change := if moves b (1 <<< i) then s!"moved |= c.set({i}, {value e}, MOVES);"
      else s!"c.r[{i}] = {value e};"
    change :: statements b rest
  | .setAt base i count e :: rest =>
    let index := element base (value i) count
    let change := if moves b (range base count) then s!"moved |= c.set({index}, {value e}, MOVES);"
      else s!"c.r[{index}] = {value e};"
    change :: statements b rest
  | .poke m offset v :: rest => s!"m.poke({memory m}, {value offset}, {value v});" :: statements b rest
  | .fill m offset count v :: rest =>
    s!"m.fill({memory m}, {value offset}, {value count}, {value v});" :: statements b rest
  | .send q port v :: rest => s!"p.send({part q}, {value port}, {value v});" :: statements b rest
  | .when c yes no :: rest =>
    (match statements b yes, statements b no with
      | [], [] => []
      | yes, no => both c yes no) ++ statements b rest

/-! ## Who looks at what

The event-driven engine lets the PPU and the mapper chip's clock fall behind the CPU.
That only works for two of them that share nothing, so collect what each one sees and
changes. -/

/-- Sets of registers, chips and parts, one bit each. -/
private structure Touch where
  regs : Nat := 0
  chips : Nat := 0
  parts : Nat := 0
  deriving Inhabited

private instance : HOr Touch Touch Touch :=
  ⟨fun a b ↦ ⟨a.regs ||| b.regs, a.chips ||| b.chips, a.parts ||| b.parts⟩⟩

private def Touch.meets (a b : Touch) : Bool :=
  a.regs &&& b.regs != 0 || a.chips &&& b.chips != 0 || a.parts &&& b.parts != 0

private def union (touches : List Touch) : Touch := touches.foldl (· ||| ·) {}

private def chipTouch (m : Memory) : Touch :=
  let bit := fun (m : Memory) ↦ 1 <<< m.code.toNat
  -- Pattern RAM answers for a ROM that the board lacks.
  { chips := if m == .chr then bit .chr ||| bit .chrRam else bit m }

private def partTouch (q : Part) : Touch :=
  { parts := match q with
      | .a12Counter => 1 | .eeprom => 2 | .mmc5Sound => 4 | .vrc6Sound => 8 | .vrc7Sound => 16
      | .namco163Sound => 32 | .sunsoft5BSound => 64 | .fdsSound => 128
      | .pic16c54 => 256 }

private def exprSees : Expr → Touch
  | .reg i => { regs := 1 <<< i }
  | .regAt base i count => { regs := range base count } ||| exprSees i
  | .peek m e => chipTouch m ||| exprSees e
  | .ask q e => partTouch q ||| exprSees e
  | .bin _ a b => exprSees a ||| exprSees b
  | .pick c a b => exprSees c ||| exprSees a ||| exprSees b
  | _ => {}

private def sourceSees : Source → Touch
  | .bank m n writable => chipTouch m ||| exprSees n ||| exprSees writable
  | .nothing => {}
  | .pick c a b => exprSees c ||| sourceSees a ||| sourceSees b

/-- The chips that a write can reach through a window. -/
private def sourceWrites : Source → Touch
  | .bank _ _ (.const 0) | .nothing => {}
  | .bank m _ _ => chipTouch m
  | .pick _ a b => sourceWrites a ||| sourceWrites b

private partial def actionSees : Action → Touch
  | .set _ e => exprSees e
  | .setAt _ i _ e | .poke _ i e | .send _ i e => exprSees i ||| exprSees e
  | .fill _ i count e => exprSees i ||| exprSees count ||| exprSees e
  | .when c yes no => exprSees c ||| union ((yes ++ no).map actionSees)

private partial def actionChanges : Action → Touch
  | .set i _ => { regs := 1 <<< i }
  | .setAt base _ count _ => { regs := range base count }
  | .poke m .. | .fill m .. => chipTouch m
  | .send q .. => partTouch q
  | .when _ yes no => union ((yes ++ no).map actionChanges)

private def sees (acts : List Action) : Touch := union (acts.map actionSees)
private def changes (acts : List Action) : Touch := union (acts.map actionChanges)

private def repliesSee (replies : List Reply) : Touch :=
  union (replies.map fun a ↦ exprSees a.condition ||| exprSees a.value ||| sees a.actions)

private def videoWindows (b : Board) : Touch := union ((videoSources b).map sourceSees)

/-- What the PPU's windows depend on, or a write through them that is still on its way. -/
private def videoSees (b : Board) : Touch := videoWindows b ||| sees b.stored

/-- Whether the PPU can notice at once that this chip or part changed, or a later action
of the same write can. The walk below does not change either. -/
private def notices (b : Board) (touch : Touch) : Bool :=
  touch.meets (partTouch .a12Counter ||| videoSees b ||| sees b.write)

/-- The same walk on a copy of the registers. Collect `PPU` if what the PPU reads can
change, and `COUNTER` if its interrupt can come sooner. Stop before anything that the
copy does not follow. -/
private partial def reaches (b : Board) : List Action → List String
  | [] => []
  | .set i e :: rest =>
    change (1 <<< i) s!"{i}" (value e) ++ reaches b rest
  | .setAt base i count e :: rest =>
    let index := element base (value i) count
    change (range base count) index (value e) ++ reaches b rest
  | .poke m .. :: rest | .fill m .. :: rest =>
    if (m == .prg || m == .work) && !notices b (chipTouch m) then reaches b rest else [stop]
  | .send q .. :: rest => if notices b (partTouch q) then [stop] else reaches b rest
  | .when c yes no :: rest =>
    both c (reaches b yes) (reaches b no) ++ reaches b rest
where
  change (regs : Nat) (index value : String) : List String :=
    if State.videoRegs b &&& regs != 0 then [s!"reached |= c.set({index}, {value}, MOVES) & PPU;"]
    else if (sees b.stored).regs &&& regs != 0 then
      [s!"if c.r[{index}] != {value} \{", "    reached |= PPU;", "}", s!"c.r[{index}] = {value};"]
    else [s!"c.r[{index}] = {value};"]
  -- A later action of the same write may start the counter.
  stop := if (changes b.write).meets (partTouch .a12Counter) then "return PPU | COUNTER;" else "return PPU;"

/-- Nothing follows an unconditional return. -/
private def untilReturn (lines : List String) : List String :=
  match lines.span (!·.startsWith "return ") with
  | (before, []) => before ++ ["reached"]
  | (before, last :: _) => before ++ [last]

private def mayBeOpen : Source → Bool
  | .nothing => true
  | .bank .. => false
  | .pick _ a b => mayBeOpen a || mayBeOpen b

/-- Ask first and then name the bank, so that windows can share the question. -/
private partial def ask : Source → Source
  | .bank m (.pick c a b) writable => .pick c (ask (.bank m a writable)) (ask (.bank m b writable))
  | .pick c a b => .pick c (ask a) (ask b)
  | source => source

private def overlap (a b : Window) : Bool :=
  a.start < b.start + (1 <<< b.shift) && b.start < a.start + (1 <<< a.shift)

/-- Windows with a common condition, and the sources for both of its answers. -/
private def split (c : Expr) : List Window → List Window × List Window × List Window
  | ⟨start, shift, .pick d a b⟩ :: rest =>
    if c == d then
      let (yes, no, rest) := split c rest
      (⟨start, shift, a⟩ :: yes, ⟨start, shift, b⟩ :: no, rest)
    else ([], [], ⟨start, shift, .pick d a b⟩ :: rest)
  | rest => ([], [], rest)

/-- Four name tables in the console's own RAM. -/
private def tables : List Window → Option (List Nat × List Window)
  | ⟨0x2000, 10, .bank .names (.const a) 1⟩ :: ⟨_, _, .bank .names (.const b) 1⟩ ::
    ⟨_, _, .bank .names (.const c) 1⟩ :: ⟨_, _, .bank .names (.const d) 1⟩ :: rest =>
    some ([a, b, c, d].map (·.toNat), rest)
  | _ => none

/-- Fill windows that do not overlap. Neighbors share the test that picks their banks. -/
private partial def fill (put : String) (ws : List Window) : List String :=
  if let some (pages, rest) := tables ws then s!"map.names(c, {pages});" :: fill put rest else
  match ws with
  | [] => []
  | ⟨_, _, .nothing⟩ :: rest => fill put rest
  | ⟨start, shift, .bank m n writable⟩ :: rest =>
    s!"map.{put}(c, {number start.toUInt32}, {shift}, {memory m}, {value n}, {truth writable});"
      :: fill put rest
  | ⟨_, _, .pick c _ _⟩ :: _ =>
    let (yes, no, rest) := split c ws
    both c (fill put yes) (fill put no) ++ fill put rest

/-- The map starts out open. Only a window over an earlier one has to clear it, and
the order of those two matters. -/
private def windows (put : String) (ws : List Window) : List String :=
  let ws := ws.map fun w ↦ { w with source := ask w.source }
  let (groups, last) := ws.foldl (init := (([] : List (List Window)), ([] : List Window)))
    fun (groups, group) w ↦
      if group.any (overlap w) then (groups ++ [group], [w]) else (groups, group ++ [w])
  (groups ++ [last]).zipIdx.flatMap fun (group, i) ↦
    let before := ((groups ++ [last]).take i).flatten
    (group.filter fun w ↦ before.any (overlap w) && mayBeOpen w.source).map
        (fun w ↦ s!"map.{put}_open({number w.start.toUInt32}, {w.shift});")
      ++ fill put group

private def cpuWindows (b : Board) : List String := windows "cpu" b.cpu

private def ppuWindows (b : Board) : List String :=
  let names := (b.names ++ b.upper).zipIdx.map fun (source, i) ↦ Window.mk (0x2000 + 0x400 * i) 10 source
  windows "ppu" (b.ppu ++ names)

/-! ## Functions

Many boards share a circuit, so each distinct function appears once. -/

private structure Printed where
  code : String := ""
  /-- The name of each function by its kind and its text. -/
  names : Std.HashMap String String := {}

/-- Print `text` with a new name in place of `@`, unless the same text has a name. -/
private def define (kind text : String) : StateM Printed String := do
  let printed ← get
  if let some name := printed.names[kind ++ text]? then return name
  let name := s!"{kind}_{printed.names.size}"
  set { code := printed.code ++ text.replace "@" name, names := printed.names.insert (kind ++ text) name
        : Printed }
  return name

private def function (kind parameters : String) (body : List String) : StateM Printed String :=
  define kind (s!"fn @{parameters} \{\n" ++ String.join ((block body).map (· ++ "\n")) ++ "}\n")

private def context := "c: &mut Core, m: &mut Chips, p: &mut Parts, x: &Access"
private def viewer := "c: &Core, m: &Chips, p: &Parts, x: &Access"

/-- Let the statements name the board's table of register bits that move a map. -/
private def withMoves (b : Board) (lines : List String) : StateM Printed (List String) := do
  if lines.all fun line ↦ (line.splitOn "MOVES").length == 1 then return lines
  let rows := (moveTable b).map fun (cpu, ppu) ↦ s!"[{number cpu}, {number ppu}]"
  let name ← define "MOVES"
    s!"static @: [[u32; 2]; {rows.length}] = [{String.intercalate ", " rows}];\n"
  return lines.map (·.replace "MOVES" s!"&{name}")

/-- A function with statements about registers. -/
private def act (b : Board) (kind parameters : String) (lines : List String) :
    StateM Printed String := do
  function kind (parameters ++ " -> u8") (["let mut moved = 0;"] ++ (← withMoves b lines) ++ ["moved"])

private def actions (b : Board) (kind : String) (acts : List Action) : StateM Printed String :=
  if acts.isEmpty then return "None" else
  return s!"Some({← act b kind s!"({context})" (statements b acts)})"

private partial def replies (b : Board) : List Reply → List String
  | [] => ["None"]
  | a :: rest => [s!"if {truth a.condition} \{", s!"    return Some({value a.value} as u8);", "}"]
      ++ replies b rest

/-- Run the actions of the reply that answered. -/
private partial def after (b : Board) : List Reply → List String
  | [] => []
  | a :: rest => both a.condition (statements b a.actions) (after b rest)

/-- What an expression can be if only the address is known. -/
private partial def known (addr : UInt32) : Expr → Option UInt32
  | .const n => some n
  | .addr => some addr
  | .bin op a b => match op, known addr a, known addr b with
    | .and, some 0, _ | .and, _, some 0 => some 0
    | _, some a, some b => some (op.apply a b)
    | _, _, _ => none
  | .pick c a b => match known addr c with
    | some 0 => known addr b
    | some _ => known addr a
    | none => none
  | _ => none

private def mayAnswer (b : Board) (first last : Nat) : Bool :=
  (List.range (last + 1 - first)).any fun i ↦
    b.read.any fun a ↦ known (first + i).toUInt32 a.condition != some 0

/-- Whether a write to this address can run an action. -/
private partial def mayAct (addr : UInt32) : List Action → Bool
  | [] => false
  | .when c yes no :: rest =>
    (match known addr c with
      | some 0 => mayAct addr no
      | some _ => mayAct addr yes
      | none => mayAct addr yes || mayAct addr no) || mayAct addr rest
  | _ => true

private def watchesWork (b : Board) : Bool :=
  (List.range 0x2000).any fun i ↦ mayAct (0x6000 + i).toUInt32 b.write

/-- Whether actions can change what the PPU reads or clocks. -/
private def touchVideo (b : Board) (acts : List Action) : Bool :=
  let changed := changes acts
  let cpuOnly := chipTouch .prg ||| chipTouch .work
  changed.meets (partTouch .a12Counter ||| videoSees b) ||
    changed.chips &&& cpuOnly.chips != changed.chips

/-- Whether some actions reach a chip, as the clock of a disk drive does. -/
private def pokes (acts : List Action) : Bool := (changes acts).chips != 0

/-- Whether someone other than the CPU's windows looks at the work RAM or changes it.
The event-driven CPU can then not borrow the chip. -/
private def sharesWork (b : Board) : Bool :=
  let hooks := b.write ++ b.tick ++ b.addressed ++ b.fetched ++ b.presented ++ b.stored ++
    b.read.flatMap (·.actions)
  (chipTouch .work).meets
    (videoWindows b ||| sees hooks ||| changes hooks ||| repliesSee (b.read ++ b.supply))

/-- Whether the chips have to run in step. The event-driven engine lets the PPU and the
clock of the mapper chip fall behind the CPU. It settles both before the CPU reads or
writes the cartridge, but that is too late in these cases.

1. The PPU's fetches and the clock depend on each other.
2. A fetch moves the interrupt pin.
3. A fetch or the clock changes what the CPU's windows show. The CPU runs on a copy.
4. A write through the PPU depends on the clock, moves the interrupt pin or changes what
   the CPU's windows show or what a write of the CPU looks at. The PPU delays such a write
   while it draws, and then the CPU may already be further on.
5. The chip follows the address bus of the CPU, which a debt does not record. -/
private def lockstep (b : Board) : Bool :=
  let follows := b.presented ++ b.fetched
  let pin := exprSees b.irq
  let clocked := union ((b.parts.filter (· != .a12Counter)).map partTouch)
  let clock := changes b.tick ||| clocked
  let clockSees := sees b.tick ||| clocked
  let fetchSees := videoWindows b ||| sees follows ||| repliesSee b.supply
  let stored := changes b.stored ||| { chips := (videoWindows b).chips }
  let written := changes b.stored ||| union ((videoSources b).map sourceWrites)
  (changes follows).meets (clock ||| clockSees) || clock.meets fetchSees ||
  (changes follows).meets (pin ||| partTouch .a12Counter) ||
  (changes follows ||| clock ||| written).meets (union (b.cpu.map fun w ↦ sourceSees w.source)) ||
  written.meets (sees b.write) ||
  stored.meets (clock ||| clockSees ||| partTouch .a12Counter) || clock.meets (sees b.stored) ||
  stored.meets pin || !b.addressed.isEmpty

/-- Numbers in a description, which mark the addresses that it decodes. -/
private partial def constants : Expr → List UInt32
  | .const n => [n]
  | .regAt _ e _ | .peek _ e | .ask _ e => constants e
  | .bin _ a b => constants a ++ constants b
  | .pick c a b => constants c ++ constants a ++ constants b
  | _ => []

private partial def actionConstants : List Action → List UInt32
  | [] => []
  | .when c yes no :: rest =>
    constants c ++ actionConstants yes ++ actionConstants no ++ actionConstants rest
  | _ :: rest => actionConstants rest

/-- The CPU addresses that a description decodes, for programs that test it. -/
private def cpuMarks (b : Board) : List UInt32 :=
  let all := actionConstants b.write ++ b.read.flatMap fun a ↦ constants a.condition
  (all.filter fun n ↦ n >= 0x4020 && n < 0x10000).eraseDups

/-- The same actions without what they write to chips. The interrupt pin does not
depend on it, so a copy of the registers can run ahead. -/
private partial def withoutPokes : List Action → List Action
  | [] => []
  | .poke .. :: rest | .fill .. :: rest => withoutPokes rest
  | .when c yes no :: rest => .when c (withoutPokes yes) (withoutPokes no) :: withoutPokes rest
  | a :: rest => a :: withoutPokes rest

/-- The clock of a board: a run of cycles, and a look ahead on a copy. -/
private def ticker (b : Board) (irq : String) : StateM Printed String := do
  if b.tick.isEmpty then return "None"
  let clock := fun kind (chips : String) acts ↦
    act b kind s!"(c: &mut Core, m: {chips})" (statements b acts)
  let pokes := pokes b.tick
  let tick ← clock "tick" (if pokes then "&mut Chips" else "&Chips") b.tick
  let look ← if pokes then clock "look" "&Chips" (withoutPokes b.tick) else pure tick
  let run ← function "run" "(c: &mut Core, m: &mut Chips, cycles: u32) -> u8"
    [s!"run(c, cycles, |c| {tick}(c, m))"]
  let ahead ← function "ahead" "(c: &Core, m: &Chips, cycles: u32) -> u32"
    [s!"ahead(c, cycles, |c| {look}(c, m), {irq})"]
  return s!"Some(Ticker \{ run: {run}, ahead: {ahead} })"

private def startup : Option Startup → String
  | none => "None"
  | some .nes001 => "Some(Startup::Nes001)"
  | some .famicom => "Some(Startup::Famicom)"
  | some .clone => "Some(Startup::Clone)"

/-- Print the functions of one board and return its row in the table. -/
private def board (e : Entry) : StateM Printed String := do
  let b := e.board
  let some_ := fun (used : Bool) (name : StateM Printed String) ↦
    (if used then return s!"Some({← name})" else return "None" : StateM Printed String)
  let hasIrq := match b.irq with | .const 0 => false | _ => true
  let irq ← if hasIrq || !b.tick.isEmpty then function "irq" "(c: &Core) -> bool" [truth b.irq]
    else pure ""
  let reaches ← some_ (!b.write.isEmpty) do
    function "reaches" "(c: &Core, m: &Chips, p: &Parts, x: &Access) -> u8"
      (["let mut c = *c;", "let mut reached = 0;"] ++ (← withMoves b (untilReturn (reaches b b.write))))
  let fields : List (String × String) := [
    ("name", s!"{repr b.name}"), ("mapper", s!"{e.mapper}"), ("submappers", s!"&{e.submappers}"),
    ("parts", s!"&[{String.intercalate ", " (b.parts.map part)}]"),
    ("marks", s!"&[{String.intercalate ", " ((cpuMarks b).map number)}]"),
    ("conflicts", s!"{b.conflicts}"), ("writes_from", s!"{b.writesFrom}"),
    ("inner_bytes", s!"{b.innerBytes}"), ("legacy_work", s!"{b.legacyWork}"),
    ("legacy_chr_ram", s!"{b.legacyChrRam}"), ("legacy_patterns", s!"{b.legacyPatterns}"),
    ("always_patterns", s!"{b.alwaysPatterns}"),
    ("needs_patterns", s!"{State.needsPatterns b}"), ("upper", s!"{!b.upper.isEmpty}"),
    ("soft", s!"{b.soft}"), ("trainer_at", s!"{b.trainerAt}"), ("extra_rom", s!"{b.extraRom}"),
    ("speech_rom", s!"{b.speechRom}"), ("needs_extra_rom", s!"{b.needsExtraRom}"),
    ("reads_work", s!"{mayAnswer b 0x6000 0x7fff}"), ("reads_rom", s!"{mayAnswer b 0x8000 0xffff}"),
    ("writes_work", s!"{watchesWork b}"), ("lockstep", s!"{lockstep b}"), ("shares_work", s!"{sharesWork b}"),
    ("work_reaches", s!"{notices b (chipTouch .work)}"),
    ("reads_reach", s!"{b.read.any fun a ↦ touchVideo b a.actions}"),
    ("power", ← actions b "power" b.power), ("reset", ← actions b "reset" b.reset),
    ("insert", ← actions b "insert" b.insert), ("typed", ← actions b "typed" b.typed),
    ("write", ← actions b "write" b.write),
    ("reaches", reaches),
    ("cpu", ← function "cpu" "(c: &Core, map: &mut Map)" (cpuWindows b)),
    ("ppu", ← function "ppu" "(c: &Core, map: &mut Map)" (ppuWindows b)),
    ("read", ← some_ (!b.read.isEmpty) (function "read" s!"({viewer}) -> Option<u8>" (replies b b.read))),
    ("after", ← some_ (!b.read.isEmpty) (act b "after" s!"({context})" (after b b.read))),
    ("supply", ← some_ (!b.supply.isEmpty)
      (function "supply" s!"({viewer}) -> Option<u8>" (replies b b.supply))),
    ("ticker", ← ticker b irq), ("irq", if hasIrq then s!"Some({irq})" else "None"),
    ("addressed", ← actions b "addressed" b.addressed),
    ("fetched", ← actions b "fetched" b.fetched), ("presented", ← actions b "presented" b.presented),
    ("stored", ← actions b "stored" b.stored), ("startup", startup b.startup)]
  let row := fields.map fun (name, text) ↦ s!"{name}: {text}"
  return s!"    // {b.source}\n    Wiring \{ {String.intercalate ", " row} },\n"

/-- The RGB chips by their number, as in `VideoChip.code`. -/
private def videoChips : String :=
  let rows := VideoChip.all.map fun c ↦
    let colors := (c.colors.getD (Array.replicate 64 0)).toList.map toString
    s!"    VideoWiring \{ rgb: {c.colors.isSome}, skips_dot: {c.skipsDot}, \
      swaps_control: {c.swapsControl}, signature: {c.signature}, \
      colors: [{String.intercalate ", " colors}] },\n"
  s!"pub(crate) static VIDEO_CHIPS: [VideoWiring; {rows.length}] = [\n" ++
    String.join rows ++ "];\n"

private def table (name : String) (entries : List Entry) : String :=
  let (rows, printed) := (entries.mapM board).run {}
  printed.code ++ s!"pub(in super::super) static {name}: [Wiring; {entries.length}] = [\n" ++
    String.join rows ++ "];\n"

def boardsRust : String :=
  s!"pub(in super::super) const REGISTERS: usize = {State.registerCount};\n" ++ table "BOARDS" all ++
    videoChips

def syntheticRust (entries : List Entry) : String := table "SYNTHETIC" entries

/-! ## Random accesses -/

private structure Random where
  seed : UInt64

private def Random.next (r : Random) : UInt32 × Random :=
  let seed := r.seed * 6364136223846793005 + 1442695040888963407
  ((seed >>> 33).toUInt32, ⟨seed⟩)

private def word (out : ByteArray) (n : UInt32) : ByteArray :=
  (((out.push n.toUInt8).push (n >>> 8).toUInt8).push (n >>> 16).toUInt8).push (n >>> 24).toUInt8

/-- FNV-1a over 32-bit words. -/
private def mix (hash n : UInt32) : UInt32 := (hash ^^^ n) * 16777619

private def digest (s : State) (answer : UInt32) : UInt32 :=
  let hash := mix (mix 2166136261 answer) (if s.irq then 1 else 0)
  let hash := s.cpuMap.foldl mix hash
  let hash := s.ppuMap.foldl mix hash
  s.regs.foldl mix hash

/-- Each chip byte depends on its bank and its offset. -/
def pattern (size : Nat) : ByteArray := ⟨(Array.range size).map fun i ↦
  ((i >>> 10) * 37 + i * 11 + (i >>> 18)).toUInt8⟩

/-- An image with this much program, pattern and work memory. Sizes are in
16 KiB and 8 KiB units and as NES 2.0 shift counts. A board that needs an extra ROM
gets 1 KiB. -/
def image (mapper submapper prg chr work chrRam flags : Nat) : ByteArray :=
  let extra := ((find mapper submapper).map (·.needsExtraRom)).getD false
  let header : ByteArray := ⟨#[0x4e, 0x45, 0x53, 0x1a, prg.toUInt8, chr.toUInt8,
    (((mapper &&& 15) <<< 4) ||| flags).toUInt8, ((mapper &&& 0xf0) ||| 8).toUInt8,
    ((mapper >>> 8) ||| (submapper <<< 4)).toUInt8, 0, work.toUInt8, chrRam.toUInt8, 0, 0,
    if extra then 1 else 0, 0]⟩
  header ++ pattern (prg * 16384) ++ pattern (chr * 8192) ++ pattern (if extra then 1024 else 0)

/-- One access: its kind, an address and a value. -/
def access (s : State) (kind addr v : UInt32) (time : Nat) : UInt32 × State :=
  let a := addr.toNat
  match kind.toNat with
  | 0 => (0, s.cpuWrite a v.toUInt8 time.toUInt32)
  | 1 => let (byte, s) := s.cpuFetch a v.toUInt8 time.toUInt32; (byte.toUInt32, s)
  | 2 => let (byte, s) := s.ppuFetch a; (byte.toUInt32, s)
  | 3 => (0, s.ppuWrite a v.toUInt8)
  | 4 => (0, s.observe a (3 * time + v.toNat % 3))
  -- Each cycle has another address, for a chip that watches them.
  | 5 => (0, (List.range v.toNat).foldl (fun s i ↦ s.tick ((a + i * i * 16) % 0x10000)) s)
  | 7 => (0, s.insertSide (v.toNat % 3))
  | 8 => (0, s.typeKey v.toUInt8)
  | _ => (0, s.softReset)

/-- The sizes that every board meets. -/
def setups : List (Nat × Nat × Nat × Nat × Nat) :=
  [(8, 16, 7, 0, 0), (32, 32, 9, 7, 1), (2, 0, 0, 7, 9), (3, 1, 7, 0, 1)]

/-- Accesses for one board on one set of chips: a sized image header, then each
access with the digest of the state after it. -/
def script (synthetic : List Entry) (e : Entry) (submapper setup count : Nat) : ByteArray := Id.run do
  let (prg, chr, work, chrRam, flags) := setups[setup]!
  let .ok start := Synthetic.parse synthetic (image e.mapper submapper prg chr work chrRam flags)
    | return .empty
  -- A disk drive gets two sides of noise, which has a byte after every gap.
  let drive := !e.board.insert.isEmpty
  let keys := !e.board.typed.isEmpty
  let start := if !drive then start else
    { start with disk := pattern (2 * DiskTrack.trackCells) }.insertSide 1
  let marks := (constants e.board.irq ++ actionConstants
    (e.board.write ++ e.board.tick ++ e.board.fetched ++ e.board.presented ++ e.board.stored)
    ++ (e.board.read ++ e.board.supply).flatMap fun a ↦ constants a.condition).toArray
  let cpuMarks := marks.filter fun n ↦ n >= min 0x4020 e.board.writesFrom.toUInt32 && n < 0x10000
  let ppuMarks := marks.filter (· < 0x3f00)
  let mut r : Random := ⟨(e.mapper * 64 + submapper * 4 + setup).toUInt64⟩
  let mut s := start
  let mut out := ByteArray.empty
  for i in [:count] do
    let (pick, r1) := r.next
    let (place, r2) := r1.next
    let (v, r3) := r2.next
    r := r3
    -- Mostly writes, then reads, fetches, time and a rare reset.
    let choice := pick % 64
    let kind : UInt32 := if keys && choice < 8 then 8
      else if choice < 28 then 0 else if choice < 36 then 1 else if choice < 44 then 2
      else if choice < 47 then 3 else if choice < 55 then 4 else if choice < 63 then 5
      else if drive then 7 else 6
    let near := fun (marks : Array UInt32) (other : UInt32) ↦
      if marks.isEmpty || (place >>> 28) < 4 then other
      else marks[(place >>> 16).toNat % marks.size]! + (if place &&& 64 == 0 then place &&& 7 else 0)
    let addr : UInt32 := match kind with
      | 0 => near cpuMarks (0x4020 + place % 0xbfe0)
      | 1 => max 0x4020 (near cpuMarks (0x4020 + place % 0xbfe0))
      | 2 | 3 | 4 => near ppuMarks (place % 0x3f00) % 0x3f00
      | 5 => place % 0x10000
      | _ => 0
    let addr := min addr 0xffff
    let v := if kind == 5 then 1 + v % 200 else (v >>> 7) &&& 0xff
    let (answer, next) := access s kind addr v (7 * i)
    s := next
    out := word (word (word out (kind ||| (addr <<< 8))) v) (digest s answer)
  return out

/-! Random accesses seldom form a transfer, so boards with a serial EEPROM also
run whole transfers through $800D, with the second clock at $8000. -/

/-- The levels that the board puts on the wires, and the accesses so far. -/
private structure Wires where
  second : Bool := false
  clock : Bool := false
  /-- Bits 7 and 6 of $800D. Bit 7 lets go of the data line. -/
  level : UInt32 := 0x40
  log : Array (UInt32 × UInt32 × UInt32) := #[]

namespace Wires

private def put (w : Wires) (access : UInt32 × UInt32 × UInt32) : Wires :=
  { w with log := w.log.push access }

private def clocked (w : Wires) (clock : Bool) : Wires :=
  let bit := fun (n : UInt32) ↦ if clock then n else 0
  { w with clock }.put (if w.second then (0, 0x8000, bit 8) else (0, 0x800d, w.level ||| bit 0x20))

private def leveled (w : Wires) (level : UInt32) : Wires :=
  { w with level }.put (0, 0x800d, level ||| if w.clock && !w.second then 0x20 else 0)

private def start (w : Wires) : Wires := (((w.clocked false).leveled 0x40).clocked true).leveled 0
private def stop (w : Wires) : Wires := (((w.clocked false).leveled 0).clocked true).leveled 0x40

/-- One clock with this level on the data line, then a look at the line. -/
private def bit (w : Wires) (level : UInt32) : Wires :=
  (((w.clocked false).leveled level).clocked true).put (1, 0x6000, 0x5a)

/-- Send `count` bits of a byte, the highest one first. -/
private def bits (w : Wires) (byte : UInt32) (count : Nat := 8) : Wires :=
  (List.range count).foldl (init := w) fun w i ↦
    w.bit (if byte.toNat.testBit (7 - i) then 0x40 else 0)

private def byte (w : Wires) (byte : UInt32) : Wires := (w.bits byte).bit 0x80

/-- Read bytes. Acknowledge all but the last one. -/
private def fetch (w : Wires) (count : Nat) : Wires :=
  (List.range count).foldl (init := w) fun w i ↦
    ((List.range 8).foldl (init := w) fun w _ ↦ w.bit 0x80).bit (if i + 1 < count then 0 else 0x40)

/-- One transfer of a random kind, near the ends of the memory. -/
private def transfer (w : Wires) (kind place data : UInt32) : Wires :=
  let w := { w with second := place &&& 0x300 == 0 }
  let address := (place &&& 15) + (if place &&& 16 == 0 then 0 else 0x78) + (place &&& 0x80)
  let count := 1 + (data >>> 24).toNat % 6
  let word := fun (reads : UInt32) ↦ if w.second then [address <<< 1 ||| reads] else [0xa0, address]
  let sent := fun (w : Wires) (bytes : List UInt32) ↦ bytes.foldl byte w
  let values := (List.range count).map fun i ↦ data >>> i.toUInt32
  let read := fun (w : Wires) (count : Nat) ↦
    let w := sent w.start (word 1)
    ((if w.second then w else w.start.byte 0xa1).fetch count).stop
  match kind.toNat % 8 with
  | 0 | 1 | 2 => (sent w.start (word 0 ++ values)).stop
  | 3 | 4 => read w count
  | 5 => ((w.start.byte 0xa1).fetch count).stop
  -- Stop or start again in the middle of a byte. Neither programs the page.
  | 6 =>
    let w := (sent w.start (word 0 ++ values)).bits data count
    read (if place &&& 32 == 0 then w.stop else (sent w.start (word 0 ++ [data >>> 9])).stop) 4
  -- The wrong chip, then both wires at once.
  | _ => values.foldl (fun w v ↦ w.put (0, 0x800d, v &&& 0xe0)) (sent w.start [data &&& 0xff, 0]).stop

end Wires

/-- Whole transfers for a board with a serial EEPROM, in the format of `script`. -/
def serialScript (e : Entry) (submapper count : Nat) : ByteArray := Id.run do
  if !e.board.parts.contains .eeprom then return .empty
  let (prg, chr, work, chrRam, flags) := setups[0]!
  let .ok start := Cartridge.parse (image e.mapper submapper prg chr work chrRam flags)
    | return .empty
  let mut r : Random := ⟨(e.mapper * 64 + submapper).toUInt64⟩
  let mut w : Wires := {}
  for _ in [:count] do
    let (kind, r1) := r.next
    let (place, r2) := r1.next
    let (data, r3) := r2.next
    r := r3
    w := w.transfer kind place data
  let mut s := start
  let mut out := ByteArray.empty
  for ((kind, addr, v), i) in w.log.toList.zipIdx do
    let (answer, next) := access s kind addr v (7 * i)
    s := next
    out := word (word (word out (kind ||| (addr <<< 8))) v) (digest s answer)
  return out

/-- Scripts for every board, each after its mapper, submapper, setup and length. -/
def vectors (synthetic : List Entry) (count : Nat := 400) : ByteArray := Id.run do
  let titled := fun (out : ByteArray) (e : Entry) (submapper setup : Nat) (body : ByteArray) ↦
    word (word (word (word out e.mapper.toUInt32) submapper.toUInt32) setup.toUInt32)
      (body.size / 12).toUInt32 ++ body
  let mut out := ByteArray.empty
  for e in all ++ synthetic do
    for submapper in e.submappers do
      for setup in [:setups.length] do
        let body := script synthetic e submapper setup count
        out := titled out e submapper setup body
      let body := serialScript e submapper 60
      if !body.isEmpty then out := titled out e submapper 0 body
  return out

end Lemurs.NES.Accelerator.Boards
