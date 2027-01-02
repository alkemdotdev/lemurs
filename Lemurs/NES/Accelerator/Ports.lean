import Lemurs.NES.Ports

/-!
# Controller tables as Rust

Print the tables that `crates/accelerator/src/ports/table.rs` includes. `vectors`
runs random inputs, writes and reads on the Lean devices, and a Rust test repeats
them.
-/
namespace Lemurs.NES.Accelerator.Ports
open Lemurs.NES Lemurs.NES.Ports

private def list (items : List String) : String := "[" ++ String.intercalate ", " items ++ "]"

private def capital (name : String) : String := name.capitalize

private def constructor (d : Device) : String :=
  (toString (repr d)).splitOn "." |>.getLast!

private def rust (d : Device) : String := "Device::" ++ capital (constructor d)

/-- `famicomPad` becomes `famicom-pad` or `FAMICOM_PAD`. -/
private def words (separator : String) (name : String) : String :=
  name.toList.foldl (init := "") fun out c ↦
    if c.isUpper || (c.isDigit && out != "") then out ++ separator ++ toString c.toLower
    else out.push c

private def constant (name : String) : String := (words "_" name).toUpper

private def source (s : Source) : String :=
  if s == low then "LOW" else if s == high then "HIGH" else
    let terms := s.terms.map fun t ↦ s!"Term \{ button: {t.button}, mask: {t.mask}, level: {t.level} }"
    s!"Source \{ terms: &{list terms}, inverted: {s.inverted} }"

private def wire (w : Wire) : String :=
  let port := match w.port with | .own => "At::Own" | .first => "At::First" | .second => "At::Second"
  s!"Wire \{ port: {port}, line: {w.line}, bits: &{list (w.bits.map source)}, " ++
    s!"rest: {source w.rest}, latched: {w.latched} }"

private def table (name : String) (t : Table) : String :=
  s!"pub(super) static {constant name}: Table = Table \{ names: &{list (t.names.map (toString ∘ repr))}, " ++
    s!"wires: &{list (t.wires.map wire)} };\n"

private def function (signature : String) (arms : List String) : String :=
  s!"pub(super) const fn {signature} \{\n    match device \{\n" ++
    String.join (arms.map fun a ↦ s!"        {a},\n") ++ "    }\n}\n"

private def names (name : String) (keys : List String) : String :=
  s!"pub(super) static {name}: [&str; {keys.length}] = {list (keys.map (toString ∘ repr))};\n"

private def four (devices : List Device) : String :=
  list ((devices ++ .replicate (4 - devices.length) .empty).map rust)

def portsRust : String :=
  let tables := Device.all.filterMap fun d ↦ d.table?.map fun t ↦ (constructor d, t)
  let headers := (List.range 128).filterMap fun n ↦ (suggested n.toUInt8).map fun d ↦ s!"{n} => Some({four d})"
  String.join ((tables ++ [("hyperShotPad", hyperShotPad), ("vsZapper", vsZapper)]).map fun (n, t) ↦ table n t) ++
    s!"pub(super) const ALL: [Device; {Device.all.length}] = {list (Device.all.map rust)};\n" ++
    names "NAMES" (Device.all.map (words "-" ∘ constructor)) ++
    names "BASIC_KEYS" Keyboard.basicKeys ++ names "SUBOR_KEYS" Keyboard.suborKeys ++
    names "PIANO_KEYS" ((List.range 36).map fun i ↦ toString (i + 1)) ++
    function "table(device: Device) -> Option<&'static Table>"
      (tables.map (fun (n, _) ↦ s!"Device::{capital n} => Some(&{constant n})") ++ ["_ => None"]) ++
    function "sockets(device: Device) -> &'static [usize]"
      (Device.all.map fun d ↦ s!"{rust d} => &{d.sockets}") ++
    "/// What each device number in an NES 2.0 header asks for.\n" ++
    function "suggested(device: u8) -> Option<[Device; 4]>" (headers ++ ["_ => None"]) ++
    s!"pub(super) const SPOT_RADIUS: u8 = {spotRadius};\n" ++
    "/// Scanlines for which a gun's sensor stays on after a pixel of each color.\n" ++
    s!"pub(super) static HOLD: [u8; 64] = {(List.range 64).map fun c ↦ hold c.toUInt8};\n"

/-! ## Random use -/

private structure Run where
  seed : UInt64
  ports : Ports
  now : Nat := 0
  out : ByteArray := .empty
  count : Nat := 0

private abbrev Use := StateM Run

private def next : Use Nat := do
  let r ← get
  let seed := r.seed * 6364136223846793005 + 1442695040888963407
  set { r with seed }
  return (seed >>> 33).toNat

private def below (n : Nat) : Use Nat := return (← next) % n

private def word (out : ByteArray) (n : UInt32) : ByteArray :=
  (((out.push n.toUInt8).push (n >>> 8).toUInt8).push (n >>> 16).toUInt8).push (n >>> 24).toUInt8

