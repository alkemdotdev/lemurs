import Lemurs.NES.Boards.Konami

/-!
# Numbers that the wiki assigns but does not describe

The wiki names no registers of these boards. Somebody traced the circuit of the Keyboard
Transformer. The other registers are inferred from the program of a cartridge, and from what
FCEUmm and Mesen show after writes to a test cartridge with numbered banks. `infra/nes_probe.py`
makes such cartridges. Each comment says what stays open.
-/
namespace Lemurs.NES.Boards
open Syntax

namespace WithoutPage

private def assigned : String := "https://www.nesdev.org/wiki/Mapper"

/-- A bootleg of Sangokushi II from Subor. It is the circuit of the FS306 board without its
pattern RAM: a VRC4 clone on A10 and A11, a third program bank at $9C00 and a switch for each
name table from $9C04 up. As on Super Bros. 8, an odd register takes the high 4 bits of a
number from D4 to D7. The program writes one value to both halves.

FCEUmm and Mesen agree on the banks, the name tables and the interrupt. They differ in the swap
mode of $9800, which the program never selects. Here the chip moves its own banks, and the
latch at $9C00 keeps $C000. -/
def sangokushi : Board :=
  let pins : VRCPins := ⟨[10], [11]⟩
  let (port, group) := (pins.port, addr >>> 12)
  let slot := (group - 11) * 2 + port.bit 1
  let high := fun (old : Expr) ↦ old.withBits 4 4 (data >>> 4)
  { vrc4 pins with
    name := "Subor Sangokushi II", source := wiki 544, evidence := .emulators
    cpu := workRam :: prgSlots fun i ↦ [VRC24.prgBank 0, r 1, r 33, lastPrg 13].getD i 0
    names := (List.range 4).map fun i ↦ page (r (34 + i))
    power := [set 33 (lastPrg 13 1)]
    write := [
      when ((group.atLeast 11).both (port.is 1 |>.either ((port.is 3).both (group.isNot 15))))
        [when (group.is 15) [set 12 (high (r 12))] [.setAt 4 slot 8 (high (.regAt 4 slot 8))]]
        (VRC24.write4 port),
      when ((group.is 9).both (port.is 3))
        [when (addr.bit 2) [.setAt 34 (addr &&& 3) 4 (data &&& 1)] [set 33 (data &&& 0x1f)]]] }

/-- NTDEC's 22-in-1. Register 0 holds the last write. Bits 0 to 3 are the 32 KiB bank and bit 4
arranges the name tables. Bit 5 starts a game for the AOROM board. Such a game then moves only
the low 2 lines of its bank, or 3 lines if bit 3 is set, and bit 4 picks its name table.

* The latch has no bus conflicts. Tetris II starts with $02 and then $83 from another bank,
  which holds 0 at that address.
* The menu sets bit 7 in the last write of every game. FCEUmm ignores the bit, and no game that
  we tried shows what it does.
* Reset brings back the menu, as in FCEUmm. A game cannot do that. -/
def ntdec22 : Board :=
  let game := (r 0).bit 5
  let lines : Expr := .pick ((r 0).bit 3) 0x17 0x13
  { name := "NTDEC 22-in-1"
    source := assigned
    evidence := .oneEmulator
    cpu := [prg 0x8000 15 (r 0 &&& 0xf)]
    names := pickNames game (single ((r 0).bit 4)) (pickNames ((r 0).bit 4) stacked sideBySide)
    write := onRom [when game [set 0 ((r 0 &&& (lines ^^^ 0xff)) ||| (data &&& lines))] [set 0 data]]
    reset := clear [0] }

/-- The Keyboard Transformer, a Russian Family BASIC with a socket for the keyboard of an IBM
PC/XT. Nine stages shift in a start bit and a scan code. The start bit then interrupts and holds
the keyboard until the program reads $5002. Two people traced the circuit.

* https://www.nedopc.org/forum/viewtopic.php?t=10219
* https://forum.pegasus-gry.com/index.php?topic=7170.0

A0 picks the half of the code and A1 clears the stages, on writes as well. $5000 and $5004 also
drive the tape output, and $5000 reads the tape on D4. No tape is connected here. Nobody says how
the lines from A3 to A11 are decoded, so here they do not matter.

Register 0 holds the code and register 1 the start bit. A key that moves before the program took
the last one is lost.

Until September 2026 the number meant the circuit of mapper 177 with more RAM, and FCEUmm and
Mesen still play that. Such an image has more than 32 KiB of program and needs number 177. -/
def transformer : Board :=
  let port := (addr >>> 12).is 5
  let clear := [set 0 0, set 1 0]
  { name := "Keyboard Transformer"
    source := wiki 329
    cpu := [workRam, prg 0x8000 15 0]
    names := wiredNames
    read := [{
      condition := port
      value := (.openBus &&& 0xf0) ||| (.pick (addr.bit 0) (r 0 >>> 4) (r 0) &&& 0xf)
      actions := [when (addr.bit 1) clear] }]
    write := [when (port.both (addr.bit 1)) clear]
    typed := [when (r 1).not [set 0 data, set 1 1]]
    irq := r 1 }

end WithoutPage

def WithoutPage.boards : List Entry := [
  { mapper := 329, board := transformer },
  { mapper := 559, board := sangokushi },
  { mapper := 564, board := ntdec22 }]

end Lemurs.NES.Boards
