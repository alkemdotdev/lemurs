import Lemurs.NES.PPURegisters
import Lemurs.NES.PPURender

/-! PPU clock. Events apply on arrival at a dot, before a CPU access at that
position. The console transfers after two dots and samples NMI after the last one.
A $2002 read at 241:0 prevents the flag from setting. Reads at 241:1 or 241:2
return the set flag but clear it before the CPU samples the edge.

This is a deterministic dot alignment. Cold start and reset begin at 0:0 and
inhibit writes to control, mask, scroll and address until 261:1. Analog reset
variation and races within one dot are outside this model. Lines 241 and 261 have
other numbers on a PAL or Dendy console. See Region.lean.

https://www.nesdev.org/wiki/PPU_frame_timing
https://www.nesdev.org/wiki/PPU_power_up_state
-/
namespace Lemurs.NES.PPU

/-- Cold start at the top of the picture. Unspecified memories and status start at zero. -/
def init (c : Cartridge.State) : State :=
  { cart := c, region := c.region, warming := c.startup == .nes001
    -- A UM6578 has twice as many colors.
    palette := ⟨Array.replicate (if c.console == .um6578 then 64 else 32) 0⟩ }

/-- Reset the beam and control logic without resetting elapsed time or external memory.
    The reset button of a Famicom does not reach the PPU. -/
def softReset (s : State) : State :=
  let pixels : PixelState := { firstRow := s.pixels.firstRow, framebuffer := s.pixels.framebuffer,
                               emphasis := s.pixels.emphasis }
  presentV { s with scanline := 0, dot := 0, odd := false, warming := true
                    ctrl := 0, mask := 0, status := s.status &&& 0x80, suppress := false
                    t := 0, fineX := 0, w := false, buffer := 0
                    refillAt := 0, storing := none, addrAt := 0, maskAt := 0, pixels }

@[noinline] def lineEnd (s : State) : State :=
  if s.scanline == s.region.preRenderLine && (s.dot == 340 || (s.odd && rendering s && s.skipsDot)) then
    { s with cycles := s.cycles + 1, frame := s.frame + 1, odd := !s.odd, scanline := 0, dot := 0 }
  else if s.dot == 340 then { s with cycles := s.cycles + 1, scanline := s.scanline + 1, dot := 0 }
  else { s with cycles := s.cycles + 1, dot := 340 }

def flags (s : State) : State :=
  if s.scanline == s.region.vblankLine then
    { s with status := if s.suppress then s.status else s.status ||| 0x80, suppress := false }
  else if s.scanline == s.region.preRenderLine then { s with status := 0, warming := false }
  else s

-- Keep the common update separate so native Lean can reuse an unshared State.
@[noinline] def advanceDot (s : State) : State :=
  { s with cycles := s.cycles + 1, dot := s.dot + 1 }

/-- Blanking stops the address of secondary OAM where it is. The step of an even dot in the
clearing phase still completes. The address moves again once the chip draws. -/
@[noinline] def applyMask (s : State) : State :=
  let disabled := rendering s && s.pendingMask &&& 0x18 == 0
  let pixels := if disabled && renderLine s && s.dot <= 64 then
      { s.pixels with oam2Addr := (s.dot >>> 1) &&& 31 } else s.pixels
  presentV { s with mask := s.pendingMask, pixels }


private def backgroundFetch (dot : Nat) : Bool :=
  (dot > 0 && dot <= 256) || (dot >= 321 && dot <= 336)

/-- Copy `t` to `v`. If the renderer steps `v` on the same dot, both values drive the same
wires, and a zero wins. `t` is on those wires too and keeps the result. Only the half of the
address that takes a step is affected. Zelda's scrolling jumps to a wrong place this way.
https://www.nesdev.org/wiki/PPU_glitches#PPU-internal_bus_conflicts
https://forums.nesdev.org/viewtopic.php?t=18092 -/
private def copyAddress (s : State) : State :=
  let stepped := s.v
  let s := { s with v := s.pendingAddr }
  if rendering s && renderLine s && backgroundFetch s.dot && s.dot &&& 7 == 0 then
    let kept := if s.dot == 256 then stepped else stepped ||| 0x7be0
    { s with v := s.v &&& kept, t := s.t &&& kept }
  else s

/-- Only AD0..7 latch on the address dot. A late write to v can still change
the nametable or attribute address on A8..13 before the data dot. -/
@[noinline] private def applyAddress (s : State) : State :=
  let s := copyAddress s
  let addr := s.pixels.fetchAddr
  if rendering s && renderLine s && s.dot &&& 1 != 0 && addr >= 0x2000 then
    let high := if s.dot &&& 7 == 3 && backgroundFetch s.dot then
        0x2300 ||| (s.v &&& 0xc00)
      else 0x2000 ||| (s.v &&& 0xf00)
    { s with pixels := { s.pixels with fetchAddr := high ||| (addr &&& 255) } }
  else presentV s

