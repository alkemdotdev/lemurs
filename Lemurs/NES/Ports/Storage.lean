/-!
# Devices that keep or send data
-/
namespace Lemurs.NES.Ports

/-- OUT0 is the data, a low OUT1 returns to address 0 and OUT2 is the clock. The
rising clock stores a bit and the falling clock moves to the next one.
https://www.nesdev.org/wiki/Turbo_File -/
structure TurboFile where
  /-- 8 KiB, the lowest bit of each byte first. -/
  bytes : ByteArray := ⟨.replicate 8192 0⟩
  /-- The current bit. -/
  position : UInt16 := 0

namespace TurboFile

def drive (f : TurboFile) (old new : UInt8) : TurboFile :=
  if new &&& 2 == 0 then { f with position := 0 }
  else if old &&& 4 == 0 && new &&& 4 != 0 then
    let place := (f.position >>> 3).toNat
    let mask : UInt8 := 1 <<< (f.position &&& 7).toUInt8
    let byte := f.bytes[place]!
    let byte := if new &&& 1 != 0 then byte ||| mask else byte &&& ~~~mask
    { f with bytes := f.bytes.set! place byte }
  else if old &&& 4 != 0 && new &&& 4 == 0 then { f with position := f.position + 1 }
  else f

def lines (f : TurboFile) (port : Nat) : UInt8 :=
  let bit := (f.bytes[(f.position >>> 3).toNat]! >>> (f.position &&& 7).toUInt8) &&& 1
  if port == 1 && bit != 0 then 4 else 0

end TurboFile

/-- Two serial EEPROMs with 128 words each. Every read of $4017 flips their data
input and, while OUT0 is high, selects the other chip. OUT0 is their clock. A
command is an address and an operation, eight bits each.

https://www.nesdev.org/wiki/Battle_Box names the wires. The operations and the
order of the bits come from https://problemkaputt.de/everynes.htm#storagebattlebox
Our chips are never busy. -/
structure BattleBox where
  /-- Byte `4 * word + 2 * half + chip`. -/
  bytes : ByteArray := ⟨.replicate 512 0xff⟩
  /-- The selected chip, 0 or 1. -/
  chip : Nat := 0
  data : Bool := false
  /-- The last bits since the chip was selected, and how many there were. -/
  bits : UInt32 := 0
  count : Nat := 0
  word : Nat := 0
  operation : Nat := 0
  writable : Bool := false
  output : Bool := true

namespace BattleBox

private def place (b : BattleBox) (half : Nat) : Nat := 4 * b.word + 2 * half + b.chip

private def store (b : BattleBox) (half : Nat) : BattleBox :=
  if b.operation == 6 && b.writable then { b with bytes := b.bytes.set! (b.place half) b.bits.toUInt8 }
  else b

private def start (b : BattleBox) : BattleBox :=
  let b := { b with operation := ((b.bits >>> 4) &&& 15).toNat }
  match b.operation with
  | 9 => { b with writable := true }
  | 13 => { b with writable := false }
  | 3 => if !b.writable then b else
    { b with bytes := (List.range 256).foldl (fun m i ↦ m.set! (2 * i + b.chip) 0xff) b.bytes }
  | _ => b

/-- The chips take a bit when the clock rises and show one when it falls. -/
def drive (b : BattleBox) (old new : UInt8) : BattleBox :=
  if old &&& 1 == 0 && new &&& 1 != 0 then
    let b := { b with bits := (b.bits <<< 1) ||| (if b.data then 1 else 0), count := min 48 (b.count + 1) }
    match b.count with
    | 8 => { b with word := ((b.bits >>> 1) &&& 127).toNat }
    | 16 => b.start
    | 24 => b.store 0
    | 32 => b.store 1
    | _ => b
  else if old &&& 1 != 0 && new &&& 1 == 0 then
    let shown := b.count - 16
    let output := b.operation != 8 || b.count < 16 || shown ≥ 16 ||
      (b.bytes[b.place (shown / 8)]! >>> (7 - shown % 8).toUInt8) &&& 1 != 0
    { b with output }
  else b

def clock (b : BattleBox) (port : Nat) (pins : UInt8) : BattleBox :=
  if port == 0 then b else
  let b := { b with data := !b.data }
  if pins &&& 1 == 0 then b
  else { b with chip := 1 - b.chip, count := 0, operation := 0 }

/-- D3 is the opposite of the output. Ready chips answer 1. -/
def lines (b : BattleBox) (port : Nat) : UInt8 :=
  if port == 0 then 0 else (if b.output then 0 else 8) ||| if b.data then 16 else 0

end BattleBox

/-- Twenty characters at 1,200 baud: a start bit, eight bits from the lowest and a
stop bit. A 1 on D2 is a 0 in the character.
https://www.nesdev.org/wiki/Barcode_Battler -/
structure Barcode where
  text : ByteArray := .empty
  start : Nat := 0

namespace Barcode

/-- NTSC CPU cycles per second. -/
def cpuRate : Nat := 1789773

def lines (b : Barcode) (port now : Nat) : UInt8 :=
  let bit := (now - b.start) * 1200 / cpuRate
  if port == 0 || bit ≥ 10 * b.text.size then 0 else
  let byte := b.text[bit / 10]!
  match bit % 10 with
  | 0 => 4
  | 9 => 0
  | i => if (byte >>> (i - 1).toUInt8) &&& 1 == 0 then 4 else 0

end Barcode
end Lemurs.NES.Ports
