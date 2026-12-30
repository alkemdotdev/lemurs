import Lemurs.NES.Timing.PPUClock

/-! NTSC master-clock divider and discrete PPU vblank state. -/
namespace Lemurs.NES.Timing
open PPUClock

/-- Phases count elapsed master ticks since the last edge. Allow any starting alignment. -/
structure ClockPhases where
  ppu : Fin 4
  cpu : Fin 12
  deriving Repr, DecidableEq

def advancePhase {n : Nat} [NeZero n] (p : Fin n) : Fin n :=
  ⟨(p.val + 1) % n, Nat.mod_lt _ (Nat.pos_of_ne_zero (NeZero.ne n))⟩

/-- An edge occurs when the incremented phase wraps to zero. -/
def advance (d : ClockPhases) : ClockPhases := ⟨advancePhase d.ppu, advancePhase d.cpu⟩
def ppuEdge (d : ClockPhases) : Bool := (advance d).ppu.val == 0
def cpuEdge (d : ClockPhases) : Bool := (advance d).cpu.val == 0

structure State where
  phases : ClockPhases
  clock : Clock
  vblank : Bool
  nmiEnabled : Bool
  suppress : Bool
  spriteHit : Bool
  spriteOverflow : Bool
  latch : Nat
  writeToggle : Bool
  deriving Repr, DecidableEq

def nmiLine (s : State) : Bool := s.vblank && s.nmiEnabled

/-- Advance one master tick; on a PPU edge, apply events on arrival at the new dot. -/
def tick (rendering : Bool) (s : State) : State :=
  let d := advance s.phases
  if ppuEdge s.phases then
    let c := next rendering s.clock
    if vblankSet c then {s with phases := d, clock := c, vblank := !s.suppress, suppress := false}
    else if vblankClear c then
      {s with phases := d, clock := c, vblank := false, spriteHit := false, spriteOverflow := false}
    else {s with phases := d, clock := c}
  else {s with phases := d}

/-- Control bit 7; other bits and their latch effects are outside this model. -/
def setNmiEnable (s : State) (enabled : Bool) : State := {s with nmiEnabled := enabled}

/-- Read status: preserve low five latch bits and return the modeled status bits. -/
def readStatus (s : State) : Nat × State :=
  let value := (s.latch % 32) + (if s.spriteOverflow then 32 else 0) +
    (if s.spriteHit then 64 else 0) + (if s.vblank then 128 else 0)
  let suppress := s.suppress || (s.clock.scanline == 241 && s.clock.dot == 0)
  (value, {s with vblank := false, latch := value, writeToggle := false, suppress := suppress})

/-- An abstract edge detector, sampled only when the caller schedules a CPU sample. -/
structure NmiSample where
  previous : Bool
  pending : Bool
  deriving Repr, DecidableEq

def sampleNmi (line : Bool) (s : NmiSample) : NmiSample :=
  ⟨line, s.pending || (line && !s.previous)⟩

theorem status_clears (s : State) : (readStatus s).2.vblank = false ∧
    (readStatus s).2.writeToggle = false := by simp [readStatus]
theorem status_deasserts (s : State) : nmiLine (readStatus s).2 = false := by
  simp [readStatus, nmiLine]
theorem enable_during_vblank (s : State) (h : s.vblank = true) :
    nmiLine (setNmiEnable s true) = true := by simp [nmiLine, setNmiEnable, h]
theorem sampled_edge_persists (s : NmiSample) (h : s.pending = true) (line : Bool) :
    (sampleNmi line s).pending = true := by simp [sampleNmi, h]

/-- Count edges across a prefix, including a wrap on the final tick. -/
def edges (rises : ClockPhases → Bool) : Nat → ClockPhases → Nat
  | 0, _ => 0
  | n+1, d => (if rises d then 1 else 0) + edges rises n (advance d)

-- Quantify over all 48 pairs, including clocks that start one master tick from a wrap.
theorem ppu_every_four : ∀ p : Fin 4, ∀ c : Fin 12, edges ppuEdge 4 ⟨p,c⟩ = 1 := by decide
theorem cpu_every_twelve : ∀ p : Fin 4, ∀ c : Fin 12, edges cpuEdge 12 ⟨p,c⟩ = 1 := by decide

theorem phase_offset : cpuEdge ⟨3, 10⟩ = false ∧ ppuEdge ⟨3, 10⟩ = true := by decide
theorem rising_edge : sampleNmi true ⟨false, false⟩ = ⟨true, true⟩ := by decide
theorem held_line_no_retrigger : sampleNmi true ⟨true, false⟩ = ⟨true, false⟩ := by decide

/-- A status read one dot before vblank suppresses the following modeled set. -/
theorem read_before_set (s : State) (odd : Bool)
    (hc : s.clock = ⟨241, 0, odd⟩) (hp : s.phases.ppu = 3) :
    (tick false (readStatus s).2).vblank = false := by
  simp [tick, ppuEdge, advance, advancePhase, readStatus, hc, hp, next, vblankSet]
  split <;> rfl

/-- Clearing the PPU line cannot erase an edge already sampled by the CPU. -/
theorem read_keeps_pending (s : State) (p : NmiSample) (h : p.pending = true) :
    (sampleNmi (nmiLine (readStatus s).2) p).pending = true := by
  exact sampled_edge_persists p h _

theorem status_returns_flags : (readStatus
    ⟨⟨0, 0⟩, ⟨240, 0, false⟩, true, true, false, true, false, 7, true⟩).1 = 199 := by decide

end Lemurs.NES.Timing
