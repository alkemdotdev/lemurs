import Lemurs.NES.Console

/-!
# Controllers against their pages

Each guard takes its bits from the NESdev page that `Ports/` names for the device.
-/
namespace Lemurs.NES.Ports.Tests

/-- Devices in use, and the cycle. -/
private structure Desk where
  ports : Ports
  now : Nat := 0
  deriving Inhabited

private def desk (devices : List Device) (inputs : List Input) (now : Nat := 0) : Desk :=
  match (connect devices).bind (·.press inputs now) with
  | .ok ports => ⟨ports, now⟩
  | .error e => panic! e

private def Desk.write (d : Desk) (value : UInt8) (wait : Nat := 4) : Desk :=
  ⟨{ d.ports with written := value }.settle d.now, d.now + wait⟩

private def Desk.look (d : Desk) (port : Nat) (lit : Bool := false) : UInt8 :=
  d.ports.lines port d.now fun _ ↦ lit

private def Desk.read (d : Desk) (port : Nat) : UInt8 × Desk :=
  (d.look port, ⟨d.ports.clock port d.now, d.now + 4⟩)

private def Desk.reads (d : Desk) (port count : Nat) : List UInt8 × Desk :=
  (List.range count).foldl (init := ([], d)) fun (seen, d) _ ↦
    let (v, d) := d.read port; (seen ++ [v], d)

/-- Strobe, then read one line as a string of bits. The OUT pins above OUT0 keep `row`. -/
private def report (d : Desk) (port line count : Nat) (row : UInt8 := 0) : String :=
  let (seen, _) := ((d.write (row + 1)).write row).reads port count
  String.ofList (seen.map fun v ↦ if v &&& (1 <<< line.toUInt8) != 0 then '1' else '0')

/-- The buttons at these places in the device's list of names. -/
private def held (names : List Nat) : Input :=
  .buttons (names.foldl (fun n i ↦ n ||| (1 <<< i)) 0).toUInt32

/-! ## Reports -/

-- A, Start and Right, then ones. Only D0 of the pad's own register moves.
#guard report (desk [.pad] [held [0, 3, 7]]) 0 0 12 == "100100011111"
#guard report (desk [.pad] [held [0, 3, 7]]) 1 0 9 == "000000000"
#guard report (desk [.pad, .pad] [.idle, held [1]]) 1 0 9 == "010000001"
-- While OUT0 is high, every read shows A.
#guard (((desk [.pad] [held [0]]).write 1).reads 0 3).1 == [1, 1, 1]
#guard (((desk [.pad] [held [1]]).write 1).reads 0 3).1 == [0, 0, 0]
-- A pad on the Famicom's expansion port uses D1, and the second one $4017.
#guard report (desk [.empty, .empty, .pad, .pad] [.idle, .idle, held [2], held [5]]) 0 1 9 == "001000001"
#guard report (desk [.empty, .empty, .pad, .pad] [.idle, .idle, held [2], held [5]]) 1 1 9 == "000001001"
-- The microphone answers on D2 of $4016 at once. The pad stays on $4017.
#guard (desk [.pad, .famicomPad] [.idle, held [8]]).look 0 == 4
#guard (desk [.pad, .famicomPad] [.idle, held [0]]).look 0 == 0
#guard report (desk [.pad, .famicomPad] [.idle, held [0, 8]]) 1 0 9 == "100000001"
-- B, A and R of the Super NES pad, four zeros, then ones.
#guard report (desk [.snesPad] [held [0, 8, 11]]) 0 0 18 == "100000001001000011"
-- The fifteenth bit tells a Virtual Boy pad from a Super NES pad.
#guard report (desk [.virtualBoyPad] [held [13, 14]]) 0 0 17 == "00000000000001111"
#guard report (desk [.virtualBoyPad] [held [0, 9]]) 0 0 17 == "10000000010000101"
-- Button 9 is bit 17, and "End" is bit 23 behind a zero.
#guard report (desk [.pad, .pad, .networkPad] [.idle, .idle, held [17, 22]]) 0 1 25 == "0000000000000000010000011"
#guard report (desk [.pad, .pad, .tvNet] [.idle, .idle, held [3, 21]]) 0 1 25 == "0001100000010000000000011"
#guard report (desk [.pad, .pad, .tvNetRank2] [.idle, .idle, held [22, 29]]) 0 1 33 ==
  "000100000001000000000000100000011"
