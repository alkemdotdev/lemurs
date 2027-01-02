import Lemurs.NES.Bus
import Lemurs.NES.PPU
import Lemurs.NES.APU
import Lemurs.NES.Ports
import Lemurs.NES.Um6578

/-! The console of one region. Every CPU access, including a DMA access, clocks the same
    devices. The cartridge owns both CPU and PPU address translation. -/
namespace Lemurs.NES.Console

structure Devices where
  ram : ByteArray := ByteArray.mk (Array.replicate 2048 0)
  ppu : PPU.State
  apu : APU.State := APU.init
  cycles : Nat := 0
  openBus : UInt8 := 0
  -- The 2A03 isolates the internal bus from the pins when reading APU status.
  internalBus : UInt8 := 0
  pad1 : UInt8 := 0
  pad2 : UInt8 := 0
  pad2Connected : Bool := true
  /-- The coin slots, bits 5 and 6, and the service button, bit 2, of a Vs. System. -/
  panel : UInt8 := 0
  latch1 : UInt8 := 0
  latch2 : UInt8 := 0
  out0 : Bool := false
  strobe : Bool := false
  reading : Nat := 0
  -- Anything but two standard pads in the controller ports. It then answers for
  -- them as well, and the pads and latches above rest.
  ports : Option Ports := none
  oamPage : Option UInt8 := none
  dma : Option Bus.DmaSample := none
  irq : Bool := false
  nmi : Bool := false
  fault : Bool := false
  /-- Listens to both sound sources on every cycle if the caller wants audio. -/
  sampler : Option APU.Sampler := none

/-- Hand both players' buttons to the ports. Some Vs. games seat player 1 at $4017. -/
@[inline] def Devices.hold (s : Devices) (one two : UInt8) : Devices :=
  if s.ppu.cart.pins.crossed then { s with pad1 := two, pad2 := one }
  else { s with pad1 := one, pad2 := two }

abbrev State := Bus.Machine Devices

@[inline] private def onPorts (s : Devices) (change : Ports → Ports) : Devices :=
  match s.ports with
  | none => s
  -- Take the devices out first, so a storage device changes in place.
  | some ports => let s := { s with ports := none }; { s with ports := some (change ports) }

-- The NES-001 clocks a pad when /OE rises. A repeated read holds the line low.
@[inline] private def release (s : Devices) (addr : Nat) : Devices :=
  if s.reading == 0 || s.reading == addr then s else
  if s.ports.isSome then
    onPorts { s with reading := 0 } (·.clock (s.reading - 0x4016) s.cycles) else
  let shift := fun (v : UInt8) => (v >>> 1) ||| 0x80
  if s.strobe then { s with reading := 0 }
  else if s.reading == 0x4016 then { s with reading := 0, latch1 := shift s.latch1 }
  else { s with reading := 0, latch2 := shift s.latch2 }

/-- What a Vs. System puts next to the stick on D1 to D7 of both ports. Switches 1
    and 2 share $4016 with the coins. D7 is low on the only or first console.
    https://www.nesdev.org/wiki/Vs._System#Registers -/
private def panelLines (s : Devices) (port : Nat) : UInt8 :=
  let switches := s.ppu.cart.pins.switches.toUInt8
  if port == 0x4016 then (s.panel &&& (0x64 : UInt8)) ||| ((switches &&& (3 : UInt8)) <<< 3)
  else switches &&& (0xfc : UInt8)

private def externalRead (s : Devices) (a : Nat) : UInt8 × Devices :=
  if a < 0x2000 then (s.ram[a &&& 0x7ff]!, s)
  else if a < 0x4000 then
    let (v, ppu) := PPU.cpuRead s.ppu a
    (v, { s with ppu })
  else
    let (v, cart) := Cartridge.cpuFetch s.ppu.cart a s.openBus s.cycles.toUInt32
    (v, { s with ppu := { s.ppu with cart } })

/-- D0 to D4 of a register when `ports` answers. -/
@[noinline] private def portLines (s : Devices) (port : Nat) : UInt8 :=
  match s.ports with
  | none => 0
  | some ports => ports.lines (port - 0x4016) s.cycles fun socket ↦
      s.ppu.cycles < (s.ppu.sensors.getD socket {}).litUntil

/-- What a famiclone with a bus of its own replaces. The functions below take it as an
    instance and the compiler copies them for each one, so an ordinary console does not
    pay for the choice. -/
