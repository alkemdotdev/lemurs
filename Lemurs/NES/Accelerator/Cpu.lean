import Lemurs.Hardware.MOS6502.Step

/-! Specialize the 2A03 instruction families to a straight-line operation sequence
    per opcode. The generated tests obtain their answers from the Lean interpreter,
    not the code generator. -/
namespace Lemurs.NES.Accelerator

open Lemurs.Hardware.MOS6502
namespace Cpu

private inductive Register where
  | a | x | y | sp

private inductive Read where
  | load (target : Register) | compare (lhs : Register)
  | ora | and | eor | adc | sbc | bit | nop
  | lax | lxa | las | anc | alr | arr | axs | ane

private inductive Source where
  | reg (r : Register) | ax

private inductive Op where
  | read (m : Mode) (kind : Read)
  | write (m : Mode) (src : Source)
  | shift (kind : Rmw)
  | change (m : Mode) (kind : Rmw) (combine : Bool)
  | changeReg (r : Register) (inc : Bool)
  | move (src dst : Register)
  | flag (mask : UInt8) (on : Bool)
  | branch (mask : UInt8) (on : Bool)
  | brk | jsr | rti | rts | jmp | indirect
  | php | plp | pha | pla | nop
  | high (indirect : Bool) (index : Register) (src : Source) (setSp : Bool)
  | jam

private def accumulatorMode (op : UInt8) : Mode :=
  match (op >>> 2) &&& 7 with
  | 0 => .indX | 1 => .zp | 2 => .imm | 3 => .abs
  | 4 => .indY | 5 => .zpX | 6 => .absY | _ => .absX

private def modifyKind (op : UInt8) : Rmw :=
  match op >>> 5 with
  | 0 => .asl | 1 => .rol | 2 => .lsr | 3 => .ror | 6 => .dec | _ => .inc

/-- Decode documented instructions separately so we can compare coverage with
    the interpreter before emitting either half of the opcode space. -/
private def documented (op : UInt8) : Option Op := do
  if op &&& 3 == 1 && op != 0x89 then
    let mode := accumulatorMode op
    if op >>> 5 == 4 then return .write mode (.reg .a)
    return .read mode (match op >>> 5 with
      | 0 => .ora | 1 => .and | 2 => .eor | 3 => .adc
      | 5 => .load .a | 6 => .compare .a | _ => .sbc)
  if op &&& 0x1f == 0x10 then
    let mask := match op >>> 6 with
      | 0 => 0x80 | 1 => 0x40 | 2 => 1 | _ => 2
    return .branch mask (op &&& 0x20 != 0)
  if op &&& 0x07 == 6 && op &&& 0xc0 != 0x80 then
    let mode := match op &&& 0x1f with
      | 6 => Mode.zp | 0x0e => .abs | 0x16 => .zpX | _ => .absX
    return .change mode (modifyKind op) false
  match op with
  | 0x00 => return .brk
  | 0x20 => return .jsr
  | 0x40 => return .rti
  | 0x60 => return .rts
  | 0x4c => return .jmp
  | 0x6c => return .indirect
  | 0x08 => return .php
  | 0x28 => return .plp
  | 0x48 => return .pha
  | 0x68 => return .pla
  | 0x0a | 0x2a | 0x4a | 0x6a => return .shift (modifyKind op)
  | 0x24 | 0x2c => return .read (if op == 0x24 then .zp else .abs) .bit
  | 0x84 => return .write .zp (.reg .y)
  | 0x94 => return .write .zpX (.reg .y)
  | 0x8c => return .write .abs (.reg .y)
  | 0x86 => return .write .zp (.reg .x)
  | 0x96 => return .write .zpY (.reg .x)
  | 0x8e => return .write .abs (.reg .x)
  | 0xa0 | 0xa2 => return .read .imm (.load (if op == 0xa0 then .y else .x))
  | 0xa4 | 0xa6 => return .read .zp (.load (if op == 0xa4 then .y else .x))
  | 0xac | 0xae => return .read .abs (.load (if op == 0xac then .y else .x))
  | 0xb4 => return .read .zpX (.load .y)
  | 0xb6 => return .read .zpY (.load .x)
  | 0xbc => return .read .absX (.load .y)
  | 0xbe => return .read .absY (.load .x)
  | 0xc0 | 0xe0 => return .read .imm (.compare (if op == 0xc0 then .y else .x))
  | 0xc4 | 0xe4 => return .read .zp (.compare (if op == 0xc4 then .y else .x))
  | 0xcc | 0xec => return .read .abs (.compare (if op == 0xcc then .y else .x))
  | 0x88 => return .changeReg .y false
  | 0xc8 => return .changeReg .y true
  | 0xca => return .changeReg .x false
  | 0xe8 => return .changeReg .x true
  | 0x8a => return .move .x .a
  | 0x98 => return .move .y .a
  | 0xaa => return .move .a .x
  | 0xa8 => return .move .a .y
  | 0xba => return .move .sp .x
  | 0x9a => return .move .x .sp
  | 0x18 | 0x38 => return .flag 1 (op == 0x38)
  | 0x58 | 0x78 => return .flag 4 (op == 0x78)
  | 0xb8 => return .flag 0x40 false
  | 0xd8 | 0xf8 => return .flag 8 (op == 0xf8)
  | 0xea => return .nop
  | _ => none

