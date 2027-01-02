import Lemurs.NES.Boards.Nintendo
import Lemurs.NES.Boards.DiskTrack

/-! # The Famicom Disk System and the Vs. System -/
namespace Lemurs.NES.Boards
open Syntax

/-! ## The RAM adapter and its disk drive

Registers 0 to 3 hold the timer: the value it restarts from ($4020, $4021), its
count, its two control bits ($4022) and its interrupt. Registers 4 to 7 keep
$4023, $4024, $4025 and $4026. The rest follows the disk:

* 8 is the byte transfer flag and 9 the byte in $4031.
* 10 counts thirds of a CPU cycle up to the next byte.
* 11 is the cell under the head, counted from the start of the side.
* 12 is the checksum, 13 its error flag in $4030.
* 14 tells that the bit that ends a gap has passed.
* 15 is the side in the drive, counted from 1, or 0 for an empty drive.
* 16 is the byte under the head.

Every byte starts on a cell of the track. Left out are the watchdog for the
refresh of the work RAM (bit 7 of $4023), which needs the address of every CPU
cycle, and the battery of the drive, which is always full. -/
namespace FDS

private def control (bit : Nat) : Expr := (r 6).bit bit
/-- The motor turns and the head follows the track. -/
private def scanning : Expr := (control 0).both (control 1).not
private def reading : Expr := control 2
private def checking : Expr := control 6
private def cells : Expr := (DiskTrack.trackCells : Nat)
/-- The head is over the side. The signals "ready" and "end of head" follow it. -/
private def overTrack : Expr := (r 11).lessThan cells
private def ready : Expr := (scanning.both ((r 15).isNot 0)).both overTrack
/-- The place of the byte under the head in the chip that holds all sides. -/
private def place : Expr := (r 15 - 1) * cells + r 11

/-- Add register 16 to the checksum, which spends it. This is CRC-16/KERMIT for a
whole byte, as `DiskTrack.crc` is for single bits. -/
private def sum : List Action := [
  set 16 ((r 12 ^^^ r 16) &&& 0xff), set 16 ((r 16 ^^^ (r 16 <<< 4)) &&& 0xff),
  set 12 ((r 12 >>> 8) ^^^ (r 16 <<< 8) ^^^ (r 16 <<< 3) ^^^ (r 16 >>> 4))]

/-- One byte of the disk has passed. -/
private def byte : List Action :=
  [when reading [
    set 16 (.pick ready (.peek .disk place) 0),
    when (checking.both scanning) [
      when (r 14) ([set 9 (r 16), set 8 (control 5)] ++ sum ++ [when (control 4) [set 13 ((r 12).isNot 0)]])
        [when (r 16) ([set 14 1, set 12 0] ++ sum)]]] [
    set 16 (.pick checking (.pick (control 4) (r 12 &&& 0xff) (r 5)) 0),
    when ready [.poke .disk place (r 16)],
    when checking ([set 8 (control 5)] ++
      [when (control 4) [set 12 (r 12 >>> 8)] sum])],
   when scanning [set 11 ((r 11 + 1) % ((DiskTrack.trackCells + DiskTrack.returnCells : Nat) : Expr))]]

/-- A byte passes every 1,792 cycles of the 21.48 MHz clock, 149 1/3 CPU cycles. -/
private def tick : List Action := [
  when ((r 2).bit 1) [when (r 1) [set 1 (r 1 - 1)]
    [set 3 1, set 1 (r 0), when ((r 2).bit 0).not [set 2 0]]],
  when (scanning.either (reading.not.both checking)) [
    set 10 (r 10 + 3), when ((r 10).atLeast 448) ([set 10 (r 10 - 448)] ++ byte)]]

/-- A new value in $4025. Without bit 6 the chip forgets the block that it was in.
The page leaves open where the head goes if the motor stops. Here it then needs
the whole way back before the drive is ready again. -/
private def setControl (v : Expr) : List Action := [
  set 6 v, when checking.not (clear [8, 12, 13, 14]),
  when scanning.not [set 11 cells]]

private def enabled : Expr := (r 4).bit 0