/-- PPUDATA steps both halves of `v` at once while rendering. A step that the renderer
takes on the same dot counts only once. -/
private def stepBoth (s : State) (bgClock : Bool) : State :=
  let v := if bgClock && backgroundFetch s.dot && s.dot &&& 7 == 0 then s.v else incX s.v
  { s with v := if bgClock && s.dot == 256 then v else incY v }

/-- Finish a write that began while the renderer owned the bus. The write strobe starts half
a dot before the read strobe would, so it falls into the fetch that is already under way.
The byte lands at the address of that fetch. `v` is not on the bus, so the byte cannot reach
the palette or the place where the program wanted it. An unstable low address, when the
strobe meets address latch enable, is left out.

* https://www.nesdev.org/wiki/PPU_registers says that such a write goes "to an unpredictable
  address in VRAM".
* https://www.nesdev.org/wiki/PPU_signals says that the palette answers `v` only if the
  address on the bus selects it.
* https://github.com/100thCoin/AccuracyCoin/blob/725a87f0/AccuracyCoin.asm#L2649 and the
  timeline from #L2792 give the owner of the bus and the strobe. -/
@[noinline] private def finishStore (s : State) (value : UInt8) (bgClock : Bool) : State :=
  let s := { s with storing := none }
  if renderLine s && rendering s then
    let cart := Cartridge.ppuWrite s.cart s.pixels.fetchAddr value
    stepBoth (renderTick { s with cart } bgClock) bgClock
  else
    let s := store s value
    if renderLine s then renderTick s bgClock else s

/-- The read strobe samples the same pins as the renderer. When the strobe
coincides with address latch enable, the previous data byte feeds the low
address latch. This resolves stable feedback, not analog oscillations.
See https://github.com/100thCoin/AccuracyCoin#2007-stress-test. -/
@[noinline] private def refill (s : State) (bgClock : Bool) : State :=
  if !renderLine s || !rendering s then
    let addr := s.v &&& 0x3fff
    let (buffer, cart) := Cartridge.ppuFetch s.cart (if addr >= 0x3f00 then addr - 0x1000 else addr)
    let delta := if s.ctrl &&& 4 == 0 then 1 else 32
    let s := presentV { s with buffer, cart, v := (s.v + delta) &&& 0x7fff }
    if renderLine s then renderTick s bgClock else s
  else
    -- A coincident data dot and refill sample one bus transfer. Both
    -- consumers must see the mapping from before the renderer's fetch.
    let cart := s.cart
    let oldAddr := s.pixels.fetchAddr
    let s := renderTick s bgClock
    let addr := s.pixels.fetchAddr
    let s := if s.dot &&& 1 != 0 then
        let low := (Cartridge.ppuRead s.cart oldAddr).toNat
        { s with pixels := { s.pixels with fetchAddr := (addr &&& 0x3f00) ||| low } }
      else s
    let (buffer, cart) := if s.dot &&& 1 != 0 || s.dot == 0 then
        -- An address or idle dot has no renderer read. Keep the address
        -- edges it already presented to the cartridge, including MMC3 A12.
        Cartridge.ppuFetch s.cart s.pixels.fetchAddr
      else (Cartridge.ppuRead cart s.pixels.fetchAddr, s.cart)
    stepBoth { s with buffer, cart } bgClock

/-- The refresh reads one byte in two dots. It starts where the CPU left the address. -/
@[noinline] def refreshSprites (s : State) : State :=
  if s.dot != 0 && s.dot &&& 1 == 0 then { s with oamAddr := (s.oamAddr + 1) &&& 255 } else s

/-- One dot, including blanking, internal transfer delays and rendering memory accesses. -/
def tick (s : State) : State :=
  let s := if s.dot < 339 then advanceDot s else lineEnd s
  let s := if s.dot == 1 then flags s else s
  let bgClock := rendering s
  let s := if s.cycles == s.maskAt then applyMask s else s
  let s := if s.cycles == s.refillAt then
      match s.storing with
      | some value => finishStore s value bgClock
      | none => refill s bgClock
    else if renderLine s then renderTick s bgClock
    else if s.scanline == 240 && s.dot == 0 then presentV s
    else s
  let s := if s.region.refreshes s.scanline then refreshSprites s else s
  if s.cycles == s.addrAt then applyAddress s else s

end Lemurs.NES.PPU