private def undocumented (op : UInt8) : Option Op := do
  if op &&& 3 == 3 && op &&& 0x1f != 0x0b && op &&& 0xc0 != 0x80 then
    return .change (accumulatorMode op) (modifyKind op) true
  match op with
  | 0x0b | 0x2b => return .read .imm .anc
  | 0x4b => return .read .imm .alr
  | 0x6b => return .read .imm .arr
  | 0xcb => return .read .imm .axs
  | 0xeb => return .read .imm .sbc
  | 0x8b => return .read .imm .ane
  | 0xab => return .read .imm .lxa
  | 0xa3 => return .read .indX .lax
  | 0xa7 => return .read .zp .lax
  | 0xaf => return .read .abs .lax
  | 0xb3 => return .read .indY .lax
  | 0xb7 => return .read .zpY .lax
  | 0xbf => return .read .absY .lax
  | 0xbb => return .read .absY .las
  | 0x83 => return .write .indX .ax
  | 0x87 => return .write .zp .ax
  | 0x8f => return .write .abs .ax
  | 0x97 => return .write .zpY .ax
  | 0x93 | 0x9b | 0x9f => return .high (op == 0x93) .y .ax (op == 0x9b)
  | 0x9c => return .high false .x (.reg .y) false
  | 0x9e => return .high false .y (.reg .x) false
  | 0x1a | 0x3a | 0x5a | 0x7a | 0xda | 0xfa => return .nop
  | 0x80 | 0x82 | 0x89 | 0xc2 | 0xe2 => return .read .imm .nop
  | 0x04 | 0x44 | 0x64 => return .read .zp .nop
  | 0x14 | 0x34 | 0x54 | 0x74 | 0xd4 | 0xf4 => return .read .zpX .nop
  | 0x0c => return .read .abs .nop
  | 0x1c | 0x3c | 0x5c | 0x7c | 0xdc | 0xfc => return .read .absX .nop
  | 0x02 | 0x12 | 0x22 | 0x32 | 0x42 | 0x52
  | 0x62 | 0x72 | 0x92 | 0xb2 | 0xd2 | 0xf2 => return .jam
  | _ => none

private def bytes := (List.range 256).map Nat.toUInt8

#guard
  let b : Bus Nat := ⟨fun n _ ↦ (0, n + 1), fun n _ _ ↦ n + 1⟩
  let m : Machine Nat := ⟨⟨1, 0, 0, 0, 0x20, 0xfd⟩, 1, false⟩
  bytes.all fun op ↦
    let known := (official .nes b op m).1
    (documented op).isSome == known && (undocumented op).isSome != known

private def reg : Register → String
  | .a => "self.a" | .x => "self.x" | .y => "self.y" | .sp => "self.sp"

private def source : Source → String
  | .reg r => reg r
  | .ax => "self.a & self.x"

private def assign (r : Register) (expr : String) : String :=
  match r with
  | .sp => "self.sp = " ++ expr ++ ";"
  | _ => reg r ++ " = self.nz(" ++ expr ++ ");"

