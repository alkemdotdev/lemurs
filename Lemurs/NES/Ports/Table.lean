/-!
# Devices described by a table

Most controllers are shift registers or a few switches behind the OUT pins. A
table says which button answers on which data line. `Accelerator/Ports.lean`
prints the same tables for the Rust engines.
-/
namespace Lemurs.NES.Ports

/-- A button behind a gate. It counts while the chosen OUT pins have `level`. -/
structure Term where
  button : Nat
  mask : UInt8 := 0
  level : UInt8 := 0
  deriving BEq

/-- One bit as the CPU reads it: 1 if any of these buttons is held, or the opposite. -/
structure Source where
  terms : List Term := []
  inverted : Bool := false
  deriving BEq

def low : Source := {}
def high : Source := { inverted := true }
def button (k : Nat) : Source := { terms := [{ button := k }] }
/-- Consecutive buttons, one for each read. -/
def buttons (first count : Nat) : List Source := (List.range count).map fun i ↦ button (first + i)

def Source.value (s : Source) (held : UInt32) (pins : UInt8) : Bool :=
  (s.terms.any fun t ↦ pins &&& t.mask == t.level && (held >>> t.button.toUInt32) &&& 1 != 0) != s.inverted

/-- Which register reads a wire. `own` belongs to the socket: a plug that fits
several sockets answers on a different register in each. -/
inductive At | own | first | second
  deriving BEq

structure Wire where
  port : At := .own
  /-- D0 to D4. An own D0 becomes D1 in the expansion sockets. -/
  line : Nat := 0
  /-- One bit for each read after the strobe. -/
  bits : List Source := []
  /-- Every later read. -/
  rest : Source := high
  /-- A latched wire shows the buttons that were held when OUT0 fell. Any other
  wire follows the buttons and the OUT pins at all times. -/
  latched : Bool := true

structure Table where
  /-- Names of the input bits from bit 0. -/
  names : List String
  wires : List Wire

/-- A device that a table describes. -/
structure Buttons where
  table : Table
  held : UInt32 := 0
  latched : UInt32 := 0
  /-- The OUT pins when OUT0 was last high. -/
  row : UInt8 := 0
  /-- Reads of $4016 and $4017 since the strobe. -/
  reads : Nat × Nat := (0, 0)

/-- The register that a wire answers on in this socket: 0 for $4016. -/
def At.port (socket : Nat) : At → Nat
  | .own => socket &&& 1
  | .first => 0
  | .second => 1

def Buttons.lines (b : Buttons) (socket port : Nat) (pins : UInt8) : UInt8 :=
  b.table.wires.foldl (init := 0) fun sum w ↦
    if w.port.port socket != port then sum else
    let strobe := pins &&& 1 != 0
    let count := if strobe then 0 else if port == 0 then b.reads.1 else b.reads.2
    let source := w.bits.getD count w.rest
    let live := !w.latched || strobe
    let value := source.value (if live then b.held else b.latched) (if live then pins else b.row)
    let line := if w.port == .own && socket ≥ 2 then w.line + 1 else w.line
    if value then sum ||| (1 <<< line.toUInt8) else sum

/-- The OUT pins change. -/
def Buttons.drive (b : Buttons) (old new : UInt8) : Buttons :=
  if old &&& 1 == 0 then b
  else if new &&& 1 == 0 then { b with latched := b.held, row := old, reads := (0, 0) }
  else b

/-- A read of one port ends. -/
def Buttons.clock (b : Buttons) (port : Nat) (pins : UInt8) : Buttons :=
  if pins &&& 1 != 0 then b
  else if port == 0 then { b with reads := (b.reads.1 + 1, b.reads.2) }
  else { b with reads := (b.reads.1, b.reads.2 + 1) }

/-! ## Controllers that send one report -/

private def padNames : List String := ["A", "B", "Select", "Start", "Up", "Down", "Left", "Right"]
private def numbered (prefixes : List String) (names : List String) : List String :=
  prefixes.flatMap fun p ↦ names.map (p ++ " " ++ ·)

/-- https://www.nesdev.org/wiki/Standard_controller -/
def pad : Table := ⟨padNames, [{ bits := buttons 0 8 }]⟩

/-- The second pad of a Famicom has a microphone instead of Select and Start.
It answers on $4016 and ignores the strobe. -/
def famicomPad : Table :=
  ⟨padNames ++ ["Microphone"],
    [{ bits := buttons 0 8 }, { port := .first, line := 2, rest := button 8, latched := false }]⟩

/-- https://www.nesdev.org/wiki/SNES_controller -/
def snesPad : Table :=
  ⟨["B", "Y", "Select", "Start", "Up", "Down", "Left", "Right", "A", "X", "L", "R"],
    [{ bits := buttons 0 12 ++ .replicate 4 low }]⟩

