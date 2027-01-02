import Lemurs.NES.Cartridge

/-!
# Boards that nobody built

The event-driven engine has to agree with the scalar one and with Lean on every board
that `Boards/Syntax.lean` can describe. Real boards combine few of its parts, so draw
small random descriptions as well. `nes-codegen` prints them for the tests and
`nes-reference` plays them. A seed names the same board in both. Nothing here
reaches an ordinary build.
-/
namespace Lemurs.NES.Accelerator.Synthetic
open Boards Boards.Syntax

private abbrev Draw := StateM UInt64

/-- SplitMix64. -/
private def word : Draw UInt64 := do
  let seed := (← get) + 0x9e3779b97f4a7c15
  set seed
  let z := (seed ^^^ (seed >>> 30)) * 0xbf58476d1ce4e5b9
  let z := (z ^^^ (z >>> 27)) * 0x94d049bb133111eb
  return z ^^^ (z >>> 31)

private def below (n : Nat) : Draw Nat := return ((← word) >>> 32).toNat % n
private def oneIn (n : Nat) : Draw Bool := return (← below n) == 0
private def choose [Inhabited α] (xs : List α) : Draw α := return xs[← below xs.length]!
private def sometimes (n : Nat) (other : α) (draw : Draw α) : Draw α := do
  if ← oneIn n then draw else return other

/-- Where an expression runs, which decides what it can refer to. -/
private inductive Place where
  | program | picture | clock | write | read | supply | fetched | presented | stored
  deriving BEq

/-- Windows and the clock see registers and wires only. -/
private def Place.still : Place → Bool
  | .program | .picture | .clock => true
  | _ => false

private def Place.onVideoBus : Place → Bool
  | .supply | .fetched | .presented | .stored => true
  | _ => false

/-- The parts of a board overlap in a few registers, which is where an order matters.
Too much overlap would put every board in lockstep. -/
private def register : Place → Draw Nat
  | .program => below 4
  | .picture => return 3 + (← below 4)
  | .clock => return 6 + (← below 4)
  | .fetched | .presented | .stored => return 3 + (← below 7)
  | _ => below 10

private def part : Draw Part :=
  choose [.a12Counter, .a12Counter, .namco163Sound, .mmc5Sound, .eeprom, .fdsSound]

/-- Any chip but the disk, which needs a drive. -/
private def chip : Draw Memory := choose [.work, .work, .prg, .chr, .chrRam, .names, .inner]

private def leaf (p : Place) : Draw Expr := do
  let register : Draw Expr := return r (← register p)
  let peek : Draw Expr := do
    return .peek (← chip) ((← choose [addr, ← register]) &&& (← choose [7, 0x7ff, 0x1fff]))
  let ask : Draw Expr := return .ask (← part) (addr &&& 7)
  let common := [register, register, register, return (← below 16)]
  let draws := match p with
    | .program | .picture | .clock => common
    | .write => common ++ [return data, return data, return addr, return .cycle, return .before, peek, ask]
    | .read => common ++ [return addr, return .cycle, return .before, return .mapped, return .openBus, peek, ask]
    | .supply => common ++ [return addr, return .mapped, return .before, peek, ask]
    | .presented => common ++ [return addr, return .before, return .cycle, peek, ask]
    | .fetched | .stored => common ++ [return addr, return data, return .before, peek, ask]
  (← below draws.length |>.map fun i ↦ draws[i]?.getD register)

/-- An operand that is no constant, because Rust checks arithmetic on two of them. -/
private def operand (p : Place) : Draw Expr := do
  match ← leaf p with
  | .const _ => return r (← register p)
  | e => return e

