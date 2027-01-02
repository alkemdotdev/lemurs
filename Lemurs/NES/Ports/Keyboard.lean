/-!
# Keyboards

Both circuits scan a matrix. We leave out the ghosts of three held keys, the time
that the wires need to settle and the tape recorder, whose input rests at 0.
-/
namespace Lemurs.NES.Ports

/-- OUT0 resets the row, a falling OUT1 selects the next one, OUT1 selects the
column and OUT2 powers the matrix. https://www.nesdev.org/wiki/Family_BASIC_Keyboard -/
structure Keyboard where
  /-- Bit `8 * row + 4 * column + line - 1`. -/
  held : Nat := 0
  row : Nat := 0

namespace Keyboard

/-- The tenth row has no keys. The row after it is the first. -/
def rows : Nat := 10

def drive (k : Keyboard) (old new : UInt8) : Keyboard :=
  if new &&& 1 != 0 then { k with row := 0 }
  else if old &&& 3 == 2 && new &&& 2 == 0 then { k with row := (k.row + 1) % rows }
  else k

/-- A held key reads 0. -/
def lines (k : Keyboard) (port : Nat) (pins : UInt8) : UInt8 :=
  if port == 0 || pins &&& 4 == 0 then 0 else
  let column := if pins &&& 2 == 0 then 0 else 4
  let keys := (k.held >>> (8 * k.row + column)).toUInt8 &&& 15
  (keys ^^^ 15) <<< 1

/-- The page lists each half of a row from line 4 down to line 1. -/
private def names (rows : List (List String)) : List String :=
  rows.flatMap fun row ↦ (row.take 4).reverse ++ (row.drop 4).reverse

/-- The keys of the Family BASIC keyboard from bit 0. -/
def basicKeys : List String := names [
  ["]", "[", "Return", "F8", "Stop", "Yen", "Right Shift", "Kana"],
  [";", ":", "@", "F7", "^", "-", "/", "_"],
  ["K", "L", "O", "F6", "0", "P", ",", "."],
  ["J", "U", "I", "F5", "8", "9", "N", "M"],
  ["H", "G", "Y", "F4", "6", "7", "V", "B"],
  ["D", "R", "T", "F3", "4", "5", "C", "F"],
  ["A", "S", "W", "F2", "3", "E", "Z", "X"],
  ["Ctr", "Q", "Esc", "F1", "2", "1", "Grph", "Left Shift"],
  ["Left", "Right", "Up", "Clr Home", "Ins", "Del", "Space", "Down"]]

/-- The keys of the Subor keyboard from bit 0. It uses the same circuit. NESdev
has no page for its matrix. This is the "32-in-1 Study and Game" table in
https://problemkaputt.de/everynes.htm#controllerstypewriterkeyboards, which
lists Esc twice. -/
def suborKeys : List String := [
  "4", "G", "F", "C", "F2", "E", "5", "V",
  "2", "D", "S", "End", "F1", "W", "3", "X",
  "Insert", "Backspace", "Page Down", "Right", "F8", "Page Up", "Esc 2", "Home",
  "9", "I", "L", ",", "F5", "O", "0", ".",
  "]", "Return", "Up", "Left", "F7", "[", "\\", "Down",
  "Q", "Caps Lock", "Z", "Pause", "Esc", "A", "1", "Ctrl",
  "7", "Y", "K", "M", "F4", "U", "8", "J",
  "-", ";", "'", "/", "F6", "P", "=", "Shift",
  "T", "H", "N", "Space", "F3", "R", "6", "B"]

end Keyboard

/-- OUT1 selects the first row, a falling OUT0 the next one. Each read shows the
other half of the row. https://www.nesdev.org/wiki/Doremikko_Keyboard
The page leaves the edge open. The game writes 2, 1, 0, 1 and expects the second
row after the 0, which needs the falling edge. -/
structure Piano where
  /-- Key `n` is bit `n - 1`. -/
  held : Nat := 0
  row : Nat := 0
  second : Bool := false

namespace Piano

def drive (k : Piano) (old new : UInt8) : Piano :=
  if new &&& 2 != 0 then { k with row := 0, second := false }
  else if old &&& 1 != 0 && new &&& 1 == 0 then { k with row := min 7 (k.row + 1), second := false }
  else k

def clock (k : Piano) (port : Nat) : Piano :=
  if port == 1 then { k with second := !k.second } else k

/-- Row 0 has keys 1 and 2. Every other row has four keys and then two. -/
def lines (k : Piano) (port : Nat) : UInt8 :=
  if port == 0 then 0
  else if k.second then ((k.held >>> (6 * k.row)).toUInt8 &&& 3) <<< 1
  else if k.row == 0 then 0
  else ((k.held >>> (6 * k.row - 4)).toUInt8 &&& 15) <<< 1

end Piano
end Lemurs.NES.Ports
