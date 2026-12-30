import Lemurs.NES.PPU

/-! NTSC background clocks across forced blank. The nametable and patterns contain only zeros. -/
namespace Lemurs.NES.PPU.BackgroundTests

private def base : State :=
  { cart := {}, mask := 0x0a, palette := ⟨(Array.range 32).map Nat.toUInt8⟩ }

private def dots (s : State) (n : Nat) : State := n.repeat tick s

-- After six shifts the high plane contains six serial ones. The mask stops
-- further shifts, including the tile reload. The low plane shifts zeros.
private def stopped : State :=
  let s := dots { base with dot := 112 } 4
  dots (cpuWrite s 0x2001 0) 2

#guard stopped.dot == 118 && stopped.mask == 0 && stopped.pixels.bgHi == 0x3f &&
  stopped.pixels.bgLo == 0 && (dots stopped 16).pixels.bgHi == 0x3f

-- The high-plane fetch was disabled on dot 135. Enabling on dot 136
-- cannot complete that fetch or increment coarse X. One dot earlier can.
private def resume (atDot : Nat) : State :=
  let s := dots stopped (atDot - 120)
  dots (cpuWrite s 0x2001 0x0a) (138 - atDot)

#guard (resume 136).dot == 136 && (resume 136).v == 0 && (resume 136).pixels.bgHi == 0x3f &&
  (resume 135).v == 1 && (resume 135).pixels.bgHi == 0

-- At pixel 146 the serial ones reach bit 15. Six nonzero pixels survive
-- the next tile load. The ordinary reload one dot earlier keeps the row blank.
#guard
  let row := fun t ↦ (dots (resume t) 17).pixels.framebuffer.extract 145 153
  (row 136).data == #[0,2,2,2,2,2,2,0] && (row 135).data == #[0,0,0,0,0,0,0,0]

-- The final visible sliver drives both scroll carries. Its enable also comes
-- from the previous dot, whether rendering is turning on or turning off.
#guard
  let s := { base with dot := 254, v := 0x73bf }
  let on := dots (cpuWrite { s with mask := 0 } 0x2001 8) 2
  let off := dots (cpuWrite s 0x2001 0) 2
  on.v == 0x73bf && off.v == 0x0c00

end Lemurs.NES.PPU.BackgroundTests
