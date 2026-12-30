import Lemurs.Hardware.MOS6502.Step

/-!
Run independent flat-memory tests against the CPU. Send one line per test, in unsigned decimal.

* Input: variant (0 = NES, 1 = NMOS), steps (1–4096), PC, S, A, X, Y, P, then address/value pairs.
  Each address may occur once. Unspecified bytes start at zero. P is the caller's raw byte.
* Output per instruction: halted, PC, S, A, X, Y, P, then address/value/write triples in cycle
  order (0 = read, 1 = write). After the | separator, address/value pairs give post-step RAM.
Single steps return the full sparse map. Programs return the final value at each accessed
address for that step. JAM ends the test with halted = 1.
-/
namespace Lemurs.Hardware.MOS6502.Oracle

private abbrev RAM := Std.HashMap UInt16 UInt8

private structure Request where
  variant : Variant
  steps : Nat
  cpu : Registers
  ram : RAM

/-- Reject overflow before converting to machine integers. No field exceeds 16 bits. -/
private def numbers (line : String) : Except String (Array Nat) := do
  let mut fields := #[]
  let mut value := 0
  let mut started := false
  for c in line.toUTF8 do
    if 48 ≤ c && c ≤ 57 then
      if fields.size ≥ 8 + 2 * 65536 then throw "too many RAM entries"
      value := value * 10 + (c.toNat - 48)
      if value > 65535 then throw s!"field {fields.size + 1} exceeds 65535"
      started := true
    else if c == 32 || (9 ≤ c && c ≤ 13) then
      if started then
        fields := fields.push value
        value := 0
        started := false
    else
      throw s!"field {fields.size + 1} must be unsigned decimal"
  return if started then fields.push value else fields

private def parse (line : String) : Except String Request := do
  let f ← numbers line
  if f.size < 8 then throw "expected variant steps pc s a x y p"
  if f.size % 2 != 0 then throw "missing value for final RAM address"
  if f[0]! > 1 then throw "expected variant 0 (NES) or 1 (NMOS)"
  if f[1]! == 0 || f[1]! > 4096 then throw "expected 1 to 4096 steps"
  for i in [3:8] do
    if f[i]! > 255 then throw s!"register field {i + 1} exceeds 255"
  let cpu := { pc := f[2]!.toUInt16, sp := f[3]!.toUInt8, a := f[4]!.toUInt8,
               x := f[5]!.toUInt8, y := f[6]!.toUInt8, p := f[7]!.toUInt8 : Registers }
  let mut ram : RAM := {}
  for i in [8:f.size:2] do
    let addr := f[i]!.toUInt16
    if f[i+1]! > 255 then throw s!"RAM value at {addr} exceeds 255"
    let (duplicate, next) := ram.containsThenInsert addr f[i+1]!.toUInt8
    if duplicate then throw s!"duplicate RAM address {addr}"
    ram := next
  return ⟨if f[0]! == 0 then .nes else .nmos, f[1]!, cpu, ram⟩

#guard (parse "1 4096 65535 255 255 255 255 255 65535 255").isOk
#guard !(parse "2 1 0 0 0 0 0 0").isOk
#guard !(parse "0 0 0 0 0 0 0 0").isOk
#guard !(parse "0 4097 0 0 0 0 0 0").isOk
#guard !(parse "0 1 65536 0 0 0 0 0").isOk
#guard !(parse "0 1 0 0 0 0 0 256").isOk
#guard !(parse "0 1 0 0 0 0 0 -1").isOk
#guard !(parse "0 1 0 0 0 0 0 0 1").isOk
#guard !(parse "0 1 0 0 0 0 0 0 1 256").isOk
#guard !(parse "0 1 0 0 0 0 0 0 1 0 1 1").isOk

private structure Memory where
  ram : RAM
  cycles : String := ""
  touched : Array UInt16 := #[]

private def flatBus : Bus Memory where
  read mem addr :=
    let value := mem.ram.getD addr 0
    (value, { mem with touched := mem.touched.push addr, cycles := mem.cycles ++ s!" {addr} {value} 0" })
  write mem addr value :=
    { ram := mem.ram.insert addr value, touched := mem.touched.push addr,
      cycles := mem.cycles ++ s!" {addr} {value} 1" }

private def run (out : IO.FS.Stream) (req : Request) : IO Unit := do
  let mut m : Machine Memory := { cpu := req.cpu, bus := { ram := req.ram } }
  for _ in [:req.steps] do
    m := step req.variant flatBus m
    let r := m.cpu
    let row := s!"{m.jammed.toNat} {r.pc} {r.sp} {r.a} {r.x} {r.y} {r.p}"
    -- Read back RAM independently of the values logged on the write cycles.
    let mut post := ""
    if req.steps == 1 then
      for address in m.bus.touched do
        if !m.bus.ram.contains address then post := post ++ s!" {address} 0"
      for (address, value) in m.bus.ram do
        post := post ++ s!" {address} {value}"
    else
      for address in m.bus.touched do
        post := post ++ s!" {address} {m.bus.ram.getD address 0}"
    out.putStrLn (row ++ m.bus.cycles ++ " |" ++ post)
    if m.jammed then break
    m := { m with bus := { ram := m.bus.ram } }

def serve : IO Unit := do
  let input ← IO.getStdin
  let out ← IO.getStdout
  let mut n := 0
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    n := n + 1
    match parse line with
    | .ok req => run out req
    | .error msg => throw (IO.userError s!"mos6502-oracle line {n}: {msg}")
  out.flush

end Lemurs.Hardware.MOS6502.Oracle

def main : IO Unit := Lemurs.Hardware.MOS6502.Oracle.serve