class Chipset where
  /-- One dot of the video chip. -/
  dot : PPU.State → PPU.State
  /-- One cycle of the sound chip. -/
  sound : Devices → APU.State
  /-- What answers the CPU, apart from the controller ports. -/
  read : Devices → Nat → UInt8 × Devices
  write : Devices → Nat → UInt8 → Devices
  /-- This address reads the status of the video chip. -/
  isStatus : Devices → Nat → Bool
  /-- Whatever else happens at the end of a CPU cycle. -/
  settle : Devices → Devices

/-- During DMA the 2A03 still decodes the top 11 bits of the halted CPU address.
    The DMA address supplies the low five bits. During a pad conflict the pad
    drives D0..4 longer than the cartridge. The sampled and retained values differ.
    See https://www.nesdev.org/wiki/DMA#Register_conflicts -/
@[specialize] private def read [Chipset] (s : Devices) (addr cpu : Nat) : UInt8 × Devices :=
  let port := (cpu &&& 0xffe0) ||| (addr &&& 31)
  let s := release s port
  if port == 0x4016 || port == 0x4017 then
    let buttons := if port == 0x4016 then (if s.strobe then s.pad1 else s.latch1)
                   -- An empty port reads 0 on D0 even after the eighth clock.
                   -- https://www.nesdev.org/wiki/NES_controller
                   else if !s.pad2Connected then 0
                   else if s.strobe then s.pad2 else s.latch2
    let lines := if s.ports.isSome then portLines s port else buttons &&& 1
    -- Undriven reads already see the controller, including its $20-spaced mirrors.
    let arcade := s.ppu.cart.pins.arcade
    let pins := if arcade then panelLines s port ||| (lines &&& 1)
      else (s.openBus &&& 0xe0) ||| lines
    let (data, s) := Chipset.read { s with openBus := pins } addr
    let held := if arcade then pins else (data &&& 0xe0) ||| lines
    let sample := data &&& held
    (sample, { s with reading := port, openBus := held, internalBus := sample })
  else
    let (data, s) := Chipset.read s addr
    if port == 0x4015 then
      let (v, apu) := APU.readStatus s.apu s.internalBus
      (v, { s with apu, openBus := data, internalBus := v })
    else (data, { s with openBus := data, internalBus := data })

private def writeCart (s : Devices) (a : Nat) (v : UInt8) : Devices :=
  { s with ppu := { s.ppu with cart := Cartridge.cpuWrite s.ppu.cart a v s.cycles.toUInt32 } }

/-- A few mapper chips also watch the writes that the console's chips answer. -/
private def writeConsole (s : Devices) (a : Nat) (v : UInt8) : Devices :=
  if a < 0x2000 then { s with ram := s.ram.set! (a &&& 0x7ff) v }
  else if a < 0x4000 then
    -- An enhanced console has registers of its own from $2010 to $201F. An NES repeats
    -- those of the PPU there. The board that holds them names the first in `writesFrom`.
    if 0x2007 < s.ppu.cart.board.writesFrom && s.ppu.cart.board.writesFrom <= a && a < 0x2020 then s
    else { s with ppu := PPU.cpuWrite s.ppu (s.ppu.cart.video.register a) v }
  else if a == 0x4014 then { s with oamPage := some v }
  else if a == 0x4016 then onPorts { s with out0 := v &&& 1 != 0 } ({ · with written := v &&& 7 })
  else { s with apu := APU.write s.apu a v }

private def write (s : Devices) (a : Nat) (v : UInt8) : Devices :=
  if a >= 0x4018 then writeCart s a v
  else if a >= s.ppu.cart.board.writesFrom then writeCart (writeConsole s a v) a v
  else writeConsole s a v

/-- Every console but the clones below. -/
@[reducible] instance ordinary : Chipset where
  dot := PPU.tick
  sound s := APU.tick s.apu
  read := externalRead
  write := write
  isStatus _ a := a &&& 0xe007 == 0x2002
  settle s := s

@[inline] private def before [Chipset] (s : Devices) : Devices :=
  { s with ppu := Chipset.dot (Chipset.dot s.ppu) }