private def expression (p : Place) : Nat → Draw Expr
  | 0 => leaf p
  | depth + 1 => do
    let a ← operand p
    let b ← expression p depth
    match ← below 12 with
    | 0 => return a + b
    | 1 => return a ^^^ b
    | 2 => return a ||| b
    | 3 => return a &&& (← choose [1, 3, 7, 15, 0xff])
    | 4 => return a >>> (← choose [1, 2, 4, 10])
    | 5 => return a <<< (← choose [1, 3])
    | 6 => return .pick (a.bit (← below 3)) b (← expression p depth)
    | 7 => return .regAt (← register p) a 2
    | 8 => return a.is (← below 4)
    | 9 => return a.bits (← below 4) 4 - b
    | 10 => return a % b
    | _ => leaf p

/-- A decoded address, a bit of a register, or both. -/
private def condition (p : Place) : Draw Expr := do
  let bit : Draw Expr := return (r (← register p)).bit (← below 3)
  let onVideoBus : List Expr := [
    addr.bit 12, addr.bit 13, addr.lessThan 0x2000, (addr &&& 0x3ff0).is 0xfd0, (addr &&& 0xff0).is 0x20,
    (addr.bit 12).both (Expr.before.bit 12).not, (addr.bit 13).both (Expr.before.bit 13).not,
    (addr &&& 0x3c0).is 0x3c0]
  let decoded : Draw Expr := do
    if p.onVideoBus then choose onVideoBus else
    let mask : Nat ← choose [0xf000, 0xe000, 0xf003, 0xf800]
    -- A register inside a window keeps the CPU from running on a copy of it.
    let page ← if p == .read then sometimes 4 5 (below 16 |>.map (max 5))
      else sometimes 6 8 (pure 6) >>= fun page ↦ if page == 8 then return 8 + (← below 8) else return page
    return (addr &&& mask).is ((0x1000 * page) &&& mask : Nat)
  if p.still then return ← bit
  match ← below 12 with
  | 0 => if p.onVideoBus then bit else decoded
  | 1 => if p.onVideoBus then expression p 1 else return (← decoded).both (← expression p 1)
  | 2 | 3 | 4 => return (← decoded).both (← bit)
  | _ => decoded

mutual
private partial def action (p : Place) (depth : Nat) : Draw Action := do
  match ← below 16 with
  | 0 | 1 | 2 | 3 | 4 | 5 => return Action.set (← register p) (← expression p 1)
  | 6 => return Action.setAt (← register p) (← expression p 0) 2 (← expression p 1)
  | 7 =>
    if p.still then return Action.set (← register p) (← expression p 2)
    else return Action.poke (← chip) ((← operand p) &&& (0x7ff : Nat)) (← expression p 1)
  | 8 =>
    if p.still then return Action.set (← register p) 0
    else return Action.send (← part) (← expression p 0) (← expression p 0)
  | _ =>
    if depth == 0 then return Action.set (← register p) (← expression p 1)
    else
      let no ← sometimes 3 [] (actions p 2 (depth - 1))
      return Action.when (← condition p) (← actions p 2 (depth - 1)) no

private partial def actions (p : Place) (count depth : Nat) : Draw (List Action) := do
  (List.range (1 + (← below count))).mapM fun _ ↦ action p depth
end

/-- Each decoded write sets something, so a program can reach every register. -/
private def decodedWrites : Draw (List Action) := do
  (List.range (3 + (← below 4))).mapM fun _ ↦ do
    return Action.when (← condition .write) (← actions .write 2 1) []

/-- A counter that runs while a register allows it and sets another one at its end. -/
private def counter (running : Expr) : Draw (List Action) := do
  let n ← register .clock
  let mask : Nat ← choose [0x3f, 0xff, 0x7ff]
  let pin ← register .clock
  return [when running [set n (r n + 1), when ((r n &&& mask).is 0) [set pin 1]]]

/-- Banks of one chip. Most of them move with a register. -/
private def banked (p : Place) (m : Memory) : Draw Source := do
  let bank ← match ← below 4 with
    | 0 => pure ((← below 8 : Nat) : Expr)
    | 1 => expression p 2
    | _ => pure (r (← register p) &&& (0x3f : Nat))
  return .bank m bank (← sometimes 4 1 (condition p))

