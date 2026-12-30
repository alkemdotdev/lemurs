import Lemurs.NES.APUChannels

/-! Synthetic register writes and CPU clocks for the NTSC channel model. -/
namespace Lemurs.NES.APU.Channels.Tests

private def clocks (s : State) (cycles : Nat) (length : Bool := true) : State :=
  (List.range cycles).foldl (fun c i ↦ tick c (i % 2 == 0) length) s

private def output (s : State) : Levels := levels s true true true 0

-- Each duty pattern starts at the $4003 write. A period of 8 gives 18 CPU cycles per step.
private def duty (mode : UInt8) : List UInt8 :=
  let p := write (write (write {} 0x4000 (mode ||| 0x11)) 0x4002 8) 0x4003 0
  (List.range 8).map fun i ↦ (output (clocks p (i * 18))).pulse1

#guard duty 0 == [0, 1, 0, 0, 0, 0, 0, 0]
#guard duty 0x40 == [0, 1, 1, 0, 0, 0, 0, 0]
#guard duty 0x80 == [0, 1, 1, 1, 1, 0, 0, 0]
#guard duty 0xc0 == [1, 0, 0, 1, 1, 1, 1, 1]

#guard
  let a := write {} 0x4002 8
  let b := tick a true false
  let c := write b 0x4003 0xfa
  b.pulse1.timer == 8 && b.pulse1.phase == 1 && c.pulse1.period == 0x208 &&
    c.pulse1.timer == 8 && c.pulse1.phase == 0 &&
    (clocks a 18).pulse1.phase == 1 && (clocks a 19).pulse1.phase == 2

-- Even a disabled positive sweep can overflow. Negating with zero shift prevents overflow.
#guard
  let p := write (write {} 0x4000 0xdf) 0x4002 7
  let a := write p 0x4002 8
  let b := write a 0x4003 4
  let c := write b 0x4001 0x88
  (output p).pulse1 == 0 && (output a).pulse1 == 15 && (output b).pulse1 == 0 &&
    (output c).pulse1 == 15 && (half c).pulse1.period == 0x408 &&
    (levels c false true true 0).pulse1 == 0

-- A zero divider allows an update even on a reload. A nonzero divider delays it.
#guard
  let a := write (write {} 0x4002 64) 0x4001 0x99
  let b := half (write (write a 0x4006 64) 0x4005 0x99)
  let c := half (write b 0x4005 0x81)
  b.pulse1.period == 31 && b.pulse2.period == 32 && b.pulse2.divider == 1 &&
    c.pulse2.period == 32 && c.pulse2.divider == 0 && (half c).pulse2.period == 48

-- Constant volume masks a running envelope. Releasing it reveals the decayed value.
#guard
  let a := write (write {} 0x400c 0x11) 0x400f 0
  let b := quarter a
  let c := tick (quarter (quarter b)) true true
  a.noise.envelope.decay == 0 && b.noise.envelope.decay == 15 &&
    (quarter b).noise.envelope.decay == 15 && (output c).noise == 1 &&
    (output (write c 0x400c 0)).noise == 14 && (levels c true true false 0).noise == 0

#guard
  let a := write (write {} 0x4004 0x20) 0x4007 0
  let b := (List.range 16).foldl (fun s _ ↦ quarter s) a
  b.pulse2.envelope.decay == 0 && (quarter b).pulse2.envelope.decay == 15 &&
    (quarter (write b 0x4004 0)).pulse2.envelope.decay == 0

-- The linear reload flag persists while control is set. Both gates freeze the DAC.
private def triangleOn := quarter (write (write {} 0x4008 0x82) 0x400b 0)

#guard
  let a := clocks triangleOn 5
  let b := quarter (write a 0x4008 1)
  let c := quarter b
  (quarter a).triangle.linear == 2 && b.triangle.linear == 1 && !b.triangle.reload &&
    c.triangle.linear == 0 && (output c).triangle == 4 &&
    (output (clocks c 5)).triangle == 4 && (output (clocks a 5 false)).triangle == 4 &&
    (output (clocks (write a 0x400b 0) 1)).triangle == 5

-- Period zero still clocks at CPU speed. Include the duplicate extrema and wrap.
#guard ((List.range 33).map fun i ↦ (output (clocks triangleOn i)).triangle) ==
  [0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
   15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0]

-- With bit 6 set, short mode feeds back 1 while long mode feeds back 0.
#guard
  let a := clocks {} 36
  let b := write a 0x400e 0x8f
  a.noise.shift == 0x40 && b.noise.shift == 0x40 && (clocks a 1).noise.shift == 0x20 &&
    (clocks b 1).noise.shift == 0x4020 && (clocks b 4068).noise.shift == 0x4020 &&
    (clocks b 4069).noise.shift == 0x2010

#guard
  let a := write {} 0x400c 0x1f
  (output a).noise == 0 && (output (clocks a 1)).noise == 15 &&
    (clocks a 4).noise.shift == 0x4000 && (clocks a 5).noise.shift == 0x2000

-- Values from the two mixer fractions, rounding each to the nearest 16-bit level.
#guard
  let a := write (write {} 0x4000 0xdf) 0x4002 8
  let b := write (write (clocks triangleOn 16) 0x4000 0xdf) 0x4002 8
  let c := write (write (write b 0x4004 0xdf) 0x4006 8) 0x400c 0x1f
  mix {} false false false 0 == 0 && mix {} false false false 127 == 37634 &&
    mix a true false false 0 == 9789 && mix b true false false 64 == 43029 &&
    mix c true true true 127 == 65535

end Lemurs.NES.APU.Channels.Tests