-- Every mode binds the effective address to addr. Indexing always performs
-- the uncorrected read for stores and read-modify-write instructions.
private def locate (mode : Mode) (store : Bool) : String :=
  let indexed := fun (base : String) (idx : Register) ↦
    s!"let base = {base}; let addr = Self::indexed(bus, base, {reg idx}, {store});"
  match mode with
  | .imm => "let addr = self.pc; self.pc = self.pc.wrapping_add(1);"
  | .zp => "let addr = u16::from(self.fetch(bus));"
  | .zpX => "let addr = u16::from(self.indexed_zp(bus, self.x));"
  | .zpY => "let addr = u16::from(self.indexed_zp(bus, self.y));"
  | .abs => "let addr = self.absolute(bus);"
  | .absX => indexed "self.absolute(bus)" .x
  | .absY => indexed "self.absolute(bus)" .y
  | .indX => "let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr);"
  | .indY => "let ptr = self.fetch(bus); " ++ indexed "Self::indirect(bus, ptr)" .y

private def applyRead : Read → String
  | .load r => assign r "d"
  | .compare r => s!"self.compare({reg r}, d);"
  | .ora => assign .a "self.a | d"
  | .and => assign .a "self.a & d"
  | .eor => assign .a "self.a ^ d"
  | .adc => "self.adc(d);"
  | .sbc => "self.adc(!d);"
  | .bit => "self.p = (self.p & 0x3f) | (d & 0xc0); self.flag(2, self.a & d == 0);"
  | .nop => ""
  | .lax => assign .a "d" ++ " self.x = d;"
  | .lxa => assign .a "(self.a | LXA_MASK) & d" ++ " self.x = self.a;"
  | .las => assign .a "self.sp & d" ++ " self.x = self.a; self.sp = self.a;"
  | .anc => assign .a "self.a & d" ++ " self.flag(1, self.a >= 128);"
  | .alr => "self.flag(1, self.a & d & 1 != 0); " ++ assign .a "(self.a & d) >> 1"
  | .arr =>
    "let mask = self.a & d; self.a = self.nz((mask >> 1) | ((self.p & 1) << 7)); " ++
    "self.flag(0x40, (mask ^ self.a) & 0x40 != 0); self.flag(1, self.a & 0x40 != 0);"
  | .axs =>
    "let lhs = self.a & self.x; self.compare(lhs, d); self.x = lhs.wrapping_sub(d);"
  | .ane => assign .a "(self.a | 0xee) & self.x & d"

private def transform (kind : Rmw) : String :=
  let (expr, carry) := match kind with
    | .asl => ("old << 1", "old >= 128")
    | .rol => ("(old << 1) | (self.p & 1)", "old >= 128")
    | .lsr => ("old >> 1", "old & 1 != 0")
    | .ror => ("(old >> 1) | ((self.p & 1) << 7)", "old & 1 != 0")
    | .inc => ("old.wrapping_add(1)", "")
    | .dec => ("old.wrapping_sub(1)", "")
  s!"let d = self.nz({expr}); " ++ if carry.isEmpty then "" else s!"self.flag(1, {carry}); "

private def combined : Rmw → Read
  | .asl => .ora | .rol => .and | .lsr => .eor
  | .ror => .adc | .dec => .compare .a | .inc => .sbc

private def emit : Op → String
  | .read mode .nop => locate mode false ++ " bus.read(addr);"
  | .read mode kind => locate mode false ++ " let d = bus.read(addr); " ++ applyRead kind
  | .write mode src => locate mode true ++ s!" bus.write(addr, {source src});"
  | .shift kind => "bus.read(self.pc); let old = self.a; " ++ transform kind ++ "self.a = d;"
  | .change mode kind compound =>
    locate mode true ++ " let old = bus.read(addr); bus.write(addr, old); " ++
    transform kind ++ "bus.write(addr, d); " ++ if compound then applyRead (combined kind) else ""
  | .high ind index src setSp =>
    (if ind then "let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); "
     else "let base = self.absolute(bus); ") ++
    s!"let data = {source src}; " ++ (if setSp then "self.sp = data; " else "") ++
    s!"Self::store_high(bus, base, {reg index}, data);"
  | .changeReg r inc =>
    let method := if inc then "wrapping_add" else "wrapping_sub"
    "bus.read(self.pc); " ++ assign r s!"{reg r}.{method}(1)"
  | .move src dst => "bus.read(self.pc); " ++ assign dst (reg src)
  | .flag mask on => s!"bus.read(self.pc); self.flag({mask}, {on});"
  | .branch mask on =>
    let cmp := if on then "!=" else "=="
    s!"self.branch(bus, self.p & {mask} {cmp} 0);"
  | .brk => "self.fetch(bus); self.enter(bus, true);"
  | .jsr =>
    "let lo = self.fetch(bus); bus.read(self.stack()); self.push_pc(bus); " ++
    "self.pc = u16::from_le_bytes([lo, bus.read(self.pc)]);"
  | .rti => "self.begin_pull(bus); self.pull_status(bus); self.pull_pc(bus);"
  | .rts => "self.begin_pull(bus); self.pull_pc(bus); self.fetch(bus);"
  | .jmp => "self.pc = self.absolute(bus);"
  | .indirect =>
    "let ptr = self.absolute(bus); let hi = Self::wrong_page(ptr, ptr.wrapping_add(1)); " ++
    "self.pc = u16::from_le_bytes([bus.read(ptr), bus.read(hi)]);"
  | .php => "bus.read(self.pc); self.push(bus, self.p | 0x30);"
  | .plp => "self.begin_pull(bus); self.pull_status(bus);"
  | .pha => "bus.read(self.pc); self.push(bus, self.a);"
  | .pla => "self.begin_pull(bus); let d = self.pull(bus); " ++ assign .a "d"
  | .nop => "bus.read(self.pc);"
  | .jam => "return self.jam(bus, op);"