/-- The usual chip, or one time in `n` another one. -/
private def source (p : Place) (usual : Memory) (n : Nat) (others : List Memory) : Draw Source := do
  if !(← oneIn n) then return ← banked p usual
  let odd ← banked p (← choose others)
  match ← below 3 with
  | 0 => return odd
  | 1 => return .pick (← condition p) odd .nothing
  | _ => return .pick (← condition p) odd (← banked p usual)

def board (seed : Nat) : Board := Id.run do
  let draw : Draw Board := do
    let hook := fun (p : Place) ↦ sometimes 8 [] (actions p 2 1)
    let low ← sometimes 6 [] do
      return [⟨0x5000, 12, ← source .program .work 2 [.prg, .inner, .names]⟩]
    let work ← source .program .work 6 [.prg, .inner, .chrRam]
    let program ← (List.range 3).mapM fun i ↦
      return ⟨0x8000 + 0x2000 * i, 13, ← source .program .prg 24 [.work, .inner, .chr, .names]⟩
    let shift : Nat ← choose [10, 12, 13]
    let ppu ← (List.range (1 <<< (13 - shift))).mapM fun i ↦
      return ⟨i <<< shift, shift, ← source .picture .chr 32 [.work, .prg, .inner, .names, .chrRam]⟩
    let names ← (List.range 4).mapM fun _ ↦
      source .picture .names 24 [.work, .prg, .inner, .chr, .chrRam]
    let upper ← sometimes 8 [] ((List.range 4).mapM fun _ ↦ source .picture .names 4 [.work, .chrRam])
    let clock ← sometimes 4 [] do
      if ← oneIn 3 then actions .clock 2 1 else counter (← condition .clock)
    let scanlines ← sometimes 12 [] (counter (← condition .presented))
    let pin ← if clock.isEmpty && scanlines.isEmpty then sometimes 8 0 (condition .clock)
      else condition .clock
    let reads ← sometimes 3 [] do
      return [{ condition := ← condition .read, value := ← expression .read 1
                actions := ← sometimes 2 [] (actions .read 2 1) }]
    return {
      name := s!"synthetic {seed}", source := "Lemurs/NES/Accelerator/Synthetic.lean"
      cpu := low ++ [⟨0x6000, 13, work⟩] ++ program ++ [⟨0xe000, 13, ← banked .program .prg⟩]
      ppu, names, upper, tick := clock, irq := pin, read := reads
      power := (← actions .program 2 0) ++ (← actions .picture 2 0) ++ (← actions .clock 2 0)
      reset := ← sometimes 3 [] (actions .program 2 0)
      write := ← decodedWrites
      writesFrom := ← sometimes 6 0x4020 (choose [0, 0x2000, 0x2006, 0x4000, 0x4014])
      conflicts := ← oneIn 8
      presented := (← hook .presented) ++ scanlines
      fetched := ← hook .fetched
      stored := ← hook .stored
      supply := ← sometimes 12 [] do
        return [{ condition := ← condition .supply, value := ← expression .supply 1 }]
      parts := ← sometimes 2 [] (return [← part])
      innerBytes := 2048, soft := ← oneIn 8 }
  return (draw.run (UInt64.ofNat seed * 0x1000003)).1

/-- NES 2.0 assigns no mapper number from here up. -/
def first : Nat := 0xe00

/-! ## One board for each rule that random ones seldom need -/

/-- 32 KiB of program, and patterns in 8 KiB banks of register 0. -/
private def simple (name : String) : Board where
  name := name
  source := "Lemurs/NES/Accelerator/Synthetic.lean"
  cpu := [workRam, prg 0x8000 15 (r 9)]
  ppu := [chr 0 13 (r 0)]
  names := wiredNames
  innerBytes := 2048

private def startCounter : List Action :=
  [.send .a12Counter 0 (addr &&& 15), .send .a12Counter 1 0, .send .a12Counter 3 0]

