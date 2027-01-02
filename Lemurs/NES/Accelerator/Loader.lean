import Lemurs.NES.Accelerator.Boards

/-!
# What the loader makes of a file

Lean loads small cartridge files and disks, many of them damaged. It writes down
what it loaded, or why it refused. The Rust tests in
`crates/accelerator/src/board/header/tests.rs` load the same files and have to say
the same.
-/
namespace Lemurs.NES.Accelerator.Loader
open Lemurs.NES.Boards

/-- FNV-1a over the bytes of a chip. -/
private def sum (chip : ByteArray) : UInt32 :=
  chip.foldl (fun h b ↦ (h ^^^ b.toUInt32) * 16777619) 2166136261

/-- Every decision of the loader in one line. -/
def describe (s : State) : String :=
  let p := s.pins
  let pins := [(p.vertical, "vertical"), (p.fourScreen, "four-screen"), (p.battery, "battery"),
    (p.trainer, "trainer"), (p.arcade, "arcade"), (p.crossed, "crossed")]
  let chips := [("prg", s.prg), ("work", s.wram), ("chr", s.chrRom), ("chr-ram", s.chrRam),
    ("names", s.ciram), ("inner", s.inner), ("extra", s.disk)]
  let maps := (s.cpuMap ++ s.ppuMap).foldl (fun h slot ↦ (h ^^^ slot) * 16777619) 2166136261
  String.intercalate " " <| [s.board.name] ++ (pins.filter (·.1)).map (·.2) ++
    [s!"video={s.video.code}", s!"console={s.console.code}"] ++
    (chips.filter (!·.2.isEmpty)).map (fun (name, chip) ↦ s!"{name}={chip.size}:{sum chip}") ++
    [s!"maps={maps}"]

def say : Except String State → String
  | .ok s => describe s
  | .error e => "refused: " ++ e

/-- The next state of a random sequence. Use the high bits. -/
private def step (seed : UInt64) : UInt64 := seed * 6364136223846793005 + 1442695040888963407

private abbrev Random := StateM UInt64

private def below (n : Nat) : Random Nat := do
  let seed : UInt64 ← get
  set (step seed)
  return (seed >>> 33).toNat % n

private def pick [Inhabited α] (list : List α) : Random α := return list[← below list.length]!

/-- One nibble of a size and the byte below it. Most sizes are small. -/
private def size : Random (Nat × Nat) := do
  match ← below 8 with
  | 0 => return (15, 4 * (8 + (← below 8)) + (← below 4))
  | 1 => return (15, ← below 256)
  | 2 => return (← below 16, ← below 256)
  | _ => return (0, ← below 5)

private def shifts : Random Nat := do
  let one : Random Nat := do if (← below 40) == 0 then below 16 else pick [0, 0, 0, 1, 2, 4, 5, 7, 7, 8]
  return (← one) + 16 * (← one)

/-- A header. Most name a real board and agree with one version of the format. -/
private def header : Random (Array Nat) := do
  let entry ← pick all
  let mapper ← if (← below 8) == 0 then below 4096 else pure entry.mapper
  let submapper ← if (← below 8) == 0 then below 16 else pick entry.submappers
  let (prgHigh, prg) ← size
  let (chrHigh, chr) ← size
  let console ← pick [0, 0, 0, 0, 0, 1, 1, 2, 3]
  let flags := (mapper % 16) * 16 + (← pick [0, 1, 2, 3, 4, 5, 6, 8, 9, 12])
  let h := #[0x4e, 0x45, 0x53, 0x1a, prg, chr, flags, (mapper &&& 0xf0) ||| console]
  let mut h ← match ← below 4 with
    -- An old header, and one with a signature.
    | 0 => return h ++ #[← pick [0, 0, 1, 2], 0, 0, 0, 0, 0, 0, 0]
    | 1 => return (← (List.range 9).foldlM (init := h.pop) fun h _ ↦ return h.push (← pick [0, 32 + (← below 96)]))
    | _ => pure <| (h.set! 7 (h[7]! ||| 8)) ++ #[mapper / 256 + 16 * submapper, prgHigh + 16 * chrHigh,
        ← shifts, ← shifts, ← pick [0, 0, 0, 2], ← pick [0, 0, 0, 0, 2, ← below 256],
        ← pick [0, 0, 0, 0, 0, 1, 3], ← pick [0, 1, 4, 5]]
  if (← below 4) == 0 then h := h.set! (← below 16) (← below 256)
  return h

/-- How many bytes of ROM the header names, for the choice of a file size only. -/
private def named (h : Array Nat) : Nat :=
  let rom := fun low high unit ↦
    if high == 15 then 2 ^ (low / 4) * (2 * (low % 4) + 1) else (high * 256 + low) * unit
  let high := if h[7]! &&& 12 == 8 then h[9]! else 0
  16 + (h[6]! &&& 4) * 128 + rom h[4]! (high % 16) 16384 + rom h[5]! (high / 16) 8192

