/-!
# PIC16C54

A small computer on one chip from Microchip. It holds its own program of 512 words
of 12 bits, 25 bytes of RAM, a timer and 12 pins. An instruction takes four clocks.
A jump, or a test that skips, takes eight.

* Data sheet DS30453E: http://ww1.microchip.com/downloads/en/DeviceDoc/30453E.pdf
* On a cartridge: https://www.nesdev.org/wiki/NES_2.0_Mapper_355

## Ports

| Port | `send` | `ask` |
| --- | --- | --- |
| 0 | One clock at OSC1, with the levels on the pins. Bits 0 to 3 are RA0 to RA3, bits 4 to 11 are RB0 to RB7. | The levels that the chip drives. A pin that it leaves alone reads as 1. |

## Time

Section 3.1 splits an instruction into the clocks Q1 to Q4. The chip reads its pins at the
start of Q2 and moves them after Q4. So this model keeps the levels of the second clock
and runs the whole instruction on the fourth one.

## Choices

* W, the RAM and the output latches are unknown at power-on. Here they are 0.
* The chip starts with the first clock. A real one waits for about 18 ms.
* The watchdog is off. A fuse turns it on, and an image does not record the fuses.
  No program on a known cartridge resets it.
* Nothing is connected to T0CKI, so the timer rests while it counts that pin.
* A word that is no instruction does nothing.
-/
namespace Lemurs.NES.Boards

structure PIC16C54 where
  /-- 512 words, or none for an erased chip, which holds $FFF everywhere. -/
  program : Array UInt16 := #[]
  w : UInt8 := 0
  /-- The registers by their number. 1 is TMR0, 3 STATUS and 4 FSR. 5 and 6 are the output
  latches of both ports, and the RAM begins at 7. INDF and PCL have no byte of their own. -/
  files : Array UInt8 := (Array.replicate 32 0).set! 3 0x18
  /-- Nine bits. The last word comes first after a reset. -/
  pc : UInt16 := 0x1ff
  stack1 : UInt16 := 0x1ff
  stack2 : UInt16 := 0x1ff
  option : UInt8 := 0x3f
  /-- A 1 turns a pin into an input. -/
  trisA : UInt8 := 0xf
  trisB : UInt8 := 0xff
  prescaler : UInt8 := 0
  /-- Instructions until the timer counts again after a write. -/
  timerRests : UInt8 := 0
  /-- Clocks of the current instruction that have passed. -/
  quarter : UInt8 := 0
  /-- The pins at the start of Q2. -/
  seen : UInt32 := 0
  /-- The next instruction was fetched from the wrong place, so it does not run. -/
  flush : Bool := false
  asleep : Bool := false
  deriving Inhabited, BEq

namespace PIC16C54

/-- Read the program from little-endian words, as in the extra ROM of an image. -/
def withProgram (rom : ByteArray) : PIC16C54 :=
  let byte := fun i ↦ (if h : i < rom.size then rom[i] else 0xff).toUInt16
  { program := (Array.range 512).map fun i ↦ (byte (2 * i) ||| byte (2 * i + 1) <<< 8) &&& 0xfff }

/-! ## Registers -/

/-- FSR names the register behind INDF. -/
@[inline] private def resolve (c : PIC16C54) (f : Nat) : Nat :=
  if f == 0 then (c.files[4]! &&& 0x1f).toNat else f

/-- A read of a port sees the pins, also those that the chip drives. -/
private def read (c : PIC16C54) (f : Nat) : UInt8 :=
  let file := c.files[f]!
  let pins := fun (tris seen : UInt8) ↦ ((file &&& ~~~tris) ||| (seen &&& tris) : UInt8)
  match f with
  | 0 => 0
  | 2 => c.pc.toUInt8
  | 4 => file ||| 0xe0
  | 5 => (pins c.trisA c.seen.toUInt8).land 0xf
  | 6 => pins c.trisB (c.seen >>> 4).toUInt8
  | _ => file

