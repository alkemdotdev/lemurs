import Lemurs.NES.PPU

/-! Synthetic OAM port reads, address realignment and shared row refresh. -/
namespace Lemurs.NES.PPU.OAMTests

private def active : State := { cart := {}, mask := 0x18 }

-- On a rendered line, $2004 advances the object index and resets its byte
-- counter. An ordinary OAM write instead advances just one byte.
#guard
  let s := { active with oamAddr := 1, scanline := 261, dot := 321 }
  let a := cpuWrite s 0x2004 0x77
  let b := cpuWrite { s with mask := 0 } 0x2004 0x77
  a.oamAddr == 4 && a.oam[1]! == 0 && b.oamAddr == 2 && b.oam[1]! == 0x77

-- Rejecting Y realigns after adding four. Rejecting X realigns after
-- adding one, and moving backward within the row is not a counter wrap.
#guard
  let start := { active with dot := 66, oamAddr := 9, oamData := 255 }
  let y := evalSpriteTick start
  let x := evalSpriteTick { start with pixels.used := 7 }
  let hit := evalSpriteTick { start with pixels.used := 7, oamData := 0 }
  y.oamAddr == 12 && y.pixels.used == 0 &&
    x.oamAddr == 8 && !x.pixels.evalDone && x.pixels.used == 8 &&
    hit.oamAddr == 10 && hit.pixels.used == 8

-- When a ninth Y matches, all four readback slots still see secondary byte zero.
#guard
  let sec := (ByteArray.mk #[1, 2, 3, 4]).copySlice 0 active.pixels.secondary 0 4
  let s := { active with dot := 130, pixels.used := 32, pixels.secondary := sec }
  let a := evalSpriteTick s
  let b := tick (tick a)
  let c := tick (tick b)
  let d := tick (tick c)
  [a,b,c,d].all (fun q => q.oamData == 1) && d.pixels.evalDone && d.oamAddr == 4

private def refresh (src dst : Nat) : Bool :=
  let oam := ByteArray.mk ((Array.range 256).map Nat.toUInt8)
  let sec := ByteArray.mk ((Array.range 32).map Nat.toUInt8)
  let s := { active with dot := 2 * dst - 1, oam, pixels.secondary := sec, maskAt := 1 }
  let off := tick s
  let blank := cpuWrite { off with scanline := 241 } 0x2003 (8 * src).toUInt8
  let on := tick (tick (cpuWrite blank 0x2001 0x18))
  let t := tick { on with scanline := 261, dot := 0 }
  !rendering off && rendering on && on.oam == oam &&
    t.pixels.secondary[dst]! == sec[src]! &&
    (List.range 256).all fun i =>
      t.oam[i]! == oam[if i / 8 == dst then 8 * src + (i % 8) else i]!

-- Changing OAMADDR during blanking chooses the source, even when it is
-- above the frozen destination. No byte outside that row should change.
#guard refresh 1 17 && refresh 20 5 && refresh 0 3 && refresh 6 6

end Lemurs.NES.PPU.OAMTests
