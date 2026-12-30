import Lemurs.NES.CPU

open Lemurs.NES.CPU

structure Case where
  opcode : Nat
  arg1 : Nat := 0
  arg2 : Nat := 0
  a : Nat := 0
  x : Nat := 0
  y : Nat := 0
  p : Nat := 32
  sp : Nat := 253
  memaddr : Nat := 16
  memvalue : Nat := 0

def initial (c : Case) : State :=
  { pc := 32768, a := c.a, x := c.x, y := c.y, p := c.p, sp := c.sp,
    mem := fun addr ↦ if addr == 32768 then c.opcode else if addr == 32769 then c.arg1
      else if addr == 32770 then c.arg2 else if addr == c.memaddr then c.memvalue else 0 }

def cases : List Case := [
  ⟨0xA9, 0, 0, 99, 0, 0, 161, 253, 16, 12⟩,
  ⟨0xA9, 128, 0, 0, 0, 0, 35, 253, 16, 12⟩,
  ⟨0xA2, 255, 0, 0, 17, 0, 34, 253, 16, 0⟩,
  ⟨0xA0, 0, 0, 0, 0, 17, 161, 253, 16, 0⟩,
  ⟨0xA5, 16, 0, 0, 0, 0, 33, 253, 16, 128⟩,
  ⟨0xAD, 0x34, 0x02, 0, 0, 0, 33, 253, 0x0234, 0⟩,
  ⟨0x85, 16, 0, 0xA5, 0, 0, 161, 253, 16, 11⟩,
  ⟨0x8D, 0x34, 0x02, 0x5A, 0, 0, 35, 253, 0x0234, 99⟩,
  ⟨0xE8, 0, 0, 0, 255, 0, 161, 253, 16, 0⟩,
  ⟨0xE8, 0, 0, 0, 127, 0, 35, 253, 16, 0⟩,
  ⟨0xE6, 16, 0, 0, 0, 0, 161, 253, 16, 255⟩,
  ⟨0xE6, 16, 0, 0, 0, 0, 35, 253, 16, 127⟩,
  ⟨0x69, 1, 0, 127, 0, 0, 32, 253, 16, 0⟩,
  ⟨0x69, 0, 0, 255, 0, 0, 41, 253, 16, 0⟩,
  ⟨0x69, 128, 0, 128, 0, 0, 32, 253, 16, 0⟩,
  ⟨0xD0, 0xFE, 0, 7, 8, 9, 32, 253, 16, 0⟩,
  ⟨0xD0, 0x7F, 0, 7, 8, 9, 34, 253, 16, 0⟩,
  ⟨0xD0, 0x7F, 0, 7, 8, 9, 32, 253, 16, 0⟩,
  ⟨0xEA, 0, 0, 7, 8, 9, 161, 253, 16, 0⟩,
  { opcode := 0xB5, arg1 := 255, x := 2, memaddr := 1, memvalue := 42 },
  { opcode := 0xBD, arg1 := 255, arg2 := 0x02, x := 1, memaddr := 0x0300, memvalue := 128 },
  { opcode := 0xB9, arg1 := 255, arg2 := 0x02, y := 1, memaddr := 0x0300, memvalue := 0 },
  { opcode := 0x95, arg1 := 255, a := 45, x := 2, memaddr := 1 },
  { opcode := 0x9D, arg1 := 255, arg2 := 0x02, a := 45, x := 1, memaddr := 0x0300 },
  { opcode := 0x99, arg1 := 255, arg2 := 0x02, a := 45, y := 1, memaddr := 0x0300 },
  { opcode := 0xAA, a := 0, p := 161 }, { opcode := 0xA8, a := 128 },
  { opcode := 0x8A, x := 0 }, { opcode := 0x98, y := 128 },
  { opcode := 0xBA }, { opcode := 0x9A, x := 0, p := 161 },
  { opcode := 0xC8, y := 255 }, { opcode := 0xCA, x := 0 },
  { opcode := 0x88, y := 0 },
  { opcode := 0xE9, a := 0, arg1 := 1, p := 33 },
  { opcode := 0xE9, a := 128, arg1 := 1, p := 33 },
  { opcode := 0xE9, a := 1, arg1 := 0, p := 32 },
  { opcode := 0xC9, a := 0, arg1 := 1 }, { opcode := 0xC9, a := 1, arg1 := 1 },
  { opcode := 0xE0, x := 255, arg1 := 1 }, { opcode := 0xC0, y := 0, arg1 := 128 },
  { opcode := 0x29, a := 0x80, arg1 := 0x7F },
  { opcode := 0x09, a := 1, arg1 := 0x80 },
  { opcode := 0x49, a := 255, arg1 := 255 },
  { opcode := 0x18, p := 239 }, { opcode := 0x38 },
  { opcode := 0x58, p := 239 }, { opcode := 0x78 },
  { opcode := 0xB8, p := 239 }, { opcode := 0xD8, p := 239 }, { opcode := 0xF8 },
  { opcode := 0x10, arg1 := 254 }, { opcode := 0x30, arg1 := 127, p := 160 },
  { opcode := 0x50, arg1 := 254 }, { opcode := 0x70, arg1 := 127, p := 96 },
  { opcode := 0x90, arg1 := 254 }, { opcode := 0xB0, arg1 := 127, p := 33 },
  { opcode := 0xF0, arg1 := 254, p := 34 },
  { opcode := 0xA6, arg1 := 16, memvalue := 128 },
  { opcode := 0xAE, arg1 := 0x34, arg2 := 2, memaddr := 0x234, memvalue := 0 },
  { opcode := 0xA4, arg1 := 16, memvalue := 128 },
  { opcode := 0xAC, arg1 := 0x34, arg2 := 2, memaddr := 0x234, memvalue := 0 },
  { opcode := 0x86, arg1 := 16, x := 42 },
  { opcode := 0x8E, arg1 := 0x34, arg2 := 2, memaddr := 0x234, x := 42 },
  { opcode := 0x84, arg1 := 16, y := 42 },
  { opcode := 0x8C, arg1 := 0x34, arg2 := 2, memaddr := 0x234, y := 42 },
  { opcode := 0xC6, arg1 := 16, memvalue := 0 },
  { opcode := 0x65, arg1 := 16, a := 127, memvalue := 1 },
  { opcode := 0x6D, arg1 := 0x34, arg2 := 2, memaddr := 0x234, a := 255, memvalue := 1 },
  { opcode := 0xE5, arg1 := 16, a := 128, p := 33, memvalue := 1 },
  { opcode := 0xED, arg1 := 0x34, arg2 := 2, memaddr := 0x234, p := 33, memvalue := 1 },
  { opcode := 0xC5, arg1 := 16, a := 42, memvalue := 42 },
  { opcode := 0xCD, arg1 := 0x34, arg2 := 2, memaddr := 0x234, a := 1, memvalue := 2 },
  { opcode := 0x25, arg1 := 16, a := 255, memvalue := 128 },
  { opcode := 0x2D, arg1 := 0x34, arg2 := 2, memaddr := 0x234, a := 1, memvalue := 2 },
  { opcode := 0x05, arg1 := 16, a := 1, memvalue := 128 },
  { opcode := 0x0D, arg1 := 0x34, arg2 := 2, memaddr := 0x234, a := 1, memvalue := 2 },
  { opcode := 0x45, arg1 := 16, a := 128, memvalue := 128 },
  { opcode := 0x4D, arg1 := 0x34, arg2 := 2, memaddr := 0x234, a := 1, memvalue := 2 },
  { opcode := 0x0A, a := 128 }, { opcode := 0x4A, a := 1 },
  { opcode := 0x2A, a := 128, p := 33 }, { opcode := 0x6A, a := 1, p := 33 },
  { opcode := 0x06, arg1 := 16, memvalue := 128 },
  { opcode := 0x46, arg1 := 16, memvalue := 1 },
  { opcode := 0x26, arg1 := 16, memvalue := 128, p := 33 },
  { opcode := 0x66, arg1 := 16, memvalue := 1, p := 33 },
  { opcode := 0x24, arg1 := 16, a := 1, memvalue := 192 },
  { opcode := 0x2C, arg1 := 0x34, arg2 := 2, memaddr := 0x234, a := 128, memvalue := 128 },
  { opcode := 0x4C, arg1 := 0x34, arg2 := 2 },
  { opcode := 0x20, arg1 := 0x34, arg2 := 2, memaddr := 0x1FD },
  { opcode := 0x20, arg1 := 0x34, arg2 := 2, memaddr := 0x1FC },
  { opcode := 0x60, sp := 251, memaddr := 0x1FC, memvalue := 16 } ]

