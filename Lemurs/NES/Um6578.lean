import Lemurs.NES.APU
import Lemurs.NES.Boards.Um6578
import Lemurs.NES.PPU

/-!
# The UM6578, a famiclone with an enhanced mode

UMC's UM6578 and its predecessor UM6576 hold a whole console. Novatek sold the chip as
NT6578 and Sino Wealth as SH6578. It starts like a Famicom. After $65 and $76 to $4031,
it has these new abilities.

| | Famicom | Enhanced mode |
| --- | --- | --- |
| RAM of the CPU | 2 KiB with mirrors | 8 KiB, and 2 KiB at $5000 |
| Video RAM | 2 KiB and the cartridge | 10 KiB at $0000, and up to 32 KiB at $8000 |
| Name tables | 32 × 30 tiles and their attributes | 32 × 32 words of 16 bits |
| Background | 4 colors in a tile | 4 or 16 colors in a tile |
| Palette | 32 entries behind the PPU | 64 entries at $2040 |
| Transfers | sprites | sprites, CPU to CPU and CPU to video RAM |
| Timer | none | $4034, counts cycles or lines |

`Boards/Um6578.lean` describes the lock and the banks. This file has the rest, and
`Console.lean` connects it to the CPU.

Sources, by the letters that the comments below use:

* W: https://www.nesdev.org/wiki/UM6576/UM6578
* S: https://github.com/freem/colortest-sh6578/blob/main/sh6578.inc, a register list in
  the public domain. It quotes the data sheet of the SH6578 and UMC's own notes.
* M: MAME's `nintendo/nes_sh6578.cpp` and `video/ppu2c0x_sh6578.cpp`, BSD-3-Clause, by
  David Haywood. Facts only.
* P: inferred from the program of City Patrolman, the one image that we have.

The keyboard, the mouse, the printer and the clock chip are missing.
-/
namespace Lemurs.NES.Um6578
open PPU

@[inline] def register (c : Cartridge.State) (i : Nat) : UInt32 := c.regs[i]!

/-- Whether the program has unlocked the enhanced mode. -/
@[inline] def enhanced (c : Cartridge.State) : Bool := register c Boards.Um6578.enhanced != 0

/-! ## Memories -/

/-- The place of a pattern RAM byte that the video chip sees at $8000. -/
private def patternPlace (c : Cartridge.State) (a : Nat) : Nat :=
  ((register c Boards.Um6578.patternBank).toNat <<< 15 ||| (a &&& 0x7fff)) % c.chrRam.size

/-- The 64 KiB of the video bus. Nothing answers from $2800 to $7FFF (W). The low address
byte then stays on the bus, as in an ordinary console. That is an assumption. -/
def videoRead (c : Cartridge.State) (a : Nat) : UInt8 :=
  if a < Boards.Um6578.videoRam then c.inner[a]!
  else if a < 0x8000 || c.chrRam.isEmpty then a.toUInt8
  else c.chrRam[patternPlace c a]!

def videoWrite (c : Cartridge.State) (a : Nat) (v : UInt8) : Cartridge.State :=
  if a < Boards.Um6578.videoRam then { c with inner := c.inner.set! a v }
  else if a < 0x8000 || c.chrRam.isEmpty then c
  else { c with chrRam := c.chrRam.set! (patternPlace c a) v }

/-- Where the CPU's RAM from $0800 to $1FFF lies in the RAM on the chip. -/
private def ramPlace (a : Nat) : Nat := Boards.Um6578.videoRam + (a - 0x800)

/-- One byte of the 1 MiB behind the program banks, which a transfer addresses without
them. Lines above A19 come from the board. -/
def romRead (c : Cartridge.State) (place : Nat) : UInt8 :=
  if register c Boards.Um6578.hasDram != 0 && place ≥ 0x80000 then
    if c.wram.isEmpty then 0 else c.wram[(place - 0x80000) % c.wram.size]!
  else c.prg[(place ||| (register c Boards.Um6578.outer).toNat <<< 20) % c.prg.size]!

/-! ## The background -/

/-- The word in the name table for a scroll position. Four tables of 2 KiB start at
$0000, or a single one at $2000 repeats in both directions (W). -/
def nameAddress (select : UInt8) (v : Nat) : Nat :=
  ((v &&& 0x3ff) <<< 1) ||| if select &&& 1 != 0 then 0x2000 else (v &&& 0xc00) <<< 1

/-- Color numbers of eight pixels from left to right, the first in the top byte. Opaque
pixels also set bit 7.