/-- A write to PCL is a jump into the lower half. -/
private def jump (c : PIC16C54) (to : UInt16) : PIC16C54 := { c with pc := to, flush := true }

private def write (c : PIC16C54) (f : Nat) (v : UInt8) : PIC16C54 :=
  match f with
  | 0 => c
  | 1 =>
    { c with files := c.files.set! 1 v, timerRests := 3
             prescaler := if c.option &&& 8 == 0 then 0 else c.prescaler }
  | 2 => c.jump v.toUInt16
  -- TO and PD cannot be written.
  | 3 => { c with files := c.files.set! 3 (v.land 0xe7 ||| c.files[3]!.land 0x18) }
  | _ => { c with files := c.files.set! f v }

/-! ## Instructions -/

/-- A result, the flags that it sets and their values. Bit 0 is C, 1 DC and 2 Z. -/
private structure Result where
  value : UInt8
  sets : UInt8 := 0
  flags : UInt8 := 0

@[inline] private def bit (n : UInt8) (set : Bool) : UInt8 := if set then n else 0

private def plain (value : UInt8) : Result := { value }
/-- Most results only show in Z. -/
private def tested (value : UInt8) : Result := { value, sets := 4, flags := bit 4 (value == 0) }

/-- What the 14 instructions on a register make of it. `code` is bits 6 to 9. -/
private def compute (code : Nat) (x w : UInt8) (carry : UInt8) : Result :=
  let sum := fun (value : UInt8) (digit whole : Bool) ↦
    ({ value, sets := 7, flags := bit 4 (value == 0) ||| bit 2 digit ||| bit 1 whole } : Result)
  match code with
  | 2 => sum (x - w) ((x &&& 15) >= (w &&& 15)) (x >= w)             -- SUBWF
  | 3 => tested (x - 1)                                              -- DECF
  | 4 => tested (x ||| w)                                            -- IORWF
  | 5 => tested (x &&& w)                                            -- ANDWF
  | 6 => tested (x ^^^ w)                                            -- XORWF
  | 7 => sum (x + w) ((x &&& 15) + (w &&& 15) > 15) (x + w < x)      -- ADDWF
  | 8 => tested x                                                    -- MOVF
  | 9 => tested (~~~x)                                               -- COMF
  | 10 => tested (x + 1)                                             -- INCF
  | 11 => plain (x - 1)                                              -- DECFSZ
  | 12 => { value := x >>> 1 ||| carry <<< 7, sets := 1, flags := x &&& 1 }   -- RRF
  | 13 => { value := x <<< 1 ||| carry, sets := 1, flags := x >>> 7 }         -- RLF
  | 14 => plain (x >>> 4 ||| x <<< 4)                                -- SWAPF
  | _ => plain (x + 1)                                               -- INCFSZ

/-- Store a result in register `f`, or in W. The flags of the same instruction win over
a write to STATUS, which then reaches only the upper bits. -/
private def store (c : PIC16C54) (f : Option Nat) (r : Result) : PIC16C54 :=
  let old := c.files[3]!
  let c := match f with
    | none => { c with w := r.value }
    | some f => c.write f r.value
  if r.sets == 0 then c else
  let status := (c.files[3]! &&& 0xf8) ||| (old &&& 7 &&& ~~~r.sets) ||| r.flags
  { c with files := c.files.set! 3 status }

private def skipIf (c : PIC16C54) (skip : Bool) : PIC16C54 :=
  if skip then c.jump ((c.pc + 1) &&& 0x1ff) else c

/-- Set TO, and PD if the chip stays awake. -/
private def restart (c : PIC16C54) (asleep : Bool) : PIC16C54 :=
  { c with asleep, files := c.files.set! 3 ((c.files[3]! &&& 0xe7) ||| if asleep then 0x10 else 0x18)
           prescaler := if c.option &&& 8 == 0 then c.prescaler else 0 }

/-- Instructions without an operand in the upper bits. -/
private def control (c : PIC16C54) : Nat → PIC16C54
  | 2 => { c with option := c.w &&& 0x3f }  -- OPTION
  | 3 => c.restart true                     -- SLEEP
  | 4 => c.restart false                    -- CLRWDT
  | 5 => { c with trisA := c.w &&& 0xf }    -- TRIS
  | 6 => { c with trisB := c.w }
  | _ => c                                  -- NOP