/-- https://www.nesdev.org/wiki/Virtual_Boy_controller -/
def virtualBoyPad : Table :=
  ⟨["Right pad Down", "Right pad Left", "Select", "Start", "Up", "Down", "Left", "Right",
      "Right pad Right", "Right pad Up", "L", "R", "B", "A", "Low battery"],
    [{ bits := buttons 0 14 ++ [high, button 14] }]⟩

/-- https://www.nesdev.org/wiki/Famicom_Network_Controller -/
def networkPad : Table :=
  ⟨padNames ++ ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "#", ".", "C", "End"],
    [{ bits := buttons 0 22 ++ [low, button 22] }]⟩

private def tvNetNames : List String :=
  ["Tone", "End", "F3", "F1", "F2", "F4", "F5", "1", "4", "7", "2", "3", "5", "6", "*", "Left",
    "Run", "Right", "8", "9", "0", "."]
private def tvNetBits : List Source :=
  buttons 0 3 ++ [high] ++ buttons 3 7 ++ [high] ++ buttons 10 12

/-- https://www.nesdev.org/wiki/TV-NET_controller -/
def tvNet : Table := ⟨tvNetNames, [{ bits := tvNetBits }]⟩

/-- https://www.nesdev.org/wiki/TV-NET_Rank_2_controller -/
def tvNetRank2 : Table :=
  ⟨tvNetNames ++ ["Input", "Up", "Down", "Character", "Function", "F6", "F7", "F8"],
    [{ bits := tvNetBits ++ buttons 22 8 }]⟩

/-- A number with its high bit first and every bit inverted. -/
private def inverted (first count : Nat) : List Source :=
  (buttons first count).reverse.map fun s ↦ { s with inverted := true }

private def bitNames (name : String) (count : Nat) : List String :=
  (List.range count).map fun i ↦ s!"{name} {1 <<< i}"

/-- The two axes are signed 4-bit counts. Only the Famicom version, whose ID
bits are 0 and 1, was sold. https://www.nesdev.org/wiki/Hori_Track -/
def horiTrack : Table :=
  ⟨padNames ++ bitNames "Axis 1," 4 ++ bitNames "Axis 2," 4 ++ ["Rotation L", "Speed Lo"],
    [{ bits := buttons 0 8 ++ inverted 8 4 ++ inverted 12 4 ++ buttons 16 2 ++ [low, high] ++
        .replicate 4 low }]⟩

/-- https://www.nesdev.org/wiki/Coconuts_Pachinko -/
def pachinko : Table :=
  ⟨padNames ++ bitNames "Dial" 7, [{ port := .first, line := 1, bits := buttons 0 8 ++ [high] ++ inverted 8 7 }]⟩

private def order (numbers : List Nat) : List Source := numbers.map fun n ↦ button (n - 1)
private def numbers (count : Nat) : List String := (List.range count).map fun i ↦ toString (i + 1)

/-- https://www.nesdev.org/wiki/Power_Pad -/
def powerPad : Table :=
  ⟨numbers 12, [{ line := 3, bits := order [2, 1, 5, 9, 6, 10, 11, 7] },
    { line := 4, bits := order [4, 3, 12, 8] }]⟩

/-- https://www.nesdev.org/wiki/Top_Rider_Bike -/
def topRider : Table :=
  ⟨["Turbo throttle", "Fast throttle", "Slow throttle", "Start", "Select", "Tilt right",
      "Tilt left", "Steer right", "Steer left", "Brake", "High gear", "Wheelie"],
    [{ port := .second, line := 3, bits := button 0 :: .replicate 3 low ++ buttons 1 4 },
      { port := .second, line := 4, bits := high :: buttons 5 7 }]⟩

/-- The third read detects the device. The page does not say what follows, so
it repeats. https://www.nesdev.org/wiki/Partytap -/
def partyTap : Table :=
  ⟨numbers 6, [{ port := .second, line := 2, bits := order [1, 4], rest := high },
    { port := .second, line := 3, bits := order [2, 5], rest := low },
    { port := .second, line := 4, bits := order [3, 6], rest := high }]⟩

/-- Two pads and a signature on one register. -/
private def hub (port : At) (line first signature : Nat) : Wire :=
  { port, line, bits := buttons first 8 ++ buttons (first + 16) 8 ++
      (List.range 8).map fun i ↦ if 16 + i == signature then high else low }

private def fourPads : List String := numbered (numbers 4) padNames

/-- It fills both ports of the NES. https://www.nesdev.org/wiki/Four_player_adapters -/
def fourScore : Table := ⟨fourPads, [hub .first 0 0 19, hub .second 0 8 18]⟩

/-- The Hori 4 Players Adapter for the Famicom. -/
def horiHub : Table := ⟨fourPads, [hub .first 1 0 18, hub .second 1 8 19]⟩

