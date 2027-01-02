/-!
# The track of a Famicom disk

A `.fds` file holds the blocks of each side and nothing between them. The drive
also reads the gaps, the bit that ends each gap and two checksum bytes after each
block. `tracks` adds them and `image` removes them again.

One cell holds the 8 bits that pass under the head between two byte transfers.
Blocks start on a cell, because the bit that ends a gap is the last one of `$80`.

* https://www.nesdev.org/wiki/FDS_disk_format
* https://www.nesdev.org/wiki/FDS_file_format
-/
namespace Lemurs.NES.Boards.DiskTrack

/-- One side in a `.fds` file. -/
def sideBytes : Nat := 65500
/-- Cells on one side. A turn of about 7 seconds has 83,895 of them. The page
leaves the length open beyond "more than 64KB", so this is an assumption. -/
def trackCells : Nat := 0x13000
/-- Cells that pass while the head returns to the start, for the same 7 seconds. -/
def returnCells : Nat := 83895 - trackCells

/-- 28,300 bits of zeros come before the first block. -/
def leadIn : Nat := 3538
/-- 976 bits lie between two blocks, and at least 480 bits. -/
def gap : Nat := 122
def shortGap : Nat := 60
/-- Cells after a block that may hold the end of an older one. A program waits
before it looks for the next block. -/
def settle : Nat := 48
/-- The bit that ends a gap. Bits are stored from the lowest one up. -/
def mark : UInt8 := 0x80

/-- CRC-16/KERMIT over one byte. -/
def crc (sum : UInt16) (byte : UInt8) : UInt16 :=
  (List.range 8).foldl (init := sum ^^^ byte.toUInt16) fun c _ ↦
    if c &&& 1 != 0 then (c >>> 1) ^^^ 0x8408 else c >>> 1

private def crcOf (b : ByteArray) (first stop : Nat) : UInt16 :=
  b.foldl crc (crc 0 mark) first stop

/-- Whether a zero hides the end of this checksum on the track. One more byte in the
block helps, unless the whole sum is zero. Then the block ends in its own checksum
already, and every longer one sums up to zero too. -/
private def endsInZero (sum : UInt16) : Bool := sum != 0 && sum < 0x100

private def byte (b : ByteArray) (i : Nat) : UInt8 := if h : i < b.size then b[i] else 0

/-- One past the last byte that is not zero. -/
private def used (b : ByteArray) : Nat := Id.run do
  let mut n := b.size
  while n > 0 && byte b (n - 1) == 0 do n := n - 1
  return n

/-- Where the blocks lie in some bytes, read from the start. -/
private structure Cursor where
  /-- The code of the block before, or zero. -/
  before : UInt8 := 0
  /-- The size of the file that the last header announced. -/
  file : Nat := 0

/-- The size of the block here, if its code may come next. Blocks 1 and 2 open a
side. A header, block 3, and its file, block 4, take turns after them. -/
private def Cursor.size (c : Cursor) (b : ByteArray) (at_ : Nat) : Option Nat :=
  match c.before.toNat, (byte b at_).toNat with
  | 0, 1 => some 56 | 1, 2 => some 2 | 2, 3 | 4, 3 => some 16 | 3, 4 => some (1 + c.file)
  | _, _ => none

private def Cursor.pass (c : Cursor) (b : ByteArray) (at_ : Nat) : Cursor :=
  let code := byte b at_
  { before := code
    file := if code == 3 then (byte b (at_ + 13)).toNat + (byte b (at_ + 14)).toNat * 256 else c.file }

/-- The first and last offset of each block on one side. Bytes that do not follow
the standard format make one more block. The zeros that fill the side stay out of
it, except the one that its checksum may need to end in another byte than zero. -/
def blocks (side : ByteArray) : Array (Nat × Nat) := Id.run do
  let stop := used side
  let mut out := #[]
  let mut at_ := 0
  let mut c : Cursor := {}
  while at_ < stop do
    match c.size side at_ with
    | some n =>
      if at_ + n > side.size then break
      out := out.push (at_, at_ + n)
      c := c.pass side at_
      at_ := at_ + n
    | none => break
  if at_ < stop then
    let mut last := stop
    while last < side.size && endsInZero (crcOf side at_ last) do last := last + 1
    out := out.push (at_, last)
  return out

/-- Lay out one side. Use the shortest gaps if the usual ones do not fit. -/
def track (side : ByteArray) : Except String ByteArray := do
  let list := blocks side
  let size := fun gap ↦ list.foldl (fun n (a, b) ↦ n + (b - a) + 3 + gap) leadIn
  let gap := if size gap ≤ trackCells then gap else shortGap
  if size gap > trackCells then throw "the files of a disk side do not fit on its track"
  let mut out : ByteArray := ⟨Array.replicate trackCells 0⟩
  let mut at_ := leadIn
  for (first, last) in list do
    let sum := crcOf side first last
    out := side.copySlice first (out.set! at_ mark) (at_ + 1) (last - first)
    at_ := at_ + 1 + (last - first)
    out := (out.set! at_ sum.toUInt8).set! (at_ + 1) (sum >>> 8).toUInt8
    at_ := at_ + 2 + gap
  return out

/-- The sides of a `.fds` file with or without its 16-byte header, as tracks. -/
def tracks (image : ByteArray) : Except String ByteArray := do
  let headed := image.extract 0 4 == ⟨#[0x46, 0x44, 0x53, 0x1a]⟩
  let data := if headed then image.extract 16 image.size else image
  let sides := data.size / sideBytes
  if data.size % sideBytes != 0 || sides < 1 || sides > 255 then
    throw s!"expected from 1 to 255 disk sides of {sideBytes} bytes, found {data.size} bytes"
  let mut out := ByteArray.empty
  for i in [:sides] do
    out := out ++ (← track (data.extract (i * sideBytes) ((i + 1) * sideBytes)))
  return out

/-- Read one track back into the layout of a `.fds` file. Stop at the first thing
that the drive could not read as a block. -/
def side (t : ByteArray) : Except String ByteArray := do
  let stop := used t
  let mut out := ByteArray.emptyWithCapacity sideBytes
  let mut at_ := 0
  let mut c : Cursor := {}
  while at_ < stop do
    if byte t at_ == 0 then at_ := at_ + 1
    else if byte t at_ != mark then break
    else
      let first := at_ + 1
      match c.size t first with
      | some n =>
        if first + n + 2 > t.size then break
        out := out ++ t.extract first (first + n)
        c := c.pass t first
        at_ := first + n + 2 + settle
      | none =>
        -- The last two bytes on the track have to be the checksum of this block.
        if stop ≥ first + 3 && crcOf t first stop == 0 then out := out ++ t.extract first (stop - 2)
        break
  if out.isEmpty && stop != 0 then throw "a disk side has data, but no block that the drive could read"
  if out.size > sideBytes then throw "the files of a disk side do not fit in a .fds file"
  return out ++ ⟨Array.replicate (sideBytes - out.size) 0⟩

/-- Every side as a `.fds` file with its header. -/
def image (tracks : ByteArray) : Except String ByteArray := do
  let n := tracks.size / trackCells
  let mut out : ByteArray := ⟨#[0x46, 0x44, 0x53, 0x1a, n.toUInt8] ++ Array.replicate 11 0⟩
  for i in [:n] do
    out := out ++ (← side (tracks.extract (i * trackCells) ((i + 1) * trackCells)))
  return out

end Lemurs.NES.Boards.DiskTrack
