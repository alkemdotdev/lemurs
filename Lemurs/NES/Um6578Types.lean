/-!
# The registers of a UM6578

These types come before the boards, whose parts carry them. An ordinary console leaves
them at their defaults. `Um6578.lean` explains the chip and cites the sources.
-/
namespace Lemurs.NES.Um6578

/-- A copy between the memories without the CPU. -/
structure Transfer where
  /-- $4048. Bit 5 chooses the CPU's bus as the target and bit 6 the full speed. -/
  control : UInt8 := 0
  /-- $4049, lines A15 to A19 of a source in the program ROM. -/
  page : UInt8 := 0
  /-- $404A to $404F, each low byte first. -/
  source : UInt16 := 0
  target : UInt16 := 0
  length : UInt16 := 0
  running : Bool := false
  /-- Bytes that have arrived. -/
  done : UInt16 := 0
  deriving Inhabited, BEq, Repr

structure Timer where
  /-- $4034. Bit 7 runs the timer, bit 6 repeats it, and bit 5 counts lines instead of
  CPU cycles. The low three bits divide the clock. -/
  control : UInt8 := 0
  /-- $4035 -/
  preset : UInt8 := 0
  /-- $4036 -/
  count : UInt8 := 0
  /-- Clocks since the last count. -/
  divider : UInt8 := 0
  deriving Inhabited, BEq, Repr

structure State where
  /-- $2008 -/
  select : UInt8 := 0
  /-- $4020. Bit 7 makes bits 5 and 6 of $4048 count. -/
  timing : UInt8 := 0
  /-- $4026. Each line of this port has a resistor to the high level. -/
  lines : UInt8 := 0xff
  /-- $4032. A 1 blocks the interrupt of its line. -/
  mask : UInt8 := 0xff
  /-- $4033 -/
  pending : UInt8 := 0
  timer : Timer := {}
  transfer : Transfer := {}
  /-- Eight pixels of the background from the top byte down, and the eight after them.
  Each holds a color number, and bit 7 if it is opaque. -/
  shown : UInt64 := 0
  next : UInt64 := 0
  deriving Inhabited

/-- One clock of the source that the program chose. The period is (divider + 1) ×
(preset + 1) clocks. -/
def State.clock (s : State) : State :=
  let t := s.timer
  if t.divider < t.control &&& 7 then { s with timer := { t with divider := t.divider + 1 } }
  else if t.count != 0 then { s with timer := { t with divider := 0, count := t.count - 1 } }
  else
    -- Underflow. The count starts again, or the timer stops.
    let t := if t.control &&& 0x40 != 0 then { t with divider := 0, count := t.preset }
      else { t with divider := 0, control := t.control &&& 0x7f }
    { s with timer := t, pending := s.pending ||| (0x80 &&& ~~~s.mask) }

/-- A clock of the CPU, or of the lines if `line` is true. -/
@[inline] def State.tick (s : State) (line : Bool) : State :=
  if s.timer.control &&& 0xa0 == (if line then 0xa0 else 0x80 : UInt8) then s.clock else s

end Lemurs.NES.Um6578