-- Axis 1 is -2 and axis 2 is 5. The bits are inverted, and the ID is 01.
#guard report (desk [.pad, .pad, .horiTrack] [.idle, .idle, .buttons 0x15e01]) 0 1 25 ==
  "1000000000011010100100001"
-- The dial shows $2d.
#guard report (desk [.pad, .pad, .pachinko] [.idle, .idle, .buttons 0x2d02]) 0 1 17 == "01000000110100101"
#guard report (desk [.pad, .powerPad] [.idle, held [1]]) 1 3 9 == "100000001"
#guard report (desk [.pad, .powerPad] [.idle, held [6]]) 1 3 9 == "000000011"
#guard report (desk [.pad, .powerPad] [.idle, held [3, 7]]) 1 4 9 == "100111111"
-- Fast throttle, then steering to the left with the gear at high.
#guard report (desk [.pad, .pad, .topRider] [.idle, .idle, held [1]]) 1 3 8 == "00001000"
#guard report (desk [.pad, .pad, .topRider] [.idle, .idle, held [8, 10]]) 1 4 8 == "10001010"
-- Buttons 1, 5 and 6. The third read is $14.
#guard (((desk [.pad, .pad, .partyTap] [.idle, .idle, held [0, 4, 5]]).write 1 |>.write 0).reads 1 3).1 ==
  [0x04, 0x18, 0x14]

/-! ## Four players -/

-- A of pad 1, B of pad 3 and the signature on $4016.
#guard report (desk [.fourScore] [held [0, 17]]) 0 0 25 == "1000000001000000000100001"
#guard report (desk [.fourScore] [held [8, 31]]) 1 0 25 == "1000000000000001001000001"
#guard report (desk [.pad, .pad, .horiHub] [.idle, .idle, held [0, 17]]) 0 1 25 == "1000000001000000001000001"
#guard report (desk [.pad, .pad, .horiHub] [.idle, .idle, held [8, 31]]) 1 1 25 == "1000000000000001000100001"
-- D3 runs two bits ahead of D4.
#guard report (desk [.portTest] [.idle]) 0 4 10 == "1010101011"
#guard report (desk [.portTest] [.idle]) 0 3 10 == "1010101111"
#guard report (desk [.portTest] [.idle]) 1 4 10 == "0101010100"
#guard report (desk [.portTest] [.idle]) 1 3 10 == "0101010000"

/-! ## Rows -/

-- $4016 takes 5 and 4 for the first letters, 3 and 2 for the others, 7 and 6 for the keys.
private def mahjongHand : Desk := desk [.pad, .pad, .mahjong] [.idle, .idle, held [0, 7, 8, 13, 14, 20]]
#guard report mahjongHand 1 1 9 (row := 4) == "100000011"
#guard report mahjongHand 1 1 9 (row := 2) == "001000011"
#guard report mahjongHand 1 1 9 (row := 6) == "010000011"
#guard report mahjongHand 1 1 9 (row := 0) == "101000011"
-- The strobe fixes the row. A later change does nothing.
#guard ((((mahjongHand.write 5).write 2).reads 1 1).1) == [2]

private def mat (buttons : List Nat) (pins : UInt8) : UInt8 :=
  ((desk [.pad, .pad, .familyTrainer] [.idle, .idle, held (buttons.map (· - 1))]).write pins).look 1
-- 0 on OUT2 selects buttons 1 to 4. A pressed button pulls its column to 0.
#guard mat [] 3 == 0x1e && mat [1] 3 == 0x0e && mat [4] 3 == 0x1c && mat [1] 5 == 0x1e
#guard mat [6] 5 == 0x16 && mat [11] 6 == 0x1a && mat [11] 7 == 0x1e && mat [1, 6, 12] 0 == 0x04

