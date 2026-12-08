/-
Record-shaped power-assert capture collection for the generated word binding.
-/
import ParserProofs.PowerAssertCaptures

namespace ParserProofs.Runtime.PowerAssertCaptures

open ParserProofs.PowerAssertCaptures

structure PowerAssertCapturesInput where
  words : Array UInt64
  rootIndex : UInt64
  baseOffset : UInt64

structure PowerAssertCapturesResult where
  valid : UInt8
  captures : Array UInt64

-- @describe word
def run (input : PowerAssertCapturesInput) : PowerAssertCapturesResult :=
  let words := input.words.map UInt64.toNat
  match collectWire words input.rootIndex.toNat input.baseOffset.toNat with
  | none => ⟨0, #[]⟩
  | some captures => ⟨1, encodeCaptures captures⟩

end ParserProofs.Runtime.PowerAssertCaptures
