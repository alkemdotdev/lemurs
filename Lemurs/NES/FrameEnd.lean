import Lemurs.NES.Console

/-! Compare instruction boundaries after the step that completed each display frame. -/
namespace Lemurs.NES

structure FrameEnd where
  frame : Nat
  pc : Nat
  cycles : Nat
  scanline : Nat
  dot : Nat
  a : Nat
  x : Nat
  y : Nat
  p : Nat
  sp : Nat
  deriving BEq, Inhabited, Repr

namespace FrameEnd

def observe (frame : Nat) (s : Console.State) : FrameEnd :=
  ⟨frame, s.cpu.pc, s.bus.cycles, s.bus.ppu.scanline, s.bus.ppu.dot,
   s.cpu.a, s.cpu.x, s.cpu.y, s.cpu.p, s.cpu.sp⟩

/-- N, V, D, I, Z and C. Use the original P for raw comparisons and stack traffic. -/
def flags (r : FrameEnd) : Nat := r.p &&& 0xcf

def architectural (r : FrameEnd) : FrameEnd := { r with p := r.flags }

def timing (r : FrameEnd) : String :=
  s!"{r.frame} {r.pc.toUInt16.toBitVec.toHex} {r.cycles} {r.scanline} {r.dot}"

def row (r : FrameEnd) : String :=
  s!"{r.timing} {r.a} {r.x} {r.y} {r.p} {r.sp}"

private def parseRow (line : String) : Option FrameEnd := do
  let [f, pc, cycle, scanline, dot, a, x, y, p, sp] := line.splitOn " " | none
  guard (pc.length == 4)
  let mut address := 0
  for digit in pc.toList do
    let some n := "0123456789abcdef".toList.idxOf? digit | none
    address := address * 16 + n
  let r : FrameEnd := ⟨← f.toNat?, address, ← cycle.toNat?, ← scanline.toNat?, ← dot.toNat?,
    ← a.toNat?, ← x.toNat?, ← y.toNat?, ← p.toNat?, ← sp.toNat?⟩
  guard (r.row == line && [r.a, r.x, r.y, r.p, r.sp].all (· < 256))
  return r

/-- One canonical, LF-terminated row per input. Reject extra, missing and reordered rows. -/
def decode (bytes : ByteArray) (frames : Nat) : Except String (Array FrameEnd) := do
  let some text := String.fromUTF8? bytes | throw "invalid UTF-8 register trace"
  unless text.endsWith "\n" do throw "unterminated register trace"
  let mut rows := #[]
  for line in (text.dropEnd 1).toString.splitOn "\n" do
    let frame := rows.size + 1
    let some r := parseRow line | throw s!"invalid register row at frame {frame}"
    unless frame == r.frame do throw s!"expected frame {frame}, got frame {r.frame}"
    rows := rows.push r
  unless rows.size == frames do throw s!"expected {frames} register rows, got {rows.size}"
  return rows

def location (r : FrameEnd) : String :=
  s!"frame {r.frame} PC=${r.pc.toUInt16.toBitVec.toHex} cycle={r.cycles}"

/-- Give both readings for every changed field at this boundary. -/
def differences (lean ref : FrameEnd) : String := Id.run do
  let hex := fun n : Nat ↦ s!"${n.toUInt8.toBitVec.toHex}"
  let zero := fun p : Nat ↦ toString ((p >>> 1) &&& 1)
  let mut fields := #[]
  for (name, a, b) in [
      ("frame", toString lean.frame, toString ref.frame),
      ("PC", "$" ++ lean.pc.toUInt16.toBitVec.toHex, "$" ++ ref.pc.toUInt16.toBitVec.toHex),
      ("cycle", toString lean.cycles, toString ref.cycles),
      ("scanline", toString lean.scanline, toString ref.scanline),
      ("dot", toString lean.dot, toString ref.dot),
      ("A", hex lean.a, hex ref.a), ("X", hex lean.x, hex ref.x),
      ("Y", hex lean.y, hex ref.y), ("P", hex lean.p, hex ref.p),
      ("P&$CF", hex lean.flags, hex ref.flags), ("Z", zero lean.p, zero ref.p),
      ("SP", hex lean.sp, hex ref.sp)] do
    if a != b then fields := fields.push s!"{name}={a}/{b}"
  return String.intercalate " " fields.toList

-- The synthetic NROM in the Rust pipe test produces these two rows.
#guard
  let bytes := "1 8007 27282 240 6 171 67 128 164 67\n2 8007 57063 240 7 171 67 128 164 67\n".toUTF8
  (decode bytes 2).toOption == some #[
    ⟨1, 0x8007, 27282, 240, 6, 0xab, 0x43, 0x80, 0xa4, 0x43⟩,
    ⟨2, 0x8007, 57063, 240, 7, 0xab, 0x43, 0x80, 0xa4, 0x43⟩]

#guard
  let line := "1 a00f 60 240 3 0 1 2 36 255"
  let ok := fun s : String ↦ (decode s.toUTF8 1).isOk
  ok (line ++ "\n") && !ok line && !ok (line ++ "\n\n") &&
    !ok ((line ++ "\n").replace "255" "256") && !ok ((line ++ "\n").replace "1 a" "2 a") &&
    !ok ((line ++ "\n").replace "a00f" "a00g") && !(decode (line ++ "\n").toUTF8 2).isOk

end FrameEnd
end Lemurs.NES