/-- Indexed cases share setup but are each independent instruction transitions. -/
def indexedCases : List Case := Id.run do
  let mut result : List Case := []
  for op in [0x01, 0x21, 0x41, 0x61, 0x81, 0xA1, 0xC1, 0xE1] do
    result := result ++ [{ opcode := op, arg1 := 31, x := 1, a := 127, p := 33, memaddr := 0, memvalue := 128 }]
  for op in [0x11, 0x31, 0x51, 0x71, 0x91, 0xB1, 0xD1, 0xF1] do
    result := result ++ [{ opcode := op, arg1 := 32, y := 16, a := 127, p := 33, memaddr := 16, memvalue := 128 }]
  for op in [0x15, 0x35, 0x55, 0x75, 0xD5, 0xF5] do
    result := result ++ [{ opcode := op, arg1 := 15, x := 1, a := 127, p := 33, memaddr := 16, memvalue := 128 }]
  for op in [0x19, 0x39, 0x59, 0x79, 0xD9, 0xF9] do
    result := result ++ [{ opcode := op, arg1 := 0x33, arg2 := 2, y := 1, a := 127, p := 33, memaddr := 0x234, memvalue := 128 }]
  for op in [0x1D, 0x3D, 0x5D, 0x7D, 0xDD, 0xFD] do
    result := result ++ [{ opcode := op, arg1 := 0x33, arg2 := 2, x := 1, a := 127, p := 33, memaddr := 0x234, memvalue := 128 }]
  for op in [0x16, 0x36, 0x56, 0x76, 0xD6, 0xF6, 0xB4, 0x94] do
    result := result ++ [{ opcode := op, arg1 := 15, x := 1, y := 127, p := 33, memaddr := 16, memvalue := 128 }]
  for op in [0x0E, 0x2E, 0x4E, 0x6E, 0xCE, 0xEE, 0xEC, 0xCC] do
    result := result ++ [{ opcode := op, arg1 := 0x34, arg2 := 2, x := 127, y := 127, p := 33, memaddr := 0x234, memvalue := 128 }]
  for op in [0x1E, 0x3E, 0x5E, 0x7E, 0xDE, 0xFE, 0xBC] do
    result := result ++ [{ opcode := op, arg1 := 0x33, arg2 := 2, x := 1, p := 33, memaddr := 0x234, memvalue := 128 }]
  for op in [0xB6, 0x96] do
    result := result ++ [{ opcode := op, arg1 := 15, x := 127, y := 1, p := 33, memaddr := 16, memvalue := 128 }]
  result := result ++ [{ opcode := 0xBE, arg1 := 0x33, arg2 := 2, y := 1, memaddr := 0x234, memvalue := 128 }]
  for op in [0xE4, 0xC4] do
    result := result ++ [{ opcode := op, arg1 := 16, x := 127, y := 127, p := 33, memvalue := 128 }]
  result := result ++ [
    { opcode := 0x48, a := 42, memaddr := 0x1FD },
    { opcode := 0x08, p := 33, memaddr := 0x1FD },
    { opcode := 0x68, sp := 252, memaddr := 0x1FD, memvalue := 128 },
    { opcode := 0x28, sp := 252, memaddr := 0x1FD, memvalue := 195 },
    { opcode := 0x6C, arg1 := 255, arg2 := 2, memaddr := 0x0200, memvalue := 4 },
    { opcode := 0x6C, arg1 := 255, arg2 := 2, memaddr := 0x02FF, memvalue := 42 },
    { opcode := 0x00, memaddr := 0x1FD },
    { opcode := 0x00, memaddr := 0x1FC },
    { opcode := 0x00, memaddr := 0x1FB },
    { opcode := 0x40, sp := 250, memaddr := 0x1FB, memvalue := 195 },
    { opcode := 0x40, sp := 250, memaddr := 0x1FC, memvalue := 42 } ]
  return result