A word holds the tile in its low 12 bits, which are lines A4 to A15 of the pattern. The
top 4 bits choose the palette, or the top 2 bits for tiles with 16 colors (S, M). Those
tiles ignore the lowest bit of their number. Planes 2 and 3 follow planes 0 and 1 (W). -/
def pixels (c : Cartridge.State) (select : UInt8) (v : Nat) : UInt64 :=
  let name := nameAddress select v
  let word := (videoRead c name).toNat ||| (videoRead c (name + 1)).toNat <<< 8
  let deep := select &&& 0x80 != 0
  let first := ((word &&& if deep then 0xffe else 0xfff) <<< 4) ||| ((v >>> 12) &&& 7)
  let planes := (List.range (if deep then 4 else 2)).map fun i ↦
    (videoRead c (first + 8 * i)).toNat <<< i
  let colors := if deep then (word >>> 14) <<< 4 else (word >>> 12) <<< 2
  (List.range 8).foldl (init := 0) fun lanes x ↦
    let color := planes.zipIdx.foldl (init := 0) fun sum (plane, i) ↦
      sum ||| ((plane >>> (7 - x)) &&& (1 <<< i))
    let lane := if color == 0 then 0 else 0x80 ||| colors ||| color
    (lanes <<< 8) ||| lane.toUInt64

/-- As on an NES, but line A15 of the longer address stays. -/
def incX (v : Nat) : Nat := if v &&& 31 == 31 then (v &&& 0xffe0) ^^^ 0x400 else v + 1

/-- Coarse Y wraps at row 31 with a name table toggle, because a table has 32 rows (M). -/
def incY (v : Nat) : Nat :=
  if v &&& 0x7000 != 0x7000 then v + 0x1000
  else if v &&& 0x3e0 == 0x3e0 then (v &&& 0x0c1f) ^^^ 0x800
  else (v &&& 0x0fff) + 32

def chip (s : PPU.State) : State := s.cart.parts.um6578

private def onChip (s : PPU.State) (f : State → State) : PPU.State :=
  { s with cart.parts.um6578 := f (chip s) }

/-- A clock of the CPU. -/
def tick (s : PPU.State) : PPU.State := onChip s (·.tick false)

/-- Shift out a pixel, and fetch a tile on every eighth dot. Nobody has documented the
order of the fetches. This model makes all of them on the last dot of a tile. -/
private def backgroundTick (s : PPU.State) (clock : Bool) : PPU.State :=
  if !clock then s else
  let s := onChip s fun u ↦
    { u with shown := (u.shown <<< 8) ||| (u.next >>> 56), next := u.next <<< 8 }
  if s.dot &&& 7 != 0 then s else
  let next := pixels s.cart (chip s).select s.v
  let v := incX s.v
  onChip { s with v := if s.dot == 256 then incY v else v } ({ · with next })

/-- Transparent pixels show color 0 of the whole palette, as on an NES. W calls the format
the same. M shows color 0 of the tile's own palette instead. City Patrolman looks the same
either way, so this is open. -/
private def visiblePixel (s : PPU.State) : PPU.State :=
  let p := s.pixels
  let left := s.dot <= 8
  let bg := if s.mask &&& 8 == 0 || (left && s.mask &&& 2 == 0) then 0
    else ((chip s).shown >>> (56 - 8 * s.fineX).toUInt64).toNat &&& 0xff
  let early := s.dot == 1 && afterShort s
  let sp := if s.mask &&& 16 == 0 || (left && s.mask &&& 4 == 0) then 0 else spritePixel p early
  let hit := sp &&& 0x40 != 0 && bg != 0 && s.dot != 256
  let index := if sp != 0 && (bg == 0 || sp &&& 0x20 == 0) then sp &&& 31 else bg &&& 63
  outputPixel { s with pixels := { shiftSprites p early with hitPending := hit } } index

/-- The tile number gives lines A4 to A11 of a sprite's pattern, and $2008 gives A12 and
A13 (W). So bit 3 of $2000 has no say. Neither has the lowest bit of a tall sprite's
number, which is open, because M still adds $1000 for it. -/
private def fetchSprite (s : PPU.State) (clock : Bool) : PPU.State :=
  let s := fetchSpriteTick s clock
  if (s.dot - 1) &&& 5 != 4 then s else
  let bank := ((chip s).select.toNat &&& 0x0c) <<< 10
  { s with pixels.fetchAddr := bank ||| (s.pixels.fetchAddr &&& 0xfff) }

