import Lemurs.NES.DiagnosticCLI
import Lemurs.NES.Console

/-! Run a pinned NTSC diagnostic against a fresh Lean console. See Diagnostics.md. -/
namespace Lemurs.NES.Diagnostics

private def manifest := include_str "Tests/suites.sha256"

private def cases := (DiagnosticCLI.parseManifest manifest).getD []

#guard cases.length == 68
#guard (DiagnosticCLI.parseManifest (manifest ++ manifest)).isNone

-- Count the required button presses so skipping a reset cannot produce a pass.
private def expectedResets (name : String) : Nat :=
  if name == "apu_reset/4017_written.nes" then 2
  else if name.startsWith "apu_reset/" || name.startsWith "cpu_reset/" then 1
  else 0

private inductive Phase where
  | starting
  | running
  | waiting (due : Nat)
  | restarting
  deriving BEq

private def Phase.describe : Phase → String
  | .starting => "waiting for start"
  | .running => "running"
  | .waiting due => s!"reset due at frame {due}"
  | .restarting => "waiting for restart"

private inductive Action where
  | advance (phase : Phase)
  | reset
  | finish
  | reject (reason : String)
  deriving BEq

private def observe (phase : Phase) (frame : Nat) (signature : Bool) (code : UInt8) : Action :=
  if !signature then
    match phase with
    | .starting | .restarting => .advance phase
    | _ => .reject "lost signature"
  else
    match phase, code with
    | .starting, 0x80 | .running, 0x80 | .restarting, 0x80 => .advance .running
    | .running, 0x81 => .advance (.waiting (frame + 7))
    | .waiting due, 0x81 => if frame ≥ due then .reset else .advance phase
    | .restarting, 0x81 => .advance phase -- The previous request can persist across reset.
    | .running, c => if c < 0x80 then .finish else .reject "invalid status"
    | _, _ => .reject "invalid status transition"

private def message (peek : Nat → UInt8) : Except String String := do
  let mut bytes := ByteArray.empty
  for address in [0x6004:0x8000] do
    let b := peek address
    if b == 0 then
      let some text := String.fromUTF8? bytes | throw "invalid UTF-8 text"
      return text.trimAscii.toString
    bytes := bytes.push b
  throw "unterminated text"

private def passes (code : UInt8) (text : String) (resets expected : Nat) : Bool :=
  code == 0 && (text.splitOn "\n").getLast? == some "Passed" && resets == expected

#guard observe .starting 1 false 0 == .advance .starting
#guard observe .starting 1 true 0 == .reject "invalid status transition"
#guard observe .starting 2 true 0x80 == .advance .running
#guard observe .running 3 false 0 == .reject "lost signature"
#guard observe .running 3 true 0x82 == .reject "invalid status"
#guard observe .running 3 true 0x81 == .advance (.waiting 10)
#guard observe (.waiting 10) 9 true 0 == .reject "invalid status transition"
#guard observe (.waiting 10) 9 true 0x81 == .advance (.waiting 10)
#guard observe (.waiting 10) 10 true 0x81 == .reset
#guard observe .restarting 20 true 0x81 == .advance .restarting
#guard observe .restarting 21 true 0 == .reject "invalid status transition"
#guard observe .restarting 22 true 0x80 == .advance .running
#guard observe .running 23 true 0 == .finish
#guard
  let bytes := "test\nPassed\n\x00Ignored".toUTF8
  let result := message fun a ↦ bytes[a - 0x6004]?.getD 0
  let text := result.toOption.getD ""
  passes 0 text 1 1 && !passes 2 text 1 1 && !passes 0 text 0 1 &&
    !passes 0 "Not Passed" 0 0 && !passes 0 "Passed\nDone" 0 0
#guard !(message fun _ ↦ 65).isOk
#guard !(message fun a ↦ if a == 0x6004 then 0xff else 0).isOk

private def signed (nes : Console.State) : Bool :=
  Console.peek nes 0x6001 == 0xde && Console.peek nes 0x6002 == 0xb0 &&
    Console.peek nes 0x6003 == 0x61

-- Only report diagnostic output when the ROM advertises valid text.
private def context (nes : Console.State) : String :=
  if !signed nes then "no signature"
  else
    let status := (Console.peek nes 0x6000).toBitVec.toHex.toUpper
    let detail := match message (Console.peek nes) with
      | .ok text => toString (repr text)
      | .error e => e
    s!"status=${status} {detail}"

private def run (rom : ByteArray) (limit expected : Nat) : Except String String := do
  let mut nes ← Console.load rom
  let mut phase := Phase.starting
  let mut resets := 0
  for frame in [1:limit + 1] do
    match Console.runFrame nes 0 0 with
    | .error reason => throw s!"frame {frame} resets={resets} {reason}"
    | .ok next => nes := next
    let code := Console.peek nes 0x6000
    match observe phase frame (signed nes) code with
    | .advance next => phase := next
    | .reset =>
      nes := Console.softReset nes
      resets := resets + 1
      phase := .restarting
    | .reject reason =>
      throw s!"{frame}f resets={resets} {reason} {context nes}"
    | .finish =>
      let summary := s!"{frame}f resets={resets} code=${code.toBitVec.toHex.toUpper}"
      let text ← (message (Console.peek nes)).mapError fun e ↦ s!"{summary} {e}"
      unless passes code text resets expected do
        let note := if resets != expected then s!" expected {expected} resets" else ""
        throw s!"{summary}{note} {repr text}"
      return summary
  throw s!"timeout {limit}f resets={resets} {phase.describe} {context nes}"

def cli : List String → IO UInt32 :=
  DiagnosticCLI.cli "nes-test" "suites.sha256" cases fun name image limit ↦
    IO.ofExcept (run image limit (expectedResets name))

end Lemurs.NES.Diagnostics

def main := Lemurs.NES.Diagnostics.cli
