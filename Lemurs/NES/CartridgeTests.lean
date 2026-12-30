import Lemurs.NES.Cartridge

/-! Synthetic cartridge images and bus transactions. No external ROMs required. -/
namespace Lemurs.NES.Cartridge.Tests

/-- Mark each 8 KiB PRG and 1 KiB CHR bank at both ends with its index. -/
private def tagged (count size : Nat) : ByteArray := Id.run do
  let mut data : ByteArray := ⟨Array.replicate (count * size) 0⟩
  for i in [:count] do
    data := data.set! (i * size) i.toUInt8
    data := data.set! ((i+1) * size - 1) i.toUInt8
  return data

private def image (prg chr flags : UInt8) : ByteArray :=
  let header : ByteArray := ⟨#[0x4e, 0x45, 0x53, 0x1a, prg, chr, flags, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩
  let trainer := if flags &&& 4 == 0 then ByteArray.empty else tagged 2 256
  header ++ trainer ++ tagged (prg.toNat * 2) 8192 ++ tagged (chr.toNat * 8) 1024

private def rejects (rom : ByteArray) : Bool :=
  match parse rom with
  | .error _ => true
  | .ok _ => false

private def malformed : Bool :=
  let r := image 2 1 0
  let n := r.set! 7 8
  [r.extract 0 15, r.set! 3 0, r.extract 0 (r.size-1), r.push 0, r.set! 6 4,
   r.set! 6 0x10, r.set! 7 1, r.set! 9 1, r.set! 15 1, n.set! 8 1, n.set! 9 1,
   n.set! 6 2, n.set! 10 0x70, n.set! 12 4, n.set! 13 1, n.set! 15 64,
   n.set! 10 8, n.set! 11 7, n.set! 12 1, n.set! 14 1, (image 2 0 0).set! 7 8,
   image 0 1 0, image 3 1 0, image 1 2 0, image 1 1 0x40,
   ((image 2 1 0x40).set! 7 8).set! 8 0x10].all rejects

#guard malformed

private def cpuBanks (c : State) : List UInt8 :=
  [0x8000, 0xbfff, 0xc000, 0xffff].map (fun a => cpuRead c a 0xee)

private def chrBanks (c : State) : List UInt8 :=
  [0, 0x07ff, 0x800, 0x0fff, 0x1000, 0x17ff, 0x1800, 0x1fff].map (ppuRead c)

private def nrom : Bool := Id.run do
  let .ok a := parse (image 1 1 4) | return false
  let .ok b := parseWith .compatibility (image 2 0 0) | return false
  let .ok stock := parse (image 2 0 0) | return false
  let b := cpuWrite (ppuWrite b 0x1fff 0xaa) 0x7fff 0x65
  return cpuBanks (cpuWrite a 0x8000 9) == [0, 1, 0, 1] &&
    cpuRead (cpuWrite stock 0x6000 1) 0x6000 0xaa == 0xaa &&
    cpuRead a 0x71ff 0 == 1 && cpuRead a 0x7200 0 == 0 &&
    cpuRead a 0x5fff 9 == 9 && cpuRead b 0x7fff 0 == 0x65 &&
    cpuBanks b == [0, 1, 2, 3] && ppuRead b 0x1fff == 0xaa &&
    chrBanks (ppuWrite a 0 9) == [0, 1, 2, 3, 4, 5, 6, 7]

#guard nrom

private def nes2 : Bool := Id.run do
  -- Exponent encoding: 2^14 bytes of PRG, 2^13 bytes of CHR.
  let r := ((((image 1 1 0).set! 7 8).set! 4 56).set! 5 52).set! 9 0xff
  let .ok a := parseWith .compatibility r | return false
  let .ok b := parse (((image 1 0 0).set! 7 8).set! 11 7) | return false
  let .ok d := parse ((r.set! 6 2).set! 10 0x50) | return false
  return a.wram.isEmpty && cpuRead (cpuWrite a 0x6000 5) 0x6000 9 == 9 &&
    cpuBanks a == [0, 1, 0, 1] && ppuRead a 0x1fff == 7 &&
    ppuRead (ppuWrite b 0x811 5) 0x811 == 5 &&
    d.wram.size == 2048 && cpuRead (cpuWrite d 0x60aa 7) 0x78aa 0 == 7

#guard nes2

private def cnrom : Bool := Id.run do
  let r := image 1 4 0x31
  let .ok stock := parse r | return false
  let .ok compat := parseWith .compatibility r | return false
  let .ok explicit := parse (r.set! 8 1) | return false
  let .ok unlocked := parse ((r.set! 7 8).set! 8 0x10) | return false
  let .ok wired := parse ((r.set! 7 8).set! 8 0x20) | return false
  let readBack := fun c => cpuRead (cpuWrite c 0x6000 0x72) 0x6000 0x99
  let bank := fun c => ppuRead (cpuWrite c 0xffff 3) 0
  return readBack stock == 0x99 && readBack compat == 0x72 && readBack explicit == 0x72 &&
    bank stock == 8 && bank wired == 8 && bank unlocked == 24 &&
    ppuRead (ppuWrite (cpuWrite unlocked 0x8000 6) 0 9) 0 == 16