def examples := cases ++ indexedCases

-- A case must exist for every byte that the documented decoder accepts, and only those bytes.
#guard
  let covered := examples.map Case.opcode
  covered.eraseDups.length == 151 && (List.range 256).all fun opcode ↦
    covered.contains opcode == (step (initial { opcode })).isSome

def line (c : Case) : Option String := do
  let result ← step (initial c)
  return s!"{c.opcode},{c.arg1},{c.arg2},{c.a},{c.x},{c.y},{c.p},{c.sp},{c.memaddr},{c.memvalue},{result.pc},{result.a},{result.x},{result.y},{result.p},{result.sp},{read result c.memaddr}"

def main : IO Unit := do
  IO.println "opcode,arg1,arg2,a,x,y,p,sp,memaddr,memvalue,out_pc,out_a,out_x,out_y,out_p,out_sp,out_memvalue"
  for c in examples do
    match line c with
    | some row => IO.println row
    | none => throw (IO.userError s!"unsupported opcode {c.opcode}")

-- Fixed expected transitions exercise boundary cases without an emulator or game image.
def sample (op arg a p : Nat) : State :=
  { pc := 0x8000, a := a, x := 0, y := 0, p := p, sp := 0xFD,
    mem := fun addr ↦ if addr == 0x8000 then op else if addr == 0x8001 then arg else 0 }

example : (step (sample 0x69 1 127 0x08)).map (fun s ↦ (s.pc, s.a, s.p)) =
    some (0x8002, 128, 0xC8) := by decide
example : (step (sample 0xE9 1 0 1)).map (fun s ↦ (s.pc, s.a, s.p)) =
    some (0x8002, 255, 0x80) := by decide
example : (step (sample 0xD0 0xFE 0 0)).map (fun s ↦ s.pc) = some 0x8000 := by decide
example : (step (sample 0xD0 0xFE 0 2)).map (fun s ↦ s.pc) = some 0x8002 := by decide
example : (step (sample 0x02 0 0 0)).isNone = true := by decide
