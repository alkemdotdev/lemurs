import Lemurs.NES.Boards.State
import Lemurs.NES.Boards.Nintendo
import Lemurs.NES.Boards.Discrete
import Lemurs.NES.Boards.Homebrew
import Lemurs.NES.Boards.MMC3Licensed
import Lemurs.NES.Boards.MMC3Clones
import Lemurs.NES.Boards.Konami
import Lemurs.NES.Boards.BandaiIremJaleco
import Lemurs.NES.Boards.NamcoTaitoSunsoft
import Lemurs.NES.Boards.MMC5
import Lemurs.NES.Boards.TengenSachen
import Lemurs.NES.Boards.ChineseASIC
import Lemurs.NES.Boards.MulticartsA
import Lemurs.NES.Boards.MulticartsB
import Lemurs.NES.Boards.MulticartsC
import Lemurs.NES.Boards.Extended256
import Lemurs.NES.Boards.Extended343
import Lemurs.NES.Boards.Extended423
import Lemurs.NES.Boards.Extended512
import Lemurs.NES.Boards.DiskAndArcade
import Lemurs.NES.Boards.Microcontroller
import Lemurs.NES.Boards.WithoutPage
import Lemurs.NES.Boards.Remaining
import Lemurs.NES.Boards.Um6578

/-! # Every board that the engines know -/
namespace Lemurs.NES.Boards

def all : List Entry :=
  Nintendo.boards ++ Discrete.boards ++ Homebrew.boards ++ MMC3Licensed.boards ++ MMC3Clones.boards ++ Konami.boards ++ BandaiIremJaleco.boards ++ NamcoTaitoSunsoft.boards ++ MMC5.boards ++ TengenSachen.boards ++ ChineseASIC.boards ++ MulticartsA.boards ++ MulticartsB.boards ++ MulticartsC.boards ++ Extended256.boards ++ Extended343.boards ++ Extended423.boards ++ Extended512.boards ++ DiskAndArcade.boards ++ Microcontroller.boards ++ WithoutPage.boards ++ Remaining.boards ++ Um6578.boards

def find (mapper submapper : Nat) : Option Board :=
  (all.find? fun e ↦ e.mapper == mapper && e.submappers.contains submapper).map (·.board)

/-- One number selects at most one board. -/
private def distinct : Bool :=
  let ids := all.flatMap fun e ↦ e.submappers.map fun s ↦ e.mapper * 16 + s
  ids.length == ids.eraseDups.length

/-! Windows may only depend on registers and wires, because only a register
change moves them. -/
private def steady : Expr → Bool
  | .peek .. | .ask .. | .addr | .data | .cycle | .before | .mapped | .openBus => false
  | .regAt _ e _ => steady e
  | .bin _ a b => steady a && steady b
  | .pick c a b => steady c && steady a && steady b
  | _ => true

private def steadySource : Source → Bool
  | .bank _ n writable => steady n && steady writable
  | .nothing => true
  | .pick c a b => steady c && steadySource a && steadySource b

private def fits (b : Board) : Bool :=
  (b.writesFrom == 0 || b.writesFrom >= 0x2000) && b.names.length == 4 &&
  (b.upper.isEmpty || b.upper.length == 4) && (b.names ++ b.upper).all steadySource &&
  b.cpu.all (fun w ↦ steadySource w.source && w.shift >= 11 && w.start % (1 <<< w.shift) == 0 &&
    w.start >= 0x4000 && w.start + (1 <<< w.shift) <= 0x10000) &&
  b.ppu.all (fun w ↦ steadySource w.source && w.shift >= 10 && w.start % (1 <<< w.shift) == 0 &&
    w.start + (1 <<< w.shift) <= 0x2000)

#guard distinct
#guard (all.filter (!fits ·.board)).map (·.mapper) == []

end Lemurs.NES.Boards