private def hyper (buttons : List Nat) (pins : UInt8) : UInt8 :=
  ((desk [.pad, .pad, .konamiHyperShot] [.idle, .idle, held buttons]).write pins).look 1
#guard hyper [0, 1, 2, 3] 0 == 0x1e && hyper [0, 3] 0 == 0x12
#guard hyper [0, 1, 2, 3] 2 == 0x18 && hyper [0, 1, 2, 3] 4 == 0x06 && hyper [0, 1, 2, 3] 6 == 0

private def bag (buttons : List Nat) (pins : UInt8) : UInt8 :=
  ((desk [.pad, .pad, .excitingBoxing] [.idle, .idle, held buttons]).write pins).look 1
-- Left hook and straight share no row.
#guard bag [] 0 == 0x1e && bag [0, 7] 0 == 0x1c && bag [0, 7] 2 == 0x0e
#guard bag [3, 4] 0 == 0x16 && bag [3, 4] 2 == 0x1a

/-! ## Keyboards -/

private def type (device : Device) (names : List String) (key : String) : Desk :=
  desk [.pad, .pad, device] [.idle, .idle, .keys (1 <<< names.idxOf key)]

/-- Scan as Family BASIC does and give the half rows from row 0. A held key reads 0. -/
private def scan (d : Desk) (rows : Nat) : List UInt8 :=
  ((List.range rows).foldl (init := ([], d.write 5)) fun (seen, d) _ ↦
    let first := d.write 4; let second := first.write 6
    (seen ++ [first.look 1, second.look 1], second)).1

/-- Which half row lost which line. -/
private def found (seen : List UInt8) : List (Nat × UInt8) :=
  (seen.zipIdx.filter (·.1 != 0x1e)).map fun (v, i) ↦ (i, v ^^^ 0x1e)

#guard found (scan (type .keyboard Keyboard.basicKeys "]") 9) == [(0, 16)]
#guard found (scan (type .keyboard Keyboard.basicKeys "F8") 9) == [(0, 2)]
#guard found (scan (type .keyboard Keyboard.basicKeys "Stop") 9) == [(1, 16)]
#guard found (scan (type .keyboard Keyboard.basicKeys "A") 9) == [(12, 16)]
#guard found (scan (type .keyboard Keyboard.basicKeys "Space") 9) == [(17, 4)]
#guard found (scan (type .suborKeyboard Keyboard.suborKeys "B") 9) == [(17, 16)]
-- The tenth row is empty. The next one is the first again.
#guard found (scan (type .keyboard Keyboard.basicKeys "]") 11) == [(0, 16), (20, 16)]
-- Lode Runner looks for a keyboard that answers $1e and that OUT2 turns off.
#guard ((desk [.pad, .pad, .keyboard] []).write 4).look 1 == 0x1e
#guard ((desk [.pad, .pad, .keyboard] []).write 0).look 1 == 0
#guard Keyboard.basicKeys.length == 72 && Keyboard.basicKeys.eraseDups.length == 72
#guard Keyboard.suborKeys.length == 72 && Keyboard.suborKeys.eraseDups.length == 72

/-- The game's own sequence: 2, 1, then 0 and 1 before each later row. -/
private def play (key : Nat) : List UInt8 :=
  let start := ((desk [.pad, .pad, .piano] [.idle, .idle, .keys (1 <<< (key - 1))]).write 2).write 1
  ((List.range 7).foldl (init := ([], start)) fun (seen, d) _ ↦
    let (row, d) := d.reads 1 2
    (seen ++ row, (d.write 0).write 1)).1
#guard (play 1).idxOf 2 == 1 && (play 2).idxOf 4 == 1
#guard (play 3).idxOf 2 == 2 && (play 6).idxOf 16 == 2 && (play 7).idxOf 2 == 3
#guard (play 36).idxOf 16 == 12 && (play 31).idxOf 2 == 11

/-! ## Light guns -/

