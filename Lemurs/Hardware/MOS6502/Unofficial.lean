import Lemurs.Hardware.MOS6502.Execute

/-! Undocumented NMOS opcodes, including the deterministic choices in SingleStepTests/65x02 v1.
See https://www.masswerk.at/6502/6502_instruction_set.html for the chip-dependent cases. -/
namespace Lemurs.Hardware.MOS6502

private def writeA (r : Registers) (a : UInt8) : Registers :=
  { r with a, p := withNZ r.p a }

/-- Each pair shares the RMW bus cycles. RRA consumes the carry from ROR. -/
private def compound (v : Variant) (b : RdyBus α) (op : UInt8) (kind : Rmw) : Run α Unit := do
  let mode : Mode := match op &&& 0x1f with
    | 0x03 => .indX
    | 0x07 => .zp
    | 0x0f => .abs
    | 0x13 => .indY
    | 0x17 => .zpX
    | 0x1b => .absY
    | _ => .absX  -- $1F
  let d ← rmw b mode kind
  modifyCPU fun r ↦ match kind with
    | .asl => writeA r (r.a ||| d)   -- SLO
    | .rol => writeA r (r.a &&& d)   -- RLA
    | .lsr => writeA r (r.a ^^^ d)   -- SRE
    | .ror => adc v r d              -- RRA
    | .dec => compareReg r r.a d     -- DCP
    | .inc => sbc v r d              -- ISC

/-- ARR takes N, Z and V from the uncorrected rotation, even in decimal mode. -/
private def arr (v : Variant) (r : Registers) (d : UInt8) : Registers :=
  let masked := r.a &&& d
  let rot := (masked >>> 1) ||| ((r.p &&& 1) <<< 7)
  let p := setFlag (withNZ r.p rot) 0x40 ((masked ^^^ rot) &&& 0x40 != 0)
  if v == .nmos && r.p &&& 8 != 0 then
    let low := if (masked &&& 15) + (masked &&& 1) > 5 then
        (rot &&& 0xf0) ||| ((rot + 6) &&& 15)
      else rot
    -- The high digit plus its low bit exceeds five exactly when the digit is at least five.
    let carry := masked >= 0x50
    { r with a := if carry then low + 0x60 else low, p := setFlag p 1 carry }
  else
    { r with a := rot, p := setFlag p 1 (rot &&& 0x40 != 0) }

private def immediate (b : Bus α) (f : Registers → UInt8 → Registers) : Run α Unit := do
  let d ← fetch b
  modifyCPU fun r ↦ f r d

private def anc (r : Registers) (d : UInt8) : Registers :=
  let a := r.a &&& d
  writeA { r with p := setFlag r.p 1 (a >= 0x80) } a

private def alr (r : Registers) (d : UInt8) : Registers :=
  let masked := r.a &&& d
  writeA { r with p := setFlag r.p 1 (masked &&& 1 != 0) } (masked >>> 1)

private def axs (r : Registers) (d : UInt8) : Registers :=
  let lhs := r.a &&& r.x
  { compareReg r lhs d with x := lhs - d }

private def lax (b : RdyBus α) (mode : Mode) : Run α Unit := do
  let d ← operand b mode
  modifyCPU fun r ↦ { writeA r d with x := d }

private def las (b : RdyBus α) : Run α Unit := do
  let d ← operand b .absY
  modifyCPU fun r ↦
    let value := r.sp &&& d
    { writeA r value with x := value, sp := value }

private def sax (b : RdyBus α) (mode : Mode) : Run α Unit := do
  let addr ← address b mode true
  let r := (← get).cpu
  writeCycle b addr (r.a &&& r.x)

/-- AHX, TAS, SHY and SHX use the original high byte plus one as a mask.
On a page crossing the stored byte also replaces the address high byte in this profile. -/
private def storeHigh (b : RdyBus α) (op : UInt8) : Run α Unit := do
  let base ← if op == 0x93 then do zeroPageWord b (← fetch b) else absolute b
  let r := (← get).cpu
  let index := if op == 0x9c then r.x else r.y
  let target := base + index.toUInt16
  let provisional := wrongPage base target
  let source := match op with
    | 0x9c => r.y
    | 0x9e => r.x
    | _ => r.a &&& r.x
  let data := source &&& ((base >>> 8).toUInt8 + 1)
  let addr := if target == provisional then target else
    (data.toUInt16 <<< 8) ||| (target &&& 0xff)
  -- When RDY stalls this read the high-byte mask still affects the address,
  -- but the final write drives the raw source byte (perfect6502).
  let stalled ← dummyRead b provisional addr
  if op == 0x9b then modifyCPU fun cpu ↦ { cpu with sp := source }
  writeCycle b addr (if stalled then source else data)

