import Lemurs.NES.PPURegisters
import Lemurs.NES.PPURender

/-! NTSC PPU clock. Events apply on arrival at a dot, before a CPU access at that
position. The console transfers after two dots and samples NMI after the third.
A $2002 read at 241:0 prevents the flag from setting. Reads at 241:1 or 241:2
return the set flag but clear it before the CPU samples the edge.

This is a deterministic dot alignment. Cold start and reset begin at 0:0 and
inhibit writes to control, mask, scroll and address until 261:1. Analog reset
variation and races within one dot are outside this model.

https://www.nesdev.org/wiki/PPU_frame_timing
https://www.nesdev.org/wiki/PPU_power_up_state
-/
namespace Lemurs.NES.PPU

/-- Cold start at the top of the picture. Unspecified memories and status start at zero. -/
def init (c : Cartridge.State) : State := { cart := c, warming := true }

/-- Reset the beam and control logic without resetting elapsed time or external memory. -/
def softReset (s : State) : State :=
  let pixels : PixelState := { framebuffer := s.pixels.framebuffer, emphasis := s.pixels.emphasis }
  presentV { s with scanline := 0, dot := 0, odd := false, warming := true
                    ctrl := 0, mask := 0, status := s.status &&& 0x80, suppress := false
                    t := 0, fineX := 0, w := false, buffer := 0, addrAt := 0, maskAt := 0
                    pixels }

@[noinline] private def lineEnd (s : State) : State :=
  if s.scanline == 261 && (s.dot == 340 || (s.odd && rendering s)) then
    { s with cycles := s.cycles + 1, frame := s.frame + 1, odd := !s.odd, scanline := 0, dot := 0 }
  else if s.dot == 340 then { s with cycles := s.cycles + 1, scanline := s.scanline + 1, dot := 0 }
  else { s with cycles := s.cycles + 1, dot := 340 }

private def flags (s : State) : State :=
  if s.scanline == 241 then
    { s with status := if s.suppress then s.status else s.status ||| 0x80, suppress := false }
  else if s.scanline == 261 then { s with status := 0, warming := false }
  else s

-- Keep the common update separate so native Lean can reuse an unshared State.
@[noinline] private def advanceDot (s : State) : State :=
  { s with cycles := s.cycles + 1, dot := s.dot + 1 }

@[noinline] private def applyMask (s : State) : State := presentV { s with mask := s.pendingMask }
@[noinline] private def applyAddress (s : State) : State := presentV { s with v := s.pendingAddr }

/-- One dot, including blanking, internal transfer delays and rendering memory accesses. -/
def tick (s : State) : State :=
  let s := if s.dot < 339 then advanceDot s else lineEnd s
  let s := if s.dot == 1 then flags s else s
  let s := if s.cycles == s.maskAt then applyMask s else s
  let s := if s.cycles == s.addrAt then applyAddress s else s
  if renderLine s then renderTick s
  else if s.scanline == 240 && s.dot == 0 then presentV s
  else s

end Lemurs.NES.PPU