-- The trigger is D4 and darkness is D3, on $4017 from the second port and from the Famicom.
private def gun : Input := .gun (some (10, 20)) true 0
#guard (desk [.pad, .zapper] [.idle, gun]).look 1 == 0x18
#guard (desk [.pad, .zapper] [.idle, gun]).look 1 (lit := true) == 0x10
#guard (desk [.zapper] [.idle]).look 0 == 0x08 && (desk [.zapper] [.idle]).look 1 == 0
#guard (desk [.pad, .pad, .zapper] [.idle, .idle, gun]).look 1 == 0x18
#guard (desk [.pad, .pad, .zapper] [.idle, .idle, gun]).look 0 == 0
-- The Hyper Shot adds a pad on D1 of $4016 whose A button never answers.
#guard report (desk [.pad, .pad, .bandaiHyperShot] [.idle, .idle, .gun none false 3]) 0 1 9 == "010000001"
#guard (desk [.pad, .pad, .bandaiHyperShot] [.idle, .idle, .gun none true 0]).look 1 == 0x18
-- 0, 0, 0, 0, 1, 0, light, trigger.
#guard report (desk [.vsZapper] [gun]) 0 0 9 == "000010011"
#guard ((((desk [.vsZapper] [gun]).write 1).write 0).reads 0 6).2.look 0 (lit := true) == 1

/-- What the program of City Patrolman reads: OUT1 high, both lines, OUT1 low. -/
private def pairs (input : Input) (count : Nat := 10) : List UInt8 :=
  ((List.range count).foldl (init := (desk [.empty, .empty, .patrolmanGun] [.idle, .idle, input], []))
    fun (d, seen) _ ↦ let d := d.write 2; ((d.read 0).2.write 0, seen ++ [(d.read 0).1])).2
-- X = 10 on D0 and Y = 20 on D1, the low bit first. Then the trigger comes twice.
#guard pairs gun == [0, 1, 2, 1, 2, 0, 0, 0, 1, 1]
#guard (pairs (.gun (some (10, 20)) false 0)).drop 8 == [0, 0]
-- A gun that points away from the screen says 255 twice, and nothing follows the report.
#guard pairs (.gun none true 0) 12 == [3, 3, 3, 3, 3, 3, 3, 3, 1, 1, 0, 0]

-- The measurements for white, light gray and dark gray.
#guard glow 0x20 == 26 && glow 0x30 == 26 && glow 0x10 == 24 && glow 0x00 == 19 && glow 0x0f == 0
private def eye : Sensor := { aim := some (100, 50) }
#guard (eye.see 103 47 0x30 1000).litUntil == 1000 + 20 * 341
#guard (eye.see 104 50 0x30 1000).litUntil == 0 && (eye.see 100 54 0x30 1000).litUntil == 0
#guard (eye.see 100 50 0x0f 1000).litUntil == 1000
#guard ((eye.see 100 50 0x30 1000).see 101 50 0x00 1001).litUntil == 1000 + 20 * 341
-- A white screen keeps the sensor on for 26 scanlines from its first pixel.
#guard
  let first := 341 * 47
  let last := (List.range 7).foldl (fun s i ↦ s.see 100 (47 + i) 0x30 (341 * (47 + i))) eye
  last.litUntil - first == 26 * 341

/-! ## Knobs and mice -/

/-- Convert once, then read nine bits. -/
private def turn (device : List Device) (inputs : List Input) (port line : Nat) : String :=
  let d := ((desk device inputs).write 1 (wait := 6)).write 0 (wait := 15000)
  String.ofList ((d.reads port 10).1.map fun v ↦ if v &&& (1 <<< line.toUInt8) != 0 then '1' else '0')
-- $145 is 101000101. Each bit is inverted and the last one repeats.
#guard turn [.pad, .paddle] [.idle, .knob 0x145 true] 1 4 == "0101110100"
#guard turn [.pad, .pad, .paddle] [.idle, .idle, .knob 0x145 true] 1 1 == "0101110100"
#guard turn [.pad, .pad, .paddle, .paddle] [.idle, .idle, .idle, .knob 0x145 true] 1 4 == "0101110100"
-- The button ignores the strobe: D3 on the NES, D1 of $4016 on the Famicom and D3 on the second knob.
#guard (desk [.pad, .paddle] [.idle, .knob 0 true]).look 1 &&& 0x08 == 0x08
#guard (desk [.pad, .pad, .paddle] [.idle, .idle, .knob 0 true]).look 0 == 0x02
#guard (desk [.pad, .pad, .paddle, .paddle] [.idle, .idle, .idle, .knob 0 true]).look 1 &&& 0x08 == 0x08
-- The games strobe first and then read the old result, because a conversion is slow.
#guard
  let d := ((desk [.pad, .paddle] [.idle, .knob 0x1fe false]).write 1).write 0 (wait := 15000)
  let d := (d.write 1).write 0
  (d.reads 1 8).1.all (· &&& 16 == 0)
