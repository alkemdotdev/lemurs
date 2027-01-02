import Lemurs.NES.Boards.Syntax

/-!
# A serial EEPROM on a Microwire bus

The 93C56 holds 256 bytes and the 93C66 holds 512 bytes, in words of 8 or 16
bits. The console raises the select line, sends a start bit, an instruction of
2 bits and an address, and then reads or writes a word, highest bit first. Bits
count on a rising clock. Work RAM stores the bytes, and seven registers of the
board hold what the chip remembers between two clocks. A write ends at once, so
the chip always reports that it is ready.

* https://www.nesdev.org/wiki/INES_Mapper_164
* https://www.nesdev.org/wiki/NES_2.0_Mapper_529
* https://www.nesdev.org/wiki/NES_2.0_Mapper_558
-/
namespace Lemurs.NES.Boards
open Syntax

structure Microwire where
  /-- The first of seven registers that only the EEPROM uses. -/
  first : Nat
  /-- Bits in a word, 8 or 16. The chip's ORG pin chooses. -/
  word : Nat := 8
  /-- Address bits in an instruction, 9 for words of 8 bits and 8 for 16 bits. -/
  addressBits : Nat := 9
  /-- Where the cells start in work RAM, in bytes. -/
  offset : Expr := 0

namespace Microwire
variable (chip : Microwire)

/-- 0 waits for a start bit, 1 takes an instruction, 2 reads, 3 writes one word,
4 writes every word and 5 waits for the end of the selection. -/
private def phase : Nat := chip.first
/-- How many bits are left in this phase. -/
private def left : Nat := chip.first + 1
private def shifter : Nat := chip.first + 2
private def out : Nat := chip.first + 3
private def clock : Nat := chip.first + 4
private def unlocked : Nat := chip.first + 5
/-- The next bit to read, or the first bit of the word to write. -/
private def position : Nat := chip.first + 6

private def bytes : Nat := chip.word <<< chip.addressBits / 8
private def cell : Expr := chip.offset + (r chip.position >>> 3)

/-- The chip's data output, 0 or 1. An idle chip is ready and answers 1. -/
def output : Expr := r chip.out

/-- Run this at power-on. -/
def power : List Action := [set chip.out 1]

/-- The instruction and its address have arrived. -/
private def decode : List Action :=
  let code := (r chip.shifter).bits chip.addressBits 2
  set chip.position ((r chip.shifter).bits 0 chip.addressBits * (chip.word : Expr)) ::
  set chip.left chip.word :: set chip.phase 5 :: cases code [
    (1, [set chip.phase 3]),
    (2, [set chip.phase 2, set chip.out 0]),
    (3, [when (r chip.unlocked) [.fill .work chip.cell (chip.word / 8 : Nat) 0xff]])]
    -- The two highest address bits tell these four apart.
    (cases ((r chip.shifter).bits (chip.addressBits - 2) 2) [
      (0, [set chip.unlocked 0]),
      (2, [when (r chip.unlocked) [.fill .work chip.offset chip.bytes 0xff]]),
      (3, [set chip.unlocked 1])]
      -- `fill` repeats one byte. No known game writes a 16-bit word everywhere.
      (if chip.word == 8 then [set chip.phase 4] else []))

private def store : List Action :=
  let word := r chip.shifter
  [when (r chip.unlocked) [when ((r chip.phase).is 3)
    (if chip.word == 8 then [.poke .work chip.cell word]
      else [.poke .work chip.cell (word >>> 8), .poke .work (chip.cell + 1) word])
    [.fill .work chip.offset chip.bytes word]], set chip.phase 5]

private def take (input : Expr) (full : List Action) : List Action :=
  [set chip.shifter ((r chip.shifter <<< 1) ||| input), set chip.left (r chip.left - 1),
   when (r chip.left).not full]

/-- Set the chip's three inputs, each of them 0 or 1. -/
def drive (select clock input : Expr) : List Action :=
  let bit := (Expr.peek .work chip.cell >>> ((7 : Expr) - (r chip.position &&& 7))) &&& 1
  [when select
    [when (clock.both (r chip.clock).not) (cases (r chip.phase) [
      (0, [when input [set chip.phase 1, set chip.left (chip.addressBits + 2 : Nat),
                       set chip.shifter 0]]),
      (1, chip.take input chip.decode),
      (2, [set chip.out bit,
           set chip.position ((r chip.position + 1) &&& (8 * chip.bytes - 1 : Nat))]),
      (5, [])]
      (chip.take input chip.store))]
    [set chip.phase 0, set chip.out 1],
   set chip.clock clock]

end Microwire
end Lemurs.NES.Boards
