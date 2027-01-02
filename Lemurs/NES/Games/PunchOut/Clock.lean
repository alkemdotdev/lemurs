import Lean.Data.Json

/-! The fight clock in RAM at `$0302`–`$0307`. The program adds the fight's rate
    from `$0308`–`$0309` on each picture while the clock runs. It draws a longer
    time after a win, with only seven possible endings. -/
namespace Lemurs.NES.Games.PunchOut.Clock

/-- One second holds 100 hundredths. Each hundredth holds 256 parts. -/
structure Reading where
  seconds : Nat := 0
  hundredths : Nat := 0
  parts : Nat := 0
  deriving Inhabited, BEq, DecidableEq, Repr

def Reading.total (r : Reading) : Nat := (r.seconds * 100 + r.hundredths) * 256 + r.parts

/-- Advance one clock frame by `rate` parts. The program carries one second when
    the hundredths reach 100. -/
def tick (rate : Nat) (r : Reading) : Reading :=
  let sum := r.hundredths * 256 + r.parts + rate
  let h := sum / 256
  if h < 100 then ⟨r.seconds, h, sum % 256⟩ else ⟨r.seconds + 1, h - 100, sum % 256⟩

/-- Some moves set the hundredths to 100, so the next clock frame starts a new
    second. Glass Joe and Super Macho Man do this (`$C706` in the program). -/
def finishSecond (r : Reading) : Reading := { r with hundredths := 100 }

/-- The two digits the program draws for each group of 16 hundredths (`$BCB0`). -/
def endings : Array Nat := #[0, 25, 48, 61, 82, 97, 99]

def Reading.memory (r : Reading) : Nat := r.seconds * 100 + r.hundredths

/-- The time after a win, in hundredths. -/
def Reading.drawn (r : Reading) : Nat := r.seconds * 100 + endings.getD (r.hundredths / 16) 99

def run (rate : Nat) : Nat → Reading → Reading
  | 0, r => r
  | n + 1, r => run rate n (tick rate r)

/-- Carrying a second neither gains nor loses a part. -/
theorem tick_total (rate : Nat) (r : Reading) : (tick rate r).total = r.total + rate := by
  simp only [tick, Reading.total]
  split <;> simp only [] <;> omega

theorem run_total (rate n : Nat) (r : Reading) :
    (run rate n r).total = r.total + n * rate := by
  induction n generalizing r with
  | zero => simp [run]
  | succ n ih => rw [run, ih, tick_total, Nat.succ_mul]; omega

-- Mike Tyson's third knockdown in TASVideos 4226M and the clock frame before it.
#guard run 1273 2383 {} == ⟨118, 49, 215⟩ && (run 1273 2383 {}).drawn == 11861
#guard (run 1273 2382 {}).memory == 11844 && (run 1273 2382 {}).drawn == 11848
#guard (finishSecond ⟨40, 7, 3⟩ |> tick 1273) == ⟨41, 4, 252⟩
#guard endings.size == 100 / 16 + 1

/-- Write hundredths as minutes, seconds and two decimals. -/
def format (hundredths : Nat) : String :=
  let pad := fun n ↦ if n < 10 then s!"0{n}" else toString n
  s!"{hundredths / 6000}:{pad (hundredths / 100 % 60)}.{pad (hundredths % 100)}"

#guard format 11861 == "1:58.61" && format 77573 == "12:55.73" && format 4200 == "0:42.00"

end Lemurs.NES.Games.PunchOut.Clock
