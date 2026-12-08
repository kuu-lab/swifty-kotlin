/-
Record-shaped string-template scan for the generated scan binding.
Events are flattened (type, start, end) triples in the trailing array.
-/
import ParserProofs.TemplateScan

namespace ParserProofs.Runtime.TemplateScan

open ParserProofs

structure Input where
  bytes : ByteArray
  pos : UInt64
  depth : UInt64

structure Result where
  stopReason : UInt64
  depthAtStop : UInt64
  events : Array UInt64

private def flattenEvents (events : List (Nat × Nat × Nat)) : Array UInt64 := Id.run do
  let mut words := #[]
  for (ty, start, stop) in events do
    words := words.push (UInt64.ofNat ty)
    words := words.push (UInt64.ofNat start)
    words := words.push (UInt64.ofNat stop)
  return words

-- @describe word
def run (input : Input) : Result :=
  match tsScanBody input.bytes.data.toList input.pos.toNat input.depth.toNat with
  | .pause d events => ⟨0, UInt64.ofNat d, flattenEvents events⟩
  | .terminal events => ⟨1, 0, flattenEvents events⟩

end ParserProofs.Runtime.TemplateScan