/-- https://www.nesdev.org/wiki/Port_test_controller -/
def portTest : Table :=
  let pairs := fun (a b : Source) (n : Nat) ↦ (List.replicate n [a, b]).flatten
  ⟨numbered (numbers 2) padNames,
    [{ port := .first, bits := buttons 0 8 }, { port := .second, bits := buttons 8 8 },
      { port := .first, line := 4, bits := pairs high low 4 },
      { port := .first, line := 3, bits := pairs high low 3 },
      { port := .second, line := 4, bits := pairs low high 4, rest := low },
      { port := .second, line := 3, bits := pairs low high 3, rest := low }]⟩

/-- Two knobs with 8 bits each. The page infers this device from a prototype of
Arkanoid II. https://www.nesdev.org/wiki/Arkanoid_II_prototype_controller -/
def paddlePrototype : Table :=
  ⟨bitNames "Knob 1," 8 ++ bitNames "Knob 2," 8 ++ ["Fire 1", "Fire 2"],
    [{ port := .first, line := 1, bits := inverted 0 8 },
      { port := .second, line := 1, bits := inverted 8 8 },
      { port := .second, line := 3, rest := button 16, latched := false },
      { port := .second, line := 4, rest := button 17, latched := false }]⟩

/-- OUT1 and OUT2 choose the row that the strobe loads. Row 0 is both letter rows.
https://www.nesdev.org/wiki/Jissen_Mahjong_controller -/
def mahjong : Table :=
  let letters := (List.range 8).map fun i ↦
    -- H to A, then N to I behind two empty places.
    let upper := if i < 2 then [] else [0, 2].map fun row ↦ ({ button := 15 - i, mask := 6, level := row } : Term)
    let lower := [0, 4].map fun row ↦ ({ button := 7 - i, mask := 6, level := row } : Term)
    let keys := if i == 0 then [] else [{ button := 21 - i, mask := 6, level := 6 }]
    { terms := lower ++ upper ++ keys : Source }
  ⟨["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N",
      "Select", "Start", "Kan", "Pon", "Chii", "Riichi", "Ron"],
    [{ port := .second, line := 1, bits := letters }]⟩

/-! ## Switches behind the OUT pins -/

private def live (line : Nat) (rest : Source) : Wire := { port := .second, line, rest, latched := false }

/-- A pin at 0 selects a row. A pressed button in any selected row reads 0. Also
the Tap-tap Mat. https://www.nesdev.org/wiki/Power_Pad#Family_Trainer_Mat -/
def familyTrainer : Table :=
  let column := fun (n : Nat) ↦ ({ inverted := true, terms :=
    [{ button := n - 1, mask := 4 }, { button := n + 3, mask := 2 }, { button := n + 7, mask := 1 }] } : Source)
  ⟨numbers 12, [live 1 (column 4), live 2 (column 3), live 3 (column 2), live 4 (column 1)]⟩

/-- https://www.nesdev.org/wiki/Konami_Hyper_Shot -/
def konamiHyperShot : Table :=
  let gated := fun (k : Nat) (mask : UInt8) ↦ ({ terms := [{ button := k, mask }] } : Source)
  ⟨["1 Run", "1 Jump", "2 Run", "2 Jump"],
    [live 1 (gated 0 2), live 2 (gated 1 2), live 3 (gated 2 4), live 4 (gated 3 4)]⟩

/-- The page does not say which level is a punch. The table in the game's own code
only accepts a single 0 among ones.
https://www.nesdev.org/wiki/Exciting_Boxing_Punching_Bag -/
def excitingBoxing : Table :=
  let pair := fun (k : Nat) ↦
    ({ inverted := true, terms :=
      [{ button := k, mask := 2, level := 0 }, { button := k + 1, mask := 2, level := 2 }] } : Source)
  ⟨["Left hook", "Left jab", "Move right", "Body", "Move left", "Right jab", "Right hook", "Straight"],
    [live 1 (pair 0), live 2 (pair 2), live 3 (pair 4), live 4 (pair 6)]⟩

/-! ## The serial half of a light gun -/

/-- The pad inside the Bandai Hyper Shot, whose A button does nothing.
https://www.nesdev.org/wiki/Bandai_Hyper_Shot -/
def hyperShotPad : Table := ⟨padNames, [{ port := .first, line := 1, bits := low :: buttons 1 7 }]⟩

/-- The report of the Vs. Zapper. `Gun` adds the light on the seventh read.
https://www.nesdev.org/wiki/Zapper -/
def vsZapper : Table :=
  ⟨["Trigger"], [{ port := .first, bits := .replicate 4 low ++ [high, low, low, button 0] }]⟩

end Lemurs.NES.Ports