/-- The rest of a cycle that has address `a` on the bus. -/
@[inline] private def after [Chipset] (s : Devices) (a : Nat) : Devices :=
  -- OUT0 reaches the pad on the get-to-put edge. While high both pads reload.
  let strobe := if s.apu.even then s.out0 else s.strobe
  let s := if strobe || s.strobe then { s with strobe, latch1 := s.pad1, latch2 := s.pad2 } else s
  let s := if s.apu.even then onPorts s (·.settle s.cycles) else s
  let ppu := Chipset.dot s.ppu
  let ppu := if s.ppu.region.hasFourthDot s.cycles then Chipset.dot ppu else ppu
  let irq := APU.irq s.apu || Cartridge.irq ppu.cart
  let ppu := { ppu with cart := Cartridge.tick ppu.cart a }
  let apu := Chipset.sound s
  let s := Chipset.settle { s with ppu, apu, cycles := s.cycles + 1, nmi := PPU.nmi ppu, irq }
  match s.sampler with
  | none => s
  | some r => { s with sampler := some (r.tick s.apu fun _ ↦ Cartridge.level s.ppu.cart) }

@[specialize] private def readOne [Chipset] (s : Devices) (a : Nat) : UInt8 × Devices :=
  let (v, next) := read (before s) a a
  let next := after next a
  -- D7 latches at the port transfer. Sample the sprite pins after the trailing
  -- dot's pre-render clear, before newly evaluated hits reach those pins.
  -- A sprite bit is high in this interval if set before and still set afterward.
  -- https://github.com/100thCoin/AccuracyCoin/blob/725a87f0/AccuracyCoin.asm#L1786-L1803
  if Chipset.isStatus next a then
    let high := next.ppu.status ||| next.ppu.cart.video.signature
    let data := (v &&& 0x9f) ||| (high &&& v &&& 0x60)
    (data, { next with openBus := data, internalBus := data
                       ppu := { next.ppu with latch := data } })
  else (v, next)

@[specialize] private def writeOne [Chipset] (s : Devices) (a : Nat) (v : UInt8) : Devices :=
  after (Chipset.write { before (release s 0) with openBus := v, internalBus := v } a v) a

/-- The address that a halted CPU reads on idle cycles, and the one that selects its
    registers during a transfer. A 2A03 repeats the interrupted read. A register then
    sees it more than once. The 2A07 fixed that in a way that nobody has explained yet.
    Here its halted CPU touches no register at all.
    https://www.nesdev.org/wiki/DMA#Register_conflicts -/
private def halted (region : Region) (a : Nat) : Nat × Nat :=
  if region == .pal && 0x2000 ≤ a && a < 0x4020 then (0x4018, 0) else (a, a)

/-- A write cannot halt the CPU. Both DMA engines wait for the next read.
    A DMC get can displace an OAM get. Each OAM put needs a completed get. -/
@[specialize] private def transfer [Chipset] (s : Devices) (halt a : Nat) : Devices := Id.run do
  let (halt, _) := halted s.ppu.region halt
  let (a, select) := halted s.ppu.region a
  let page := s.oamPage
  let mut index := if page.isSome then 0 else 256
  let base := (page.getD 0).toNat <<< 8
  let mut data : Option UInt8 := none
  let mut dmc := APU.fetch s.apu
  let mut delay := 1
  let mut nmi := s.nmi
  let mut edge := false
  let mut irq := false
  let mut bus := (readOne { s with oamPage := none } halt).2
  let firstNmi := bus.nmi
  -- This limit is a fault detector, never a successful truncated transfer.
  for _ in [:1024] do
    edge := edge || (bus.nmi && !nmi)
    irq := irq || bus.irq
    nmi := bus.nmi
    if dmc.isNone then
      dmc := APU.fetch bus.apu
      delay := 2
    if index == 256 && dmc.isNone then
      return { bus with dma := some { nmiEdge := edge, nmi, irq, firstNmi } }
    if bus.apu.even then
      if dmc.isSome && delay == 0 then
        let (sample, next) := read (before bus) (dmc.getD 0) select
        bus := after { next with apu := APU.supply next.apu sample } (dmc.getD 0)
        dmc := none
      else if index < 256 then
        let (v, next) := read (before bus) (base + index) select
        bus := after next (base + index)
        data := some v
      else bus := (readOne bus a).2
    else if let some v := data then
      bus := writeOne bus 0x2004 v
      data := none
      index := index + 1
    else bus := (readOne bus a).2
    delay := delay - 1
  return { bus with fault := true }

-- A stalled page-crossing read can change address after the first halt cycle.
@[specialize] private def readHeld [Chipset] (s : Devices) (halt resume : Nat) : UInt8 × Devices :=
  let s := if s.dma.isSome then { s with dma := none } else s
  if s.oamPage.isSome || (APU.fetch s.apu).isSome || APU.abortHalt s.apu then
    readOne (transfer s halt resume) resume
  else readOne s halt