/-- The dots of a line, as in `PPU.renderTick`. The sprites work like those of an NES. -/
private def renderTick (s : PPU.State) (clock : Bool) : PPU.State :=
  let s := if s.pixels.hitPending then
      { s with status := s.status ||| 0x40, pixels.hitPending := false } else s
  let fetches := (s.dot != 0 && s.dot <= 256) || (s.dot >= 321 && s.dot <= 336)
  if !rendering s then
    let s := if fetches then backgroundTick s clock else s
    let s := if s.pixels.oam2Inc then { s with pixels := stepSecondary s.pixels } else s
    if s.scanline < 240 && s.dot != 0 && s.dot <= 256 then
      outputPixel { s with pixels := blankSprites s.pixels } 0
    else s
  else if s.dot == 0 then spriteIdle s
  else if s.dot <= 256 then
    let s := if s.scanline < 240 then visiblePixel s else s
    backgroundTick (evalSpriteTick s) clock
  else if s.dot <= 320 then
    let s := if s.scanline == s.region.preRenderLine && s.dot >= 280 && s.dot <= 304 then
        { s with v := (s.v &&& 0x041f) ||| (s.t &&& 0x7be0) } else s
    fetchSprite s clock
  else if fetches then backgroundTick (spriteIdle s) clock
  else spriteIdle s

/-- The dot on which a line counts for the timer. W calls the source "Scanline" and S
"hblank", which begins after the last pixel. -/
def lineDot : Nat := 257

/-- One dot of the video chip in the enhanced mode, as in `PPU.tick`. -/
def dot (s : PPU.State) : PPU.State :=
  let s := if s.dot < 339 then advanceDot s else lineEnd s
  let s := if s.dot == 1 then flags s else s
  let clock := rendering s
  let s := if s.cycles == s.maskAt then applyMask s else s
  let s := if renderLine s then renderTick s clock else s
  let s := if s.region.refreshes s.scanline then refreshSprites s else s
  let s := if s.dot == lineDot then onChip s (·.tick true) else s
  if s.cycles == s.addrAt then { s with v := s.pendingAddr } else s

/-! ## Registers -/

private def advance (s : PPU.State) : PPU.State :=
  if rendering s && renderLine s then { s with v := incY (incX s.v) }
  else { s with v := (s.v + if s.ctrl &&& 4 == 0 then 1 else 32) &&& 0xffff }

/-- $2000 to $2007 work as on an NES (W). The address has 16 bits, and the palette is not
behind it. A read during rendering fills the buffer at once, which is a simplification. -/
private def readPort (s : PPU.State) (a : Nat) : UInt8 × PPU.State :=
  if a != 0x2007 then PPU.cpuRead s a else
  let value := s.buffer
  (value, advance (drive { s with buffer := videoRead s.cart (s.v &&& 0xffff) } value))

private def writePort (s : PPU.State) (a : Nat) (v : UInt8) : PPU.State :=
  match a with
  | 0x2006 =>
    let s := drive s v
    if s.w then
      let t := (s.t &&& 0xff00) ||| v.toNat
      { s with t, pendingAddr := t, addrAt := s.cycles + 2, w := false }
    else { s with t := (s.t &&& 255) ||| (v.toNat <<< 8), w := true }
  | 0x2007 =>
    let s := drive s v
    advance { s with cart := videoWrite s.cart (s.v &&& 0xffff) v }
  | _ => PPU.cpuWrite s a v

private def high (w : UInt16) (v : UInt8) : UInt16 := (w &&& (0xff : UInt16)) ||| (v.toUInt16 <<< 8)
private def low (w : UInt16) (v : UInt8) : UInt16 := (w &&& (0xff00 : UInt16)) ||| v.toUInt16

/-- The registers from $4020 to $404F, or none where the board or nobody answers. W calls
$4032 and $4034 writable. S leaves that open, and City Patrolman reads $4032 to change
one bit of it, so both answer here. -/
private def readChip (u : State) (a : Nat) : Option UInt8 :=
  let t := u.transfer
  match a with
  | 0x4026 => some u.lines
  | 0x4032 => some u.mask
  | 0x4033 => some u.pending
  | 0x4034 => some u.timer.control
  | 0x4036 => some u.timer.count
  | 0x4048 => some ((t.control &&& 0x7f) ||| if t.running then 0x80 else 0)
  | 0x4049 => some t.page
  | 0x404a => some t.source.toUInt8 | 0x404b => some (t.source >>> 8).toUInt8
  | 0x404c => some t.target.toUInt8 | 0x404d => some (t.target >>> 8).toUInt8
  | 0x404e => some t.length.toUInt8 | 0x404f => some (t.length >>> 8).toUInt8
  | _ => none

private def writeChip (u : State) (a : Nat) (v : UInt8) : State :=
  let t := u.transfer
  match a with
  | 0x4020 => { u with timing := v }
  | 0x4026 => { u with lines := v }
  -- A 1 also acknowledges an interrupt that waits (W).
  | 0x4032 => { u with mask := v, pending := u.pending &&& ~~~v }
  | 0x4034 => { u with timer.control := v }
  | 0x4035 => { u with timer := { u.timer with preset := v, count := v, divider := 0 } }
  | 0x4048 => { u with transfer := { t with control := v, running := v &&& 0x80 != 0, done := 0 } }
  | 0x4049 => { u with transfer.page := v }
  | 0x404a => { u with transfer.source := low t.source v }
  | 0x404b => { u with transfer.source := high t.source v }
  | 0x404c => { u with transfer.target := low t.target v }
  | 0x404d => { u with transfer.target := high t.target v }
  | 0x404e => { u with transfer.length := low t.length v }
  | 0x404f => { u with transfer.length := high t.length v }
  | _ => u