/-- A header and the size of its file. -/
private def file : Random (Array Nat × Nat) := do
  let h ← header
  let need := named h
  let size ← if need > 400000 then pick [16, 40976, 65552]
    else match ← below 12 with
      | 0 => below (need + 1)
      | 1 => pure (need - 1)
      | 2 => below 20
      | 3 => pure (need + 1)
      | 4 => pure (need + (← pick [127, 128, 1024, 8192, 8224]))
      | _ => pure need
  return (h, size)

/-- The header, then the noise of `Boards.pattern`, cut to a size. -/
private def bytes (h : Array Nat) (size : Nat) : ByteArray :=
  ((⟨h.map (·.toUInt8)⟩ : ByteArray) ++ Boards.pattern (size - 16)).extract 0 size

private def word (out : ByteArray) (n : Nat) : ByteArray :=
  (List.range 4).foldl (fun out i ↦ out.push (n >>> (8 * i)).toUInt8) out

/-- Random headers seldom ask for an extra ROM. Boards may have no use for one, read it, do
without recorded speech or need it. Byte 14 announces it or not, and the file has it or not. -/
private def extraRoms : List (Array Nat × Nat) :=
  (all.filter fun e ↦ e.board.extraRom || e.mapper == 0).flatMap fun e ↦
    [(0, 0), (0, 1024), (1, 0), (1, 1), (1, 1024)].map fun (count, extra) ↦
      (#[0x4e, 0x45, 0x53, 0x1a, 2, 1, (e.mapper % 16) * 16, (e.mapper &&& 0xf0) ||| 8,
        e.mapper / 256 + 16 * e.submappers.head!, 0, 0, 0, 0, 0, count, 0], 16 + 40960 + extra)

/-- Each case holds a header, a size and the sized answer. -/
private def cartridges (count : Nat) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  let random := (List.range count).map fun i ↦ (file.run (step (step i.toUInt64))).1
  for (h, size) in random ++ extraRoms do
    let answer := (say (Cartridge.parseWith .compatibility (bytes h size))).toUTF8
    out := word (word (out ++ ⟨h.map (·.toUInt8)⟩) size) answer.size ++ answer
  return out

/-! ## Disks -/

private def noise (n : Nat) : Random ByteArray := do
  let from_ ← below 1000
  return (Boards.pattern (from_ + n)).extract from_ (from_ + n)

/-- A side with some files. Every third one ends in a block of no known kind, and
half of those end in their own checksum. -/
private def side : Random ByteArray := do
  let files ← below 6
  let mut out := (⟨#[1]⟩ : ByteArray) ++ (← noise 55) ++ ⟨#[2, files.toUInt8]⟩
  for _ in [:files] do
    let size ← below 9000
    out := out ++ ⟨#[3]⟩ ++ (← noise 12) ++ ⟨#[size.toUInt8, (size >>> 8).toUInt8, 0, 4]⟩ ++ (← noise size)
  if (← below 3) == 0 then
    let strange := (⟨#[0x12]⟩ : ByteArray) ++ (← noise (1 + (← below 500)))
    let sum := strange.foldl DiskTrack.crc (DiskTrack.crc 0 DiskTrack.mark)
    out := out ++ strange ++ (if (← below 2) == 0 then ⟨#[sum.toUInt8, (sum >>> 8).toUInt8]⟩ else .empty)
  return out ++ ⟨Array.replicate (DiskTrack.sideBytes - out.size) 0⟩

private def disk : Random ByteArray := do
  let header ← pick [ByteArray.empty, ⟨#[0x46, 0x44, 0x53, 0x1a, 2] ++ Array.replicate 11 0⟩]
  match ← below 6 with
  | 0 => return (header ++ (← noise (← below 40))).extract 0 (← below 40)
  | 1 => return header ++ (← side).extract 0 (DiskTrack.sideBytes - 1 - (← below 9))
  | 2 => return header ++ (← side) ++ (← side)
  | _ => return header ++ (← side)

/-- What the head writes over a track: a place and a byte. -/
private def scratches (size : Nat) : Random (List (Nat × UInt8)) := do
  (List.range (← below 8)).mapM fun _ ↦ do
    return (← below (if (← below 2) == 0 then min size 4000 else size), ← pick [0, 1, 0x80, 0x80, 0xff])

/-- Each case holds a sized disk, a number of scratches and the sized answer. -/
private def disks (count : Nat) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  for i in [:count] do
    let (image, seed) := disk.run (step (step (i + 7000).toUInt64))
    let tracks := DiskTrack.tracks image
    let (marks, _) := (scratches (tracks.toOption.getD .empty).size).run seed
    let marks := if tracks.isOk then marks else []
    let answer : Except String String := do
      let tracks ← tracks
      let saved ← DiskTrack.image (marks.foldl (fun t (place, b) ↦ t.set! place b) tracks)
      return s!"tracks={sum tracks} saved={sum saved}"
    let answer := (match answer with | .ok s => s | .error e => "refused: " ++ e).toUTF8
    out := word (word out image.size ++ image) marks.length
    out := marks.foldl (fun out (place, b) ↦ (word out place).push b) out
    out := word out answer.size ++ answer
  return out

/-- The size of the first part comes first. -/
def vectors : ByteArray :=
  let first := cartridges 3000
  word .empty first.size ++ first ++ disks 40

end Lemurs.NES.Accelerator.Loader