/-- KIL never retires. Observe the first 11 reads (including the fetch) as in v1, then stop. -/
private def jam (b : Bus α) : Run α Unit := do
  implied b
  discard <| readCycle b 0xffff
  discard <| readCycle b 0xfffe
  discard <| readCycle b 0xfffe
  for _ in [:6] do discard <| readCycle b 0xffff
  modify fun m ↦ { m with jammed := true }

/-- Decode an already fetched byte. Only the 105 undocumented opcodes have a handler here. -/
def unofficial? (v : Variant) (b : RdyBus α) (op : UInt8) (lxaMask : UInt8 := 0xee) : Option (Run α Unit) :=
  match op with
  | 0x03 | 0x07 | 0x0f | 0x13 | 0x17 | 0x1b | 0x1f => some (compound v b op .asl)
  | 0x23 | 0x27 | 0x2f | 0x33 | 0x37 | 0x3b | 0x3f => some (compound v b op .rol)
  | 0x43 | 0x47 | 0x4f | 0x53 | 0x57 | 0x5b | 0x5f => some (compound v b op .lsr)
  | 0x63 | 0x67 | 0x6f | 0x73 | 0x77 | 0x7b | 0x7f => some (compound v b op .ror)
  | 0xc3 | 0xc7 | 0xcf | 0xd3 | 0xd7 | 0xdb | 0xdf => some (compound v b op .dec)
  | 0xe3 | 0xe7 | 0xef | 0xf3 | 0xf7 | 0xfb | 0xff => some (compound v b op .inc)
  | 0x0b | 0x2b => some (immediate b anc)
  | 0x4b => some (immediate b alr)
  | 0x6b => some (immediate b (arr v))
  | 0xcb => some (immediate b axs)
  | 0xeb => some (immediate b (sbc v))
  -- SingleStepTests uses $EE for ANE and LXA. Actual LXA masks vary by chip.
  | 0x8b => some (immediate b fun r d ↦ writeA r ((r.a ||| 0xee) &&& r.x &&& d))
  | 0xab => some (immediate b fun r d ↦
      let value := (r.a ||| lxaMask) &&& d
      { writeA r value with x := value })
  | 0xa3 => some (lax b .indX)
  | 0xa7 => some (lax b .zp)
  | 0xaf => some (lax b .abs)
  | 0xb3 => some (lax b .indY)
  | 0xb7 => some (lax b .zpY)
  | 0xbf => some (lax b .absY)
  | 0xbb => some (las b)
  | 0x83 => some (sax b .indX)
  | 0x87 => some (sax b .zp)
  | 0x8f => some (sax b .abs)
  | 0x97 => some (sax b .zpY)
  | 0x93 | 0x9b | 0x9c | 0x9e | 0x9f => some (storeHigh b op)
  -- Even NOPs read their operands, including the dummy read on a page crossing.
  | 0x1a | 0x3a | 0x5a | 0x7a | 0xda | 0xfa => some (implied b)
  | 0x80 | 0x82 | 0x89 | 0xc2 | 0xe2 => some (discard (operand b .imm))
  | 0x04 | 0x44 | 0x64 => some (discard (operand b .zp))
  | 0x14 | 0x34 | 0x54 | 0x74 | 0xd4 | 0xf4 => some (discard (operand b .zpX))
  | 0x0c => some (discard (operand b .abs))
  | 0x1c | 0x3c | 0x5c | 0x7c | 0xdc | 0xfc => some (discard (operand b .absX))
  | 0x02 | 0x12 | 0x22 | 0x32 | 0x42 | 0x52
  | 0x62 | 0x72 | 0x92 | 0xb2 | 0xd2 | 0xf2 => some (jam b)
  | _ => none

end Lemurs.Hardware.MOS6502