private def arm (op : UInt8) : String :=
  match documented op <|> undocumented op with
  | some instruction => "            0x" ++ op.toBitVec.toHex ++ " => { " ++ emit instruction ++ " }"
  | none => panic! s!"missing opcode {op}"

/-- Generate both register and ordered bus expectations with MOS6502.stepWithNmi.
    A case starts from a deterministic byte pattern. Each write is visible to all
    subsequent reads, including the JSR whose stack aliases its operands. -/
private structure Trace where
  cycles : Array Nat := #[]
  writes : List (UInt16 × UInt8) := []

private def testBus (op seed : UInt8) : Bus Trace where
  read t addr :=
    let d := if t.cycles.isEmpty then op else
      (t.writes.lookup addr).getD (addr.toUInt8 ^^^ seed)
    (d, { t with cycles := t.cycles.push (addr.toNat * 256 + d.toNat) })
  write t addr d :=
    { cycles := t.cycles.push (0x1000000 + addr.toNat * 256 + d.toNat)
      writes := (addr,d) :: t.writes }

private def literal (r : Registers) : String :=
  "Cpu { pc:" ++ s!"{r.pc}, a:{r.a}, x:{r.x}, y:{r.y}, sp:{r.sp}, p:{r.p}" ++ " }"

private def testCase (op seed : UInt8) (r : Registers) (nmi : Bool) : String :=
  let b := testBus op seed
  let m := stepWithNmi .nes {toBus := b} (fun _ ↦ nmi) ⟨r, {}, false⟩ 0xff
  let trace := String.intercalate "," (m.bus.cycles.toList.map toString)
  "    tests::Case { " ++ s!"op:{op}, seed:{seed}, nmi:{nmi}, initial:{literal r}, " ++
    s!"expected:{literal m.cpu}, jammed:{m.jammed}, trace:&[{trace}]" ++ " },"

private def cases : List String :=
  bytes.flatMap fun op ↦
    [testCase op 0xff ⟨0xffff,0x80,1,2,0x2d,0xff⟩ false,
     testCase op 0x7e ⟨0x01fd,0x55,0xff,0x80,0xd2,0xff⟩ true,
     testCase op 0x80 ⟨0x1000,0,0,0x7e,0,0⟩ false,
     testCase op 0 ⟨0x80fe,0xff,4,1,0xff,1⟩ true]

def generate : String :=
  "impl Cpu {\n    pub(crate) fn step_with_lxa<const LXA_MASK: u8>" ++
  "(&mut self, bus: &mut impl Bus) -> Result<(), String> {\n" ++
  "        let op = self.fetch(bus);\n        match op {\n" ++
  String.intercalate "\n" (bytes.map arm) ++ "\n        }\n        Ok(())\n    }\n}\n" ++
  "#[cfg(test)]\nstatic CPU_CASES: &[tests::Case] = &[\n" ++
  String.intercalate "\n" cases ++ "\n];\n"

end Cpu

/-- Rust source for the specialized 2A03 executor and its synthetic oracle tests. -/
def cpuRust : String := Cpu.generate

end Lemurs.NES.Accelerator
