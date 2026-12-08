/-
Record-shaped regular-string body scan for the generated scan binding.
Events are flattened into the trailing array as (type, start, end) triplets.
-/
import ParserProofs.StringBodyScan

namespace ParserProofs.Runtime.StringBodyScan

open ParserProofs

structure Input where
  bytes : Array UInt64

structure Result where
  terminated : Bool
  consumed : UInt64
  events : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let outcome := sbScanBody (input.bytes.toList.map UInt64.toNat)
  let events := outcome.events.foldl (fun acc (ty, s, e) =>
    acc.push (UInt64.ofNat ty) |>.push (UInt64.ofNat s) |>.push (UInt64.ofNat e)) #[]
  ⟨outcome.terminated, UInt64.ofNat outcome.consumed, events⟩

end ParserProofs.Runtime.StringBodyScan