private def directed : List Board := [
  { simple "two equal questions after another one" with
    write := [when (addr.atLeast 0xc000) [set 1 data]
      [when (addr.bit 0) [set 0 data], when (addr.bit 0) [set 2 data]]] },
  { simple "a register that only moves the upper tables" with
    upper := [page (r 3), page 1, page (r 3), page 0], write := onRom [set 3 data] },
  { simple "a bank that depends on a byte just written" with
    write := onRom [.poke .work 5 data, when ((Expr.peek .work 5).bit 0) [set 0 (data >>> 1)]] },
  { simple "a bank that depends on a part just written" with
    write := onRom [.send .namco163Sound 0 5, .send .namco163Sound 1 data,
      when ((Expr.ask .namco163Sound 1).bit 0) [set 0 (data >>> 1)]] },
  { simple "a read that starts the scanline counter" with
    read := [{ condition := (addr &&& 0xf000).is 0x5000, value := addr, actions := startCounter }]
    write := [when (addr.atLeast 0xe000) [.send .a12Counter 2 0]], parts := [.a12Counter] },
  { simple "a write to the sound chip that starts the scanline counter" with
    writesFrom := 0x4000
    write := [when (addr.is 0x4012) startCounter, when (addr.atLeast 0xe000) [.send .a12Counter 2 0]]
    parts := [.a12Counter] },
  { simple "reads that the chip counts inside the work RAM" with
    read := [{ condition := (addr >>> 13).is 3, value := .mapped, actions := [set 1 (r 1 + 1)] },
      { condition := (addr &&& 0xf000).is 0x5000, value := r 1 }] },
  { simple "a read that depends on the time" with
    read := [{ condition := ((addr &&& 0xf000).is 0x5000).both (Expr.cycle.bit 3), value := .cycle
               actions := [set 0 (r 0 + 1)] }] },
  { simple "a write through the PPU that starts a cycle counter" with
    stored := [set 1 1, set 2 0], irq := (r 3).bit 0, write := onRom [set 3 0]
    tick := [when ((r 1).bit 0) [set 2 (r 2 + 1), when ((r 2).is 0x200) [set 1 0, set 3 1]]] },
  { simple "a chip that counts the CPU's accesses to two addresses" with
    write := onRom [set 1 0]
    addressed := [when ((addr &&& 0xe007).is 0x2002) [set 0 (r 0 + 1)],
      when ((addr &&& 0xfff0).is 0x4010) [set 1 (r 1 + 1)]]
    irq := (r 1).bit 5 }]

/-- `count` random boards from a seed up, then the directed ones. At most 512 mapper
numbers are left. -/
def boards (seed count : Nat) : List Entry :=
  let random := (List.range (min count 500)).map fun i ↦ board (seed + i)
  (random ++ directed).zipIdx.map fun (board, i) ↦ { mapper := first + i, board }

/-- LEMURS_SYNTHETIC=SEED:COUNT chooses other boards than the tests do. -/
def chosen : IO (List Entry) := do
  let some text ← IO.getEnv "LEMURS_SYNTHETIC" | return boards 1 64
  match (text.splitOn ":").map String.toNat? with
  | [some seed, some count] => return boards seed count
  | _ => throw <| IO.userError s!"LEMURS_SYNTHETIC={text}, expected SEED:COUNT"

/-- Read an image for one of these boards or for a real one. Its chips have the sizes
that the header names. -/
def parse (known : List Entry) (rom : ByteArray) (startup : Option Startup := none) :
    Except String State := do
  let h ← Cartridge.header rom
  let some entry := known.find? (·.mapper == h.mapper) |
    Cartridge.parseWith .compatibility rom (startup := startup)
  let plain := ((rom.set! 6 (rom[6]! &&& 15)).set! 7 (rom[7]! &&& 15)).set! 8 0
  let s ← Cartridge.parseWith .compatibility plain (startup := startup)
  return State.powerOn { s with
    board := entry.board, inner := ⟨Array.replicate entry.board.innerBytes 0⟩ }

end Lemurs.NES.Accelerator.Synthetic