-- A strobe in the middle of a conversion only restarts the count.
#guard
  let d := ((desk [.pad, .paddle] [.idle, .knob 0x100 false]).write 1 (wait := 6)).write 0 (wait := 24 * 0x80)
  let d := (d.write 1 (wait := 6)).write 0 (wait := 15000)
  let bits := (d.reads 1 8).1.foldl (fun n v ↦ 2 * n + if v &&& 16 == 0 then 1 else 0) 0
  bits == 0x80 / 2 || bits == 0x80 / 2 - 1

/-- The 32 bits of the mouse in the second port, as four bytes. -/
private def squeak (d : Desk) : List Nat × Desk :=
  let (seen, d) := ((d.write 1).write 0).reads 1 32
  let bits := seen.map (·.toNat)
  ((List.range 4).map fun i ↦ ((bits.drop (8 * i)).take 8).foldl (2 * · + ·) 0, d)
private def moved (right down : Int8) (a b : Bool := false) : Desk := desk [.pad, .mouse] [.idle, .motion right down a b]
#guard (squeak (moved 5 (-3) true)).1 == [0, 0x41, 0x83, 0x05]
#guard (squeak (moved (-100) 0 false true)).1 == [0, 0x81, 0x00, 0xbf]
-- A second report has no movement but keeps the direction. Ones follow the report.
#guard (squeak (squeak (moved (-5) (-3))).2).1 == [0, 0x01, 0x80, 0x80]
#guard (squeak (moved 5 0)).2.look 1 == 1
-- A read under the strobe raises the sensitivity, which wraps after 2.
private def faster (d : Desk) (times : Nat) : Desk := (List.range times).foldl (fun d _ ↦ ((d.write 1).read 1).2.write 0) d
#guard (squeak ((moved 5 (-3)) |> (·.write 1) |> (·.read 1 |>.2))).1 == [0, 0x11, 0x83, 0x0a]
#guard (squeak (faster (moved 0 0) 2)).1 == [0, 0x21, 0, 0] && (squeak (faster (moved 0 0) 3)).1 == [0, 0x01, 0, 0]
#guard Mouse.scaled 2 4 == 12 && Mouse.scaled 2 50 == 28 && Mouse.scaled 1 7 == 21

/-- The Subor mouse sends 24 bits. -/
private def subor (right down : Int8) (a b : Bool) : String :=
  report (desk [.pad, .suborMouse] [.idle, .motion right down a b]) 1 0 25
-- One step looks like a pad with its direction held.
#guard subor 1 0 false false == "0000000100000000000000001"
#guard subor 0 (-1) true false == "1000100000000000000000001"
-- Longer steps set E and add both amounts.
#guard subor (-5) 9 false true == "0110011000000101000010011"

/-! ## Tablet, storage and barcodes -/

/-- Take all 18 bits with the handshake of the games. D2 acknowledges each edge. -/
private def draw (d : Desk) : List Nat × Bool :=
  let (bits, ok, _) := (List.range 18).foldl (init := ([], true, (d.write 0).write 1)) fun (bits, ok, d) _ ↦
    let up := d.write 3; let down := up.write 1
    (bits ++ [if up.look 1 &&& 8 == 0 then 1 else 0], ok && up.look 1 &&& 4 == 0 && down.look 1 &&& 4 == 4, down)
  (bits, ok)
#guard draw (desk [.pad, .pad, .tablet] [.idle, .idle, .stylus 0x81 0x42 true false]) ==
  ([1, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 1, 0, 1, 0], true)