@[specialize] def cpuRead [Chipset] (s : Devices) (a : Nat) : UInt8 × Devices := readHeld s a a

@[specialize] def cpuWrite [Chipset] (s : Devices) (a : Nat) (v : UInt8) : Devices :=
  writeOne { s with dma := none } a v

@[specialize] def interface [Chipset] : Bus.Interface Devices where
  read s addr := let (v, next) := cpuRead s addr; (v.toNat, next)
  readHeld := some fun s halt resume =>
    let (v, next) := readHeld s halt resume
    (v.toNat, next)
  write s addr v := cpuWrite s addr v.toUInt8
  signals s := (s.nmi, s.irq)
  dma s := s.dma
  -- Immediate LXA loads both A and X in this profile. SingleStepTests uses $EE.
  lxaMask := 0xff

/-! ## The UM6578 -/

/-- The enhanced mode of the chip. Before a program unlocks it, the chip is an ordinary
    console. -/
@[reducible] def enhanced : Chipset where
  dot := Um6578.dot
  sound s :=
    let apu := APU.tick s.apu
    if s.apu.channelWrite &&& 0xfffb != 0x4003 then apu else
    Um6578.keepPhase (APU.tick { s.apu with channelWrite := 0 }) apu s.apu.channelWrite
  read s a :=
    if a < 0x800 then (s.ram[a]!, s)
    else
      let (v, ppu) := Um6578.cpuRead s.ppu a s.openBus s.cycles
      let low := if a == 0x4026 then (s.ports.map (·.pullsLow)).getD 0 else 0
      (v &&& ~~~low, { s with ppu })
  write s a v :=
    if 0x4000 ≤ a && a < 0x4018 then write s a v
    else if a < 0x800 then { s with ram := s.ram.set! a v }
    else { s with ppu := Um6578.cpuWrite s.ppu a v s.cycles }
  isStatus _ a := a == 0x2002
  settle s :=
    { s with irq := s.irq || (Um6578.chip s.ppu).pending != 0, ppu := Um6578.tick s.ppu }

/-- A running transfer takes CPU cycles before the next access, either all of them or
    every second one. The program does not notice more than the lost time. Nobody has
    documented what a sample fetch does in between. Here it waits for the CPU. -/
private def steal (s : Devices) : Devices := Id.run do
  let _ := enhanced
  let mut s := s
  for _ in [:32768] do
    let some move := Um6578.nextMove s.ppu | return s
    s := before (release s 0)
    let (v, next) := match move.source with
      | .bus a => Chipset.read s a
      | .rom place => (Um6578.romRead s.ppu.cart place, s)
    s := { next with openBus := v, internalBus := v }
    s := if move.toBus then Chipset.write s move.target v
      else { s with ppu.cart := Um6578.videoWrite s.ppu.cart move.target v }
    s := after { s with ppu := Um6578.finishMove s.ppu } move.target
    if !move.fast then return s
  return s

private def um6578 : Bus.Interface Devices :=
  let bus := @interface enhanced
  { bus with
    read := fun s addr ↦ bus.read (steal s) addr
    readHeld := bus.readHeld.map fun read s halt resume ↦ read (steal s) halt resume
    write := fun s addr v ↦ bus.write (steal s) addr v }

private def unlocked (s : Devices) : Bool :=
  s.ppu.cart.console == .um6578 && Um6578.enhanced s.ppu.cart

/-- Side-effect-free observation. The caller must use cpuRead to execute a bus cycle. -/
def peek (s : State) (addr : Nat) : UInt8 :=
  let chips := if unlocked s.bus then enhanced else ordinary
  (@read chips s.bus (addr &&& 65535) addr).1

/-- A cold boot fixes the RAM pattern, the CPU/PPU phase and whether DMA
    starts on a get or a put. These choices precede all seven reset reads. -/
structure PowerOn where
  ram : Fin 2048 → UInt8 := fun _ ↦ 0
  dot : Fin 3 := 0
  getFirst : Bool := true
  pad2Connected : Bool := true

def powerWith (cart : Cartridge.State) (profile : PowerOn) (video := true) : State :=
  let cpu : CPU.State := ⟨0,0,0,0,0x24,0,fun _ => 0⟩
  let ram : ByteArray := ⟨Array.ofFn profile.ram⟩
  -- Every falling M2 edge stays aligned to the selected CPU/PPU phase.
  let cart := Cartridge.alignClock cart profile.dot.val
  let initial : PPU.State := if video then PPU.init cart else
    { PPU.init cart with pixels := { framebuffer := ByteArray.empty, emphasis := ByteArray.empty } }
  let ppu := { initial with dot := profile.dot.val, cycles := profile.dot.val }
  -- Shift the entire audio clock. Flipping just the DMA bit would put
  -- the DMC shifter and frame sequencer on the wrong half-cycle.
  let apu := { APU.init cart.region with inhibit := cart.startup == .clone }
  let apu := if profile.getFirst then apu else APU.tick apu
  ((Bus.reset interface).run { cpu, bus := { ram, ppu, apu, pad2Connected := profile.pad2Connected } }).2

