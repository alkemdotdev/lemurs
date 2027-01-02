import Lemurs.NES.Region

/-!
# The MMC3 interrupt counter

The counter watches PPU address line A12. A rise counts once the line has been
low for three falling edges of the CPU clock M2. Acclaim's MC-ACC has no such
filter. It counts the first of every eight falls of A12, and a write to $C001
starts a new group of eight. Eight sprites cause eight falls on each line. The
MMC6 interrupts at zero like Sharp B/C and clears its counter like NEC B/C.

* https://www.nesdev.org/wiki/MMC3#IRQ_Specifics
* https://forums.nesdev.org/viewtopic.php?p=310935#p310935
* MC-ACC on hardware: https://forums.nesdev.org/viewtopic.php?p=242427#p242427
  and https://forums.nesdev.org/viewtopic.php?p=128148#p128148
* MMC6 on hardware: https://forums.nesdev.org/viewtopic.php?p=311338#p311338
-/
namespace Lemurs.NES.Boards

/-- Headers distinguish the common IRQ types but cannot identify every
    die revision. Set this field explicitly for a known revision A. -/
inductive MMC3Chip where
  | sharpBC | sharpA | necBC | necA | mcAcc | mmc6
  deriving Inhabited, DecidableEq, Repr

private def MMC3Chip.reloadBits : MMC3Chip → UInt8
  | .sharpBC | .sharpA | .mcAcc => 0x80
  | .necA => 0xf0
  | .necBC | .mmc6 => 0xff

/-- Whether a clock that leaves the counter at zero interrupts again. The other chips
need a transition to zero. -/
private def MMC3Chip.interruptsAtZero (chip : MMC3Chip) : Bool :=
  chip == .sharpBC || chip == .mcAcc || chip == .mmc6

structure A12Counter where
  chip : MMC3Chip := .sharpBC
  latch : UInt8 := 0
  counter : UInt8 := 0
  -- A forced reload needs one more qualified edge before it can re-arm.
  reload : Bool := false
  reloadBlocked : Bool := false
  enabled : Bool := false
  pending : Bool := false
  a12 : Bool := false
  lowSince : Nat := 0
  /-- Falling M2 edges at dots 3, 6, … for phase 0. Phases 1 and 2 shift them later. -/
  m2Phase : Nat := 0
  /-- Falls of A12 in the current group of eight. Only the MC-ACC counts them. -/
  falls : UInt8 := 0
  /-- PAL spreads these edges over 16 dots for every 5 cycles. -/
  region : Region := .ntsc
  deriving Inhabited

namespace A12Counter

/-- Ports 0 to 3 are $C000, $C001, $E000 and $E001. Port 4 selects the chip. -/
def send (c : A12Counter) (port value : UInt32) : A12Counter :=
  match port.toNat with
  | 0 => { c with latch := value.toUInt8 }
  -- Every write sets the high bits, including during the inhibit window.
  | 1 => { c with counter := c.counter ||| c.chip.reloadBits, reload := !c.reloadBlocked
                  falls := 0 }
  | 2 => { c with enabled := false, pending := false }
  | 3 => { c with enabled := true }
  | 4 => { c with chip := match value.toNat with
                    | 1 => .sharpA | 2 => .necBC | 3 => .necA | 4 => .mcAcc
                    | 5 => .mmc6 | _ => .sharpBC }
  | _ => c

/-- One edge that counts. -/
def clock (c : A12Counter) : A12Counter :=
  let next := if c.counter == 0 || c.reload then c.latch else c.counter - 1
  let fire := next == 0 && (c.chip.interruptsAtZero || c.counter != 0)
  -- An MC-ACC interrupted 241 times in a picture whose handler wrote $C001
  -- each time, so nothing blocks its next reload.
  { c with counter := next, reload := false, reloadBlocked := c.reload && c.chip != .mcAcc
           pending := c.pending || (c.enabled && fire) }

/-- Count falling M2 edges in (lowSince, dot]. Present the raw PPU address
before mirroring, including addresses from CPU-driven PPU accesses. -/
def observe (c : A12Counter) (addr : Nat) (dot : Nat) : A12Counter :=
  let high := addr &&& 0x1000 != 0
  if high == c.a12 then c
  else if !high then
    let low := { c with a12 := false, lowSince := dot }
    if c.chip != .mcAcc then low else
    let counted := { low with falls := (c.falls + 1) &&& 7 }
    if c.falls == 0 then counted.clock else counted
  else if c.chip == .mcAcc ||
      c.region.cyclesIn (dot - c.m2Phase) < c.region.cyclesIn (c.lowSince - c.m2Phase) + 3 then
    { c with a12 := true }
  else { c with a12 := true }.clock

end A12Counter
end Lemurs.NES.Boards
