import ParserProofs.SamWithReceiverSelection
import ParserProofs.Runtime.PluginSelection

namespace ParserProofs.Runtime.SamWithReceiverSelection

open ParserProofs.SamWithReceiverSelection
open ParserProofs.Runtime.PluginSelection

structure ScanInput where
  bytes : ByteArray
  matchAnnotations : Bool

structure ScanResult where
  words : Array UInt64

private def readCandidate (bytes : ByteArray) (position : Nat) : Option (Candidate × Nat) := do
  let (flags, position) ← readWord bytes position
  let (annotations, position) ← readAnnotations bytes position
  some (⟨flags.testBit 0, flags.testBit 1, flags.testBit 2, flags.testBit 3, annotations⟩, position)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes (readCandidate input.bytes) with
  | none => ⟨#[]⟩
  | some (triggers, candidates) =>
    let selected := if input.matchAnnotations then select triggers candidates else selectShapes candidates
    ⟨packSelection selected⟩

end ParserProofs.Runtime.SamWithReceiverSelection