/-- Run one instruction. PC already names the next one. -/
private def execute (c : PIC16C54) (word : UInt16) : PIC16C54 :=
  let k := word.toUInt8
  let f := c.resolve (word &&& 0x1f).toNat
  let toFile := word &&& 0x20 != 0
  let line : UInt8 := ((word >>> 5) &&& 7).toUInt8
  let mask : UInt8 := 1 <<< line
  match (word >>> 8).toNat with
  | 0 | 1 | 2 | 3 =>
    match (word >>> 6).toNat with
    | 0 => if toFile then c.write f c.w else c.control word.toNat              -- MOVWF
    | 1 =>
      if toFile then c.store (some f) (tested 0)                               -- CLRF
      else if word == 0x40 then c.store none (tested 0) else c                 -- CLRW
    | code =>
      let r := compute code (c.read f) c.w (c.files[3]! &&& 1)
      let c := c.store (if toFile then some f else none) r
      c.skipIf ((code == 11 || code == 15) && r.value == 0)
  | 4 => c.write f (c.read f &&& ~~~mask)                                      -- BCF
  | 5 => c.write f (c.read f ||| mask)                                         -- BSF
  | 6 => c.skipIf (c.read f &&& mask == 0)                                     -- BTFSC
  | 7 => c.skipIf (c.read f &&& mask != 0)                                     -- BTFSS
  | 8 => { c with w := k, stack1 := c.stack2 }.jump c.stack1                   -- RETLW
  | 9 => { c with stack1 := c.pc, stack2 := c.stack1 }.jump k.toUInt16         -- CALL
  | 10 | 11 => c.jump (word &&& 0x1ff)                                         -- GOTO
  | 12 => { c with w := k }                                                    -- MOVLW
  | 13 => c.store none (tested (c.w ||| k))                                    -- IORLW
  | 14 => c.store none (tested (c.w &&& k))                                    -- ANDLW
  | _ => c.store none (tested (c.w ^^^ k))                                     -- XORLW

/-- The timer counts instructions while OPTION bit 5 is 0. Bit 3 takes the prescaler away
from it, and bits 0 to 2 set the prescaler's length. A write holds the timer for two more
instructions, as in figure 8-3. -/
private def count (c : PIC16C54) : PIC16C54 :=
  if c.timerRests != 0 then { c with timerRests := c.timerRests - 1 }
  else if c.option &&& 0x20 != 0 then c
  else
    let counted := { c with files := c.files.set! 1 (c.files[1]! + 1) }
    if c.option &&& 8 != 0 then counted else
    let prescaler := c.prescaler + 1
    let length : UInt8 := 2 <<< (c.option &&& 7)
    let carry := prescaler &&& (length - 1) == 0
    { (if carry then counted else c) with prescaler }

/-- The last clock of an instruction. -/
private def finish (c : PIC16C54) : PIC16C54 :=
  if c.asleep then c else
  let c := if c.flush then { c with flush := false } else
    { c with pc := (c.pc + 1) &&& 0x1ff }.execute ((c.program[c.pc.toNat]?).getD 0xfff)
  c.count

/-- One clock at OSC1. -/
def clock (c : PIC16C54) (pins : UInt32) : PIC16C54 :=
  let next := { c with quarter := (c.quarter + 1) &&& 3 }
  match c.quarter with
  | 1 => { next with seen := pins }
  | 3 => next.finish
  | _ => next

def send (c : PIC16C54) (port value : UInt32) : PIC16C54 := if port == 0 then c.clock value else c

def ask (c : PIC16C54) (_port : UInt32) : UInt32 :=
  ((c.files[5]! ||| c.trisA) &&& 0xf).toUInt32 ||| (c.files[6]! ||| c.trisB).toUInt32 <<< 4

end PIC16C54
end Lemurs.NES.Boards