def power (cart : Cartridge.State) : State := powerWith cart {}

/-- The header chooses the region and its usual startup unless the caller does. -/
def load (rom : ByteArray) (region : Option Region := none) (startup : Option Startup := none) :
    Except String State := do
  let cart ← Cartridge.parseWith .compatibility rom region startup
  return power cart

/-- A cold start with a disk in the drive. The caller supplies the BIOS. -/
def loadDisk (bios image : ByteArray) : Except String State := do
  return power (← Cartridge.parseDisk bios image)

private def onCart (s : State) (f : Cartridge.State → Cartridge.State) : State :=
  { s with bus.ppu.cart := f s.bus.ppu.cart }

/-- Change the disk between pictures. Zero ejects it. A program notices a swap
    only if the drive was empty for a few pictures. -/
def insertSide (s : State) (side : Nat) : Except String State := do
  let cart ← Cartridge.insertSide s.bus.ppu.cart side
  return onCart s fun _ ↦ cart

/-- Move a key between pictures on a keyboard that is plugged into the cartridge. -/
def typeKey (s : State) (code : UInt8) : Except String State := do
  let cart ← Cartridge.typeKey s.bus.ppu.cart code
  return onCart s fun _ ↦ cart

/-- Work the coin slots and the service button of a Vs. System. A coin holds its
    line for 40ms to 70ms, which is from 3 to 4 pictures. -/
def setPanel (s : State) (coin1 coin2 service : Bool) : State :=
  let bit := fun (on : Bool) (b : UInt8) ↦ if on then b else 0
  { s with bus.panel := bit coin1 0x20 ||| bit coin2 0x40 ||| bit service 4 }

/-- Set the DIP switches of a Vs. System. Bit 0 is switch 1. -/
def setSwitches (s : State) (switches : UInt8) : State :=
  onCart s (Cartridge.withSwitches · switches.toUInt32)

/-- The beam of a Famicom goes on while the player holds the button, and an NMI that the
    program left on can strike right after it lets go. Nobody can aim for the few cycles
    before the program turns it off. Let go at the top of the next picture, where the
    power switch starts as well. -/
private def holdReset (s : Devices) : Devices := Id.run do
  let mut bus := s
  -- A picture takes at most 35,464 cycles.
  for _ in [:36000] do
    if bus.ppu.frame != s.ppu.frame then return bus
    bus := (readOne bus 0).2
  return bus

/-- An NES-001 restarts its picture, so there the button decides the phase. -/
private def restartsPicture (cart : Cartridge.State) : Bool :=
  cart.console != .um6578 && cart.startup == .nes001

private def resetChips (s : Devices) : Devices :=
  let ppu := s.ppu
  let ppu := if ppu.cart.console == .um6578 then Um6578.reset ppu
    else if restartsPicture ppu.cart then PPU.softReset ppu else ppu
  { s with
    apu := APU.softReset s.apu
    oamPage := none
    dma := none
    ppu := { ppu with cart := Cartridge.softReset ppu.cart } }

/-- Press reset. -/
def softReset (s : State) : State :=
  let bus := resetChips s.bus
  let bus := if restartsPicture bus.ppu.cart then bus else holdReset bus
  ((Bus.reset interface).run { s with bus }).2

private def stepOrdinary (s : State) : State := ((Bus.step interface).run s).2

/-- The chip changes its mode between two instructions. -/
private def stepUm6578 (s : State) : State :=
  let s := if unlocked s.bus then ((Bus.step um6578).run s).2 else stepOrdinary s
  -- A register does this at once, and nobody holds a button.
  if Um6578.wantsReset s.bus.ppu then
    ((Bus.reset interface).run { s with bus := resetChips s.bus }).2
  else s

/-- The step of this console. A caller with many steps chooses once. -/
private def stepOf : ConsoleKind → State → State
  | .um6578 => stepUm6578
  | _ => stepOrdinary

def step (s : State) : State := stepOf s.bus.ppu.cart.console s