/-- What answers the CPU from $0800 up, apart from the sound chip and the controllers. -/
def cpuRead (s : PPU.State) (a : Nat) (openBus : UInt8) (cycle : Nat) : UInt8 × PPU.State :=
  if a < 0x2000 then (s.cart.inner[ramPlace a]!, s)
  else if a < 0x2008 then readPort s a
  else if a < 0x4000 then
    (if 0x2040 ≤ a && a < 0x2080 then s.palette[a - 0x2040]! else openBus, s)
  else
    let (board, cart) := Cartridge.cpuFetch s.cart a openBus cycle.toUInt32
    ((readChip (chip s) a).getD board, { s with cart })

/-- The board sees every write from $4018 up. -/
def cpuWrite (s : PPU.State) (a : Nat) (v : UInt8) (cycle : Nat) : PPU.State :=
  if a < 0x2000 then { s with cart.inner := s.cart.inner.set! (ramPlace a) v }
  else if a < 0x2008 then writePort s a v
  else if a == 0x2008 then onChip s ({ · with select := v })
  else if a < 0x4000 then
    if 0x2040 ≤ a && a < 0x2080 then { s with palette := s.palette.set! (a - 0x2040) (v &&& 63) } else s
  else
    let s := onChip s (writeChip · a v)
    { s with cart := Cartridge.cpuWrite s.cart a v cycle.toUInt32 }

/-! ## Sound -/

/-- A write to $4003 or $4007 does not restart the sequencer and the envelope here (W).
`without` is the next state without the write and `with_` the one that an NES reaches. -/
def keepPhase (without with_ : APU.State) (written : UInt16) : APU.State :=
  let keep := fun (old new : APU.Channels.Pulse) ↦ { old with period := new.period }
  match written.toNat with
  | 0x4003 => { with_ with
      channels.pulse1 := keep without.channels.pulse1 with_.channels.pulse1 }
  | 0x4007 => { with_ with
      channels.pulse2 := keep without.channels.pulse2 with_.channels.pulse2 }
  | _ => with_

/-! ## Transfers -/

/-- Where the next byte comes from. Bit 15 of the source selects the program space (W). -/
inductive Place where
  | bus (addr : Nat)
  | rom (place : Nat)

structure Move where
  source : Place
  target : Nat
  /-- The target is on the CPU's bus. -/
  toBus : Bool
  /-- It takes every CPU cycle until the end, and not every second one. -/
  fast : Bool

/-- The next byte, if a transfer can use its bus. Video RAM is free in the vertical blank
and while nothing renders (W). The two choices of $4048 only count while bit 7 of $4020
is set (S). City Patrolman sets that bit before its first transfer. -/
def nextMove (s : PPU.State) : Option Move :=
  let t := (chip s).transfer
  if !t.running then none else
  let control := if (chip s).timing &&& 0x80 != 0 then t.control else 0
  let toBus := control &&& 0x20 != 0
  let blank := s.region.vblankLine ≤ s.scanline && s.scanline < s.region.preRenderLine
  if !toBus && !blank && rendering s then none else
  let from_ := (t.source &&& 0x8000) ||| ((t.source + t.done) &&& 0x7fff)
  let source := if from_ &&& 0x8000 == 0 then .bus from_.toNat
    else .rom ((t.page.toNat &&& 0x1f) <<< 15 ||| (from_.toNat &&& 0x7fff))
  some { source, toBus, target := (t.target + t.done).toNat, fast := control &&& 0x40 != 0 }

/-- A byte has arrived. The length counts one byte less than it moves (S, M, P), and its
top bit means nothing (W). -/
def finishMove (s : PPU.State) : PPU.State :=
  onChip s fun u ↦
    let t := u.transfer
    { u with transfer := { t with done := t.done + 1, running := t.done != t.length &&& 0x7fff } }

/-! ## Reset -/

/-- The program asks for a reset through the board. -/
def wantsReset (s : PPU.State) : Bool := register s.cart Boards.Um6578.wantsReset != 0

/-- The reset pin reaches the whole chip and returns it to the ordinary mode (W). The beam
goes on from its place, which is an assumption. -/
def reset (s : PPU.State) : PPU.State :=
  { PPU.softReset s with
    cart.parts.um6578 := {}, warming := false, scanline := s.scanline, dot := s.dot, odd := s.odd }

end Lemurs.NES.Um6578