#guard cnrom

private def nametables (c : State) : List UInt8 :=
  let c := ppuWrite (ppuWrite (ppuWrite (ppuWrite c 0x2001 1) 0x2401 2) 0x2801 3) 0x2c01 4
  [0x3001, 0x2401, 0x3801, 0x2c01].map (ppuRead c)

private def mirroring : Bool := Id.run do
  let .ok a := parse (image 2 1 0x41) | return false
  let .ok b := parse (image 2 1 0x48) | return false
  let .ok d := parse (((image 2 1 0x41).set! 7 8).set! 8 0x20) | return false
  let h := cpuWrite a 0xbffe 1
  return nametables a == [3, 4, 3, 4] && nametables h == [2, 2, 4, 4] &&
    nametables (cpuWrite h 0xa000 0) == [3, 4, 3, 4] &&
    nametables (cpuWrite b 0xa000 0) == [1, 2, 3, 4] &&
    nametables (cpuWrite d 0xa000 1) == [3, 4, 3, 4] &&
    ppuRead (ppuWrite a 0x3f00 3) 0x2f00 == 0

#guard mirroring

private def bankWrite (c : State) (reg value : UInt8) : State :=
  cpuWrite (cpuWrite c 0x9ffe reg) 0x9fff value

private def mmc3Banks : Bool := Id.run do
  let .ok c := parse (image 4 2 0x40) | return false
  let c := bankWrite (bankWrite c 6 0xc3) 7 0x0c
  let d := bankWrite (bankWrite (bankWrite c 0 9) 1 13) 2 15
  let d := bankWrite (bankWrite (bankWrite d 3 2) 4 3) 5 4
  let inverted := cpuWrite d 0x8000 0xc0
  let .ok ram := parse (image 2 0 0x40) | return false
  let ram := ppuWrite (bankWrite ram 5 0) 0x1dbe 77
  return cpuBanks c == [3, 4, 6, 7] && cpuBanks inverted == [6, 4, 3, 7] &&
    chrBanks d == [8, 9, 12, 13, 15, 2, 3, 4] &&
    chrBanks inverted == [15, 2, 3, 4, 8, 9, 12, 13] &&
    ppuRead ram 0x1be == 77 && ppuRead (bankWrite ram 5 1) 0x1dbe == 0

#guard mmc3Banks

private def protection : Bool := Id.run do
  let .ok c := parse (image 2 1 0x40) | return false
  let locked := cpuWrite (cpuWrite c 0x6000 9) 0xbfff 0xc0
  let off := cpuWrite (cpuWrite locked 0x6000 7) 0xa001 0
  let on := cpuWrite (cpuWrite off 0x6000 8) 0xa001 0x80
  return cpuRead locked 0x6000 0 == 9 && cpuRead off 0x6000 3 == 3 &&
    cpuRead on 0x6000 0 == 9 && cpuRead (cpuWrite on 0x6000 5) 0x6000 0 == 5

#guard protection

private def edge (c : State) (dot : Nat) : State :=
  observe (observe c 0x2000 (dot-9)) 0x1000 dot

private def filter : Bool :=
  let c := cpuWrite { mapper := 4 } 0xe001 0
  let short := observe c 0x1000 8
  let falling := observe short 0x2000 11
  let shifted := { falling with m2Phase := 1 }
  !irq short && !irq (observe short 0x1000 80) &&
    !irq (observe falling 0x1000 17) && irq (observe (observe falling 0 16) 0x3000 18) &&
    !irq (observe shifted 0x1000 18) && irq (observe shifted 0x1000 19) &&
    !irq (edge (cpuWrite {} 0xe001 0) 30)

#guard filter

private def interrupts : Bool :=
  let start := cpuWrite { mapper := 4 } 0xc000 2
  let first := edge start 9
  let second := edge (cpuWrite first 0xe001 0) 21
  let pending := edge second 33
  let cleared := cpuWrite pending 0xfffe 0xff
  let reload := cpuWrite (cpuWrite second 0xdfff 0) 0xc000 3
  let zero := cpuWrite (cpuWrite cleared 0xc000 0) 0xffff 0
  first.counter == 2 && second.counter == 1 && !irq second && irq pending &&
    irq (edge pending 45) && irq (softReset pending) && !irq cleared &&
    !irq (edge cleared 45) && (edge reload 33).counter == 3 && !irq (edge reload 33) &&
    !irq zero && irq (edge zero 45) && !irq (cpuWrite (edge zero 45) 0xe000 0)

#guard interrupts

end Lemurs.NES.Cartridge.Tests