/-- Stop at CPU jam or the first instruction boundary at or after the
    next scanline 240 dot 0. Hold input through any DMA stalls. -/
def runFrameOrJam (s : State) (pad1 pad2 : UInt8) : Except String State := do
  unless s.bus.pad2Connected || pad2 == 0 do throw "controller 2 is disconnected"
  unless s.bus.ports.isNone || pad1 ||| pad2 == 0 do throw "hand the connected devices their input with press"
  let completed := fun (p : PPU.State) => p.frame + (if p.scanline >= 240 then 1 else 0)
  let startFrame := completed s.bus.ppu
  let step := stepOf s.bus.ppu.cart.console
  let mut current := {s with bus := s.bus.hold pad1 pad2}
  -- An instruction takes at least two cycles and a picture at most 35,464.
  for _ in [:18000] do
    current := step current
    if current.jammed then return current
    if current.bus.fault then throw "DMA failed to finish"
    if completed current.bus.ppu != startFrame then return current
  throw "no frame boundary within 18000 instructions"

/-- Plug in other devices, one for each socket. Do this right after power-on. -/
def connect (s : State) (devices : List Ports.Device) : Except String State := do
  let ports ← Ports.connect devices
  return { s with bus := { s.bus with ports := some ports, ppu.sensors := ports.sensors #[] } }

/-- Hand each connected device its input for the next picture. -/
def press (s : State) (inputs : List Ports.Input) : Except String State := do
  let some ports := s.bus.ports | throw "connect the devices first"
  let ports ← ports.press inputs s.bus.cycles
  return { s with bus := { s.bus with ports := some ports, ppu.sensors := ports.sensors s.bus.ppu.sensors } }

/-- A jam is a terminal CPU state. Ordinary callers require a complete picture. -/
def runFrame (s : State) (pad1 pad2 : UInt8) : Except String State := do
  let state ← runFrameOrJam s pad1 pad2
  if state.jammed then throw s!"CPU jam after {state.bus.cycles} cycles"
  return state

private theorem onPorts_cycles (s : Devices) (change : Ports → Ports) :
    (onPorts s change).cycles = s.cycles := by
  unfold onPorts
  split <;> rfl

private theorem release_cycles (s : Devices) (a : Nat) :
    (release s a).cycles = s.cycles := by
  unfold release
  repeat' first | rfl | rw [onPorts_cycles] | split

private theorem write_cycles (s : Devices) (a : Nat) (v : UInt8) :
    (write s a v).cycles = s.cycles := by
  unfold write writeConsole writeCart
  repeat' first | rfl | rw [onPorts_cycles] | split

@[simp] private theorem ordinary_settle (s : Devices) : Chipset.settle s = s := rfl
@[simp] private theorem ordinary_write (s : Devices) (a : Nat) (v : UInt8) :
    Chipset.write s a v = write s a v := rfl
@[simp] private theorem ordinary_read (s : Devices) (a : Nat) :
    Chipset.read s a = externalRead s a := rfl

private theorem after_cycles (s : Devices) (a : Nat) : (after s a).cycles = s.cycles + 1 := by
  unfold after
  simp only [ordinary_settle]
  repeat' first | rfl | rw [onPorts_cycles] | split

/-- Even a pending DMA must wait for a read. No CPU write takes a second cycle. -/
theorem cpuWrite_cycles (s : Devices) (a : Nat) (v : UInt8) :
    (cpuWrite s a v).cycles = s.cycles + 1 := by
  simp only [cpuWrite, writeOne, after_cycles, ordinary_write, write_cycles, before, release_cycles]

private theorem external_cycles (s : Devices) (a : Nat) :
    (externalRead s a).2.cycles = s.cycles := by
  unfold externalRead
  repeat' first | rfl | split

private theorem read_cycles (s : Devices) (a cpu : Nat) :
    (read s a cpu).2.cycles = s.cycles := by
  unfold read
  dsimp only
  repeat' first | split | simp only [ordinary_read, external_cycles, release_cycles]

/-- A CPU read takes one cycle if neither DMA engine requests a halt. -/
theorem cpuRead_cycles (s : Devices) (a : Nat) (page : s.oamPage = none)
    (sample : APU.fetch s.apu = none) (abort : APU.abortHalt s.apu = false) :
    (cpuRead s a).2.cycles = s.cycles + 1 := by
  unfold cpuRead readHeld
  split <;> simp [page, sample, abort, readOne, before] <;>
    split <;> simp [after_cycles, read_cycles]
end Lemurs.NES.Console