#guard ((desk [.pad, .pad, .tablet] [.idle, .idle, .stylus 1 2 true true]).write 0).look 1 == 0

/-- Read a byte of a Turbo File and write it back, or write another one. -/
private def cell (d : Desk) (new : Option UInt8) : UInt8 × Desk :=
  (List.range 8).foldl (init := (0, d)) fun (byte, d) i ↦
    let old := (d.look 1 >>> 2) &&& 1
    let bit := match new with | none => old | some v => (v >>> i.toUInt8) &&& 1
    (byte ||| (old <<< i.toUInt8), (d.write (6 ||| bit)).write (2 ||| bit))
#guard
  let blank := ((desk [.pad, .pad, .turboFile] []).write 0).write 2
  let d := (cell (cell (cell blank none).2 (some 0xa5)).2 (some 0x3c)).2
  let d := (d.write 0).write 2
  let (a, d) := cell d none; let (b, d) := cell d none; let (c, _) := cell d none
  (a, b, c) == (0, 0xa5, 0x3c)

/-- Send eight bits to a Battle Box, high bit first: read until D4 shows the
opposite, which leaves the line at the bit itself. -/
private def send (d : Desk) (byte : UInt8) : Desk :=
  (List.range 8).foldl (init := d) fun d i ↦
    let bit := (byte >>> (7 - i).toUInt8) &&& 1
    let (seen, d) := (d.write 0).read 1
    let d := if (seen >>> 4) &&& 1 == bit then (d.read 1).2 else d
    d.write 1
private def receive (d : Desk) : UInt8 × Desk :=
  (List.range 8).foldl (init := (0, d)) fun (byte, d) _ ↦
    let (seen, d) := (d.write 0).read 1
    ((byte <<< 1) ||| (((seen >>> 3) &&& 1) ^^^ 1), d.write 1)
/-- Select the chip by two reads under OUT0, so the same one stays. -/
private def command (d : Desk) (place operation : UInt8) : Desk :=
  let d := ((d.write 1).read 1).2
  send (send (d.read 1).2 place) operation
#guard
  let d := desk [.pad, .pad, .battleBox] []
  -- A write without the enabling command changes nothing.
  let d := send (send (command d 0x46 0x60) 0x12) 0x34
  let (lost, d) := receive (command d 0x46 0x80)
  let d := send (send (command (command d 0 0x90) 0x46 0x60) 0x12) 0x34
  let (a, d) := receive (command d 0x46 0x80)
  let (b, d) := receive d
  let (c, _) := receive (command d 0x44 0x80)
  (lost, a, b, c) == (0xff, 0x12, 0x34, 0xff)

-- 1,200 baud from cycle 1,000: a start bit, "4" from its low bit and a stop bit.
#guard
  let d := desk [.pad, .pad, .barcode] [.idle, .idle, .barcode "4902776802152EPOCH\r\n".toUTF8] (now := 1000)
  let bits := (List.range 11).map fun i ↦ ({ d with now := 1000 + (2 * i + 1) * 746 }.look 1).toNat / 4
  bits == [1, 1, 1, 0, 1, 0, 0, 1, 1, 0, 1] && { d with now := 1000 + 300000 }.look 1 == 0

/-! ## Errors and headers -/

private def refuses (devices : List Device) (inputs : List Input) : Bool :=
  !((connect devices).bind (·.press inputs 0)).isOk
#guard refuses [.turboFile] [] && refuses [.pad, .pad, .pad, .zapper] [] && refuses [.fourScore, .pad] []
#guard refuses [.pad] [.buttons 0x100] && refuses [.pad] [.stylus 0 0 false false]
#guard refuses [.zapper] [.gun (some (0, 240)) false 0] && refuses [.paddle] [.knob 512 false]
#guard !(refuses [.pad, .pad, .paddle, .paddle] [.idle, .buttons 0xff, .knob 511 true])
#guard (List.range 128).all fun n ↦ (suggested n.toUInt8).all fun d ↦ (connect d).isOk
#guard suggested 0x19 == none && suggested 0 == none && suggested 0x0f == some [.pad, .paddle]

end Lemurs.NES.Ports.Tests
