import Lemurs.NES.Boards.Syntax

/-!
# A cartridge with a computer of its own

A PIC16C54 watches the CPU's address lines and interrupts when it likes what it sees. The
program talks to it with the address of the loop that it waits in.

* https://www.nesdev.org/wiki/NES_2.0_Mapper_355
* The traced circuit: https://forums.nesdev.org/viewtopic.php?t=16267
-/
namespace Lemurs.NES.Boards
open Syntax

/-- NROM with pattern RAM. The CPU clock M2 drives OSC1, so the chip follows every cycle, also
those of a DMA unit. It pulls /IRQ low with RA0, and the console pulls that line up. The
chip never sees the data or the direction of an access. Reset does not reach it either. -/
def threeDBlock : Board where
  name := "3D-BLOCK"
  source := wiki 355
  cpu := [prg 0x8000 15 0]
  names := wiredNames
  parts := [.pic16c54]
  -- RB7 to RB0, then RA3 to RA1. RA0 is high unless the chip pulls it low.
  addressed := [
    .send .pic16c54 0 ((addr.wires [14, 13, 8, 9, 11, 10, 7, 12, 4, 5, 6] <<< 1) ||| 1),
    set 0 ((Expr.ask .pic16c54 0).bit 0).not]
  irq := r 0
  extraRom := true
  needsExtraRom := true

def Microcontroller.boards : List Entry := [{ mapper := 355, board := threeDBlock }]

end Lemurs.NES.Boards