private def write : List Action := cases addr [
  (0x4020, [set 0 ((r 0).withBits 0 8 data)]),
  (0x4021, [set 0 ((r 0).withBits 8 8 data)]),
  (0x4022, [when enabled [set 2 (data &&& 3), when (data.bit 1) [set 1 (r 0)] [set 3 0]]]),
  (0x4023, [set 4 data, .send .fdsSound addr data,
    when (data.bit 0).not (clear [2, 3, 8] ++ setControl 6 ++ [set 7 0x7f])]),
  (0x4024, [when enabled [set 5 data, set 8 0]]),
  (0x4025, [when enabled (setControl data)]),
  (0x4026, [when enabled [set 7 data]])]
  [when (.addrIn 0x4040 0x408a) [.send .fdsSound addr data]]

private def read : List Reply := [
  { condition := addr.is 0x4030
    value := ((r 8) <<< 7) ||| ((scanning.both overTrack.not) <<< 6) ||| ((r 13) <<< 4) |||
      (r 6 &&& 8) ||| r 3 ||| (.openBus &&& 0x24)
    actions := [set 3 0] },
  { condition := addr.is 0x4031, value := r 9, actions := [set 8 0] },
  { condition := addr.is 0x4032
    value := ((r 15).not * 5) ||| (ready.not <<< 1) ||| (.openBus &&& 0xf8) },
  { condition := addr.is 0x4033, value := ((control 1).not <<< 7) ||| (r 7 &&& 0x7f) },
  { condition := (Expr.addrIn 0x4040 0x407f).either (.addrIn 0x4090 0x4097)
    value := .ask .fdsSound addr }]

end FDS

/-- 32 KiB of work RAM, 8 KiB of pattern RAM and the BIOS in the adapter, a timer,
a sound channel and the serial port of a disk drive. -/
def famicomDiskSystem : Board where
  name := "Famicom Disk System"
  source := "https://www.nesdev.org/wiki/Family_Computer_Disk_System"
  startup := some .famicom
  cpu := [workRam, ⟨0x8000, 13, .bank .work 1⟩,
          ⟨0xa000, 13, .bank .work 2⟩, ⟨0xc000, 13, .bank .work 3⟩, prg 0xe000 13 0]
  names := pickNames ((r 6).bit 3) stacked sideBySide
  power := FDS.setControl 6 ++ [set 7 0x7f]
  write := FDS.write
  read := FDS.read
  tick := FDS.tick
  insert := [set 15 data, set 11 FDS.cells, set 14 0]
  irq := (((r 6).bit 7).both (r 8)).either (r 3)
  parts := [.fdsSound]
  legacyWork := 32768
  alwaysWork := true

/-! ## The Vs. System -/

/-- Six sockets on the mainboard. Bit 2 of $4016 selects the 8 KiB pattern ROM. A
fifth program ROM answers at $8000 under the same bit. An empty socket leaves its
addresses open. Smaller programs fill the sockets from the top. -/
def vsSockets : Board where
  name := "Vs. System mainboard"
  source := "https://www.nesdev.org/wiki/INES_Mapper_099"
  cpu := workRam :: (List.range 4).map fun i ↦
    let count : Expr := .banks .prg 13
    let full : Expr := if i == 0 then .pick ((r 0).both (count.atLeast 5)) 4 0 else (i : Nat)
    Window.mk (0x8000 + 0x2000 * i) 13 <| .pick (count.atLeast 4) (.bank .prg full)
      (.pick (count.atLeast (4 - i : Nat)) (.bank .prg (count - (4 - i : Nat))) .nothing)
  ppu := [⟨0, 13, .pick ((r 0).lessThan (.banks .chr 13)) (.bank .chr (r 0)) .nothing⟩]
  names := fourPages
  write := [when (addr.is 0x4016) [set 0 (data.bit 2)]]
  writesFrom := 0x4016
  legacyWork := 2048
  alwaysWork := true

def DiskAndArcade.boards : List Entry := [
  { mapper := 20, board := famicomDiskSystem },
  { mapper := 99, board := vsSockets }]

end Lemurs.NES.Boards