/-- Note the operation, the time and what both ports then show. Guns see light in
the sockets of a random mask. -/
private def note (kind argument : Nat) (more : Array UInt32 := #[]) : Use Unit := do
  let lit ← below 16
  modify fun r ↦
    let lines := fun port ↦ (r.ports.lines port r.now fun i ↦ lit &&& (1 <<< i) != 0).toNat
    let seen := lines 0 ||| (lines 1 <<< 8)
    let out := [kind ||| (argument <<< 8) ||| (lit <<< 16), r.now, seen].foldl (fun o n ↦ word o n.toUInt32) r.out
    { r with out := more.foldl word out, count := r.count + 1 }

private def wait (cycles : Nat) : Use Unit := modify fun r ↦ { r with now := r.now + cycles }

private def write (value : Nat) : Use Unit := do
  modify fun r ↦ { r with ports := { r.ports with written := value.toUInt8 }.settle r.now }
  note 0 value
  wait (1 + (← below 12))

private def clock (port : Nat) : Use Unit := do
  modify fun r ↦ { r with ports := r.ports.clock port r.now }
  note 1 port
  wait (1 + (← below 12))

/-- A value that the device accepts. -/
private def input (plug : Plug) : Use Input := do
  let a ← next
  let b ← next
  let set := fun (bit : Nat) ↦ b >>> bit &&& 1 != 0
  let small := fun (n : Nat) ↦ if set 9 then (Int8.ofInt (n % 7 - 3)) else (Int8.ofNat n)
  match plug with
  | .empty | .turboFile _ | .battleBox _ => return .idle
  | .buttons d => return .buttons ((a + b * 2 ^ 31) % 2 ^ d.table.names.length).toUInt32
  | .gun g =>
    let aim := if set 0 then some (a.toUInt8, ((a >>> 8) % 240).toUInt8) else none
    let held := if g.kind == .hyperShot then (b >>> 8).toUInt8 else 0
    return .gun aim (set 1) held
  | .paddle _ => return .knob (a % 512).toUInt16 (set 0)
  | .mouse _ => return .motion (small a) (small (a >>> 8)) (set 0) (set 1)
  | .keyboard _ => return .keys ((a + b * 2 ^ 31 + (← next) * 2 ^ 62) % 2 ^ 72)
  | .piano _ => return .keys ((a + b * 2 ^ 31) % 2 ^ 36)
  | .tablet _ => return .stylus a.toUInt8 (a >>> 8).toUInt8 (set 0) (set 1)
  | .barcode _ => return .barcode ⟨(Array.range 20).map fun i ↦ (a >>> i ^^^ b >>> (i / 2)).toUInt8⟩

private def press : Use Unit := do
  let socket ← below 4
  let value ← if (← below 8) == 0 then pure .idle else input (← get).ports.sockets[socket]!
  modify fun r ↦
    { r with ports.sockets := r.ports.sockets.modify socket fun d ↦ (d.press value r.now).toOption.getD d }
  note 2 socket value.words

/-- Send one bit to a Battle Box. -/
private def send (bit : Bool) : Use Unit := do
  write 0
  match (← get).ports.sockets[2]! with
  | .battleBox b => if b.data != bit then clock 1
  | _ => pure ()
  write 1

/-- Mostly enable, program and read the same few words. -/
private def battle : Use Unit := do
  clock 1
  if (← below 4) != 0 then clock 1
  let operation := [8, 8, 8, 6, 6, 6, 9, 9, 13, 3, 11, 0][(← below 12)]!
  let place ← below 2
  let data ← next
  for i in [:8] do send (place >>> i &&& 1 != 0)
  for i in [:8] do send ((operation <<< 4) >>> (7 - i) &&& 1 != 0)
  for i in [:16] do send (data >>> i &&& 1 != 0)
  clock 1

/-- The rows of the piano, and some that do not exist. -/
private def scale : Use Unit := do
  for v in [2, 1] do write v
  for _ in [:1 + (← below 9)] do
    for _ in [:(← below 3)] do clock 1
    write 0
    write 1

private def step (storage piano : Bool) : Use Unit := do
  match ← below 16 with
  | 0 | 1 | 2 => write (← below 8)
  | 3 | 4 =>
    let rows := 2 * (← below 4)
    write (rows + 1)
    if (← below 4) == 0 then clock (← below 2)
    write rows
  | 5 | 6 | 7 | 8 | 9 | 10 =>
    let port ← below 2
    for _ in [:1 + (← below 12)] do clock port
  | 11 => wait (← below 300)
  | 12 => wait (← below 15000)
  | 13 =>
    if storage then (do for _ in [:12] do battle) else if piano then scale else
    -- The rows of a keyboard or the bits of a Turbo File.
    let keyboard := (← below 2) == 0
    for _ in [:1 + (← below 20)] do
      let bit ← below 2
      write (if keyboard then 6 else 6 + bit)
      write (if keyboard then 4 else 2 + bit)
  | _ => press

private def script (devices : List Device) (seed steps : Nat) : ByteArray := Id.run do
  let .ok ports := connect devices | return .empty
  let run : Use Unit := do
    for _ in [:steps] do step (devices.contains .battleBox) (devices.contains .piano)
  let (_, r) := run.run { seed := seed.toUInt64, ports }
  return r.out.foldl ByteArray.push (word .empty r.count.toUInt32)

/-- Every device in every socket that it fits, and every set that a header names. -/
def setups : List (List Device) :=
  let alone := Device.all.flatMap fun d ↦ d.sockets.map fun i ↦
    if d == .paddle && i == 3 then [.empty, .empty, d, d] else .replicate i .empty ++ [d]
  alone ++ (List.range 128).filterMap fun n ↦ suggested n.toUInt8

/-- Scripts for each setup, after the numbers of its four devices. -/
def vectors (steps : Nat := 250) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  for (devices, seed) in setups.zipIdx do
    for i in [:4] do
      out := word out (Device.all.idxOf (devices.getD i .empty)).toUInt32
    out := out ++ script devices seed steps
  return out

end Lemurs.NES.Accelerator.Ports
