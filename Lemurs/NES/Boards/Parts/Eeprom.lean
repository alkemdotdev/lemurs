/-!
# Serial EEPROMs

Xicor's X24C01 holds 128 bytes and the X24C02 holds 256 bytes. Both talk over
two wires. The board drives the clock SCL. Either side can pull the data line
SDA low, and it is high while nobody does. Data moves while SCL is low. A change
of SDA while SCL is high starts or stops a transfer.

The X24C02 first expects its device address `1010000` and then a word address.
The X24C01 has no device address. Its word address takes that place, followed by
the same read bit. Both send the highest bit of a byte first.

* X24C01: https://ksp-electronics.com/media/188648/x24c01.pdf
* X24C02: http://tautec-electronics.de/Datenblaetter/Schaltkreise/X24C02.pdf
* Boards: https://www.nesdev.org/wiki/INES_Mapper_157

## Ports

| Port | `send` | `ask` |
| --- | --- | --- |
| 0 | Bits 0 and 1 choose the first chip, bits 2 and 3 the second one. 0 is none, 1 an X24C01 and 2 an X24C02. Both come erased. | SDA |
| 1 | The levels that the board puts on the wires. Bit 0 is SDA, bit 1 the clock of the first chip and bit 2 the clock of the second one. Send a 1 on SDA to let go of it. | SDA |

## Choices

The data sheets leave three points open.

* They bound the time to program a page only from above, by 10 ms. This model
  needs no time, so a chip acknowledges as soon as it is asked again.
* A stop in the middle of a byte cancels the whole page.
* After a write the address counter stays in its page, as it does between two
  bytes of a page.
-/
namespace Lemurs.NES.Boards
namespace Eeprom

/-- What the chip does with the current byte. -/
inductive Phase where
  | standby
  /-- Compare the device address, X24C02 only. -/
  | device
  | word | write | read
  deriving BEq, Repr, Inhabited

structure Chip where
  /-- 128 bytes for an X24C01, 256 bytes for an X24C02, none for an empty socket. -/
  memory : ByteArray := .empty
  /-- The levels that the chip saw last. An idle bus is high. -/
  scl : Bool := true
  sda : Bool := true
  /-- The chip pulls SDA low. -/
  pulls : Bool := false
  phase : Phase := .standby
  /-- Times that SCL rose in this byte. The ninth one belongs to the acknowledge. -/
  clocks : Nat := 0
  shift : UInt8 := 0
  address : Nat := 0
  /-- Bytes of one page that wait for the stop condition. -/
  page : Array (Option UInt8) := .replicate 4 none
  deriving Inhabited

namespace Chip

/-- An erased chip of one of the two types. -/
def make (type : UInt32) : Chip :=
  let size := match type.toNat with | 1 => 128 | 2 => 256 | _ => 0
  { memory := ⟨.replicate size 0xff⟩ }

private def start (c : Chip) : Chip :=
  { c with phase := if c.memory.size == 256 then .device else .word
           clocks := 0, pulls := false, page := .replicate 4 none }

/-- Program the page if the last byte was acknowledged. The clock that carries the
stop condition is the first one after that. -/
private def stop (c : Chip) : Chip :=
  let first := c.address / 4 * 4
  let memory := if c.clocks != 1 then c.memory else
    (List.range 4).foldl (init := c.memory) fun m i ↦
      match c.page[i]! with | some v => m.set! (first + i) v | none => m
  { c with memory, phase := .standby, clocks := 0, pulls := false, page := .replicate 4 none }

/-- SCL rises. The receiver samples SDA. -/
private def rise (c : Chip) (sda : Bool) : Chip :=
  let clocks := c.clocks + 1
  match c.phase with
  | .standby => c
  -- Without an acknowledge the chip stops sending.
  | .read => { c with clocks, phase := if clocks == 9 && sda then .standby else .read }
  | _ => if clocks == 9 then { c with clocks } else
    { c with clocks, shift := c.shift <<< 1 ||| if sda then 1 else 0 }

/-- Acknowledge the eight bits that arrived and decide what the next ones mean. -/
private def receive (c : Chip) : Chip :=
  let n := c.shift.toNat
  let next := if n % 2 == 1 then .read else .write
  match c.phase with
  | .device =>
    if n / 2 != 0x50 then { c with phase := .standby }
    else { c with pulls := true, phase := if next == .read then .read else .word }
  | .word =>
    if c.memory.size == 256 then { c with pulls := true, address := n, phase := .write }
    else { c with pulls := true, address := n / 2, phase := next }
  | _ =>
    let low := c.address % 4
    { c with pulls := true, page := c.page.set! low (some c.shift)
             address := c.address - low + (low + 1) % 4 }

/-- SCL falls. The transmitter changes SDA. -/
private def fall (c : Chip) : Chip :=
  match c.phase, c.clocks with
  | .standby, _ | _, 0 => c
  -- Let go of SDA, so that the board can acknowledge.
  | .read, 8 => { c with pulls := false, address := (c.address + 1) % c.memory.size }
  | .read, 9 =>
    let shift := c.memory[c.address]!
    { c with shift, clocks := 0, pulls := shift < 0x80 }
  | .read, _ => let shift := c.shift <<< 1; { c with shift, pulls := shift < 0x80 }
  | _, 8 => c.receive
  | _, 9 => { c with clocks := 0, pulls := false }
  | _, _ => c

/-- Show the chip the levels on both wires. -/
def see (c : Chip) (scl sda : Bool) : Chip :=
  if c.memory.isEmpty then c else
  let now := { c with scl, sda }
  match c.scl, scl with
  | true, true => if c.sda == sda then now else if sda then now.stop else now.start
  | false, true => now.rise sda
  | true, false => now.fall
  | false, false => now

end Chip
end Eeprom

/-- Up to two chips that share SDA and have a clock each. -/
structure Eeprom where
  first : Eeprom.Chip := {}
  second : Eeprom.Chip := {}
  /-- The level that the board puts on SDA. -/
  sda : Bool := true
  deriving Inhabited

namespace Eeprom

/-- The level on SDA, high unless somebody pulls it low. -/
def line (c : Eeprom) : Bool := c.sda && !c.first.pulls && !c.second.pulls

def send (c : Eeprom) (port value : UInt32) : Eeprom :=
  match port.toNat with
  | 0 => { first := .make (value &&& 3), second := .make (value >>> 2 &&& 3) }
  | 1 =>
    let c := { c with sda := value &&& 1 != 0 }
    let sda := c.line
    { c with first := c.first.see (value &&& 2 != 0) sda
             second := c.second.see (value &&& 4 != 0) sda }
  | _ => c

def ask (c : Eeprom) (_port : UInt32) : UInt32 := if c.line then 1 else 0

/-- Nothing here counts time. -/
def tick (c : Eeprom) : Eeprom := c

end Eeprom
end Lemurs.NES.Boards
