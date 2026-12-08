/-
Record-shaped flat string return restore decision for the generated scalar binding.
-/
import ParserProofs.FlatStringReturn

namespace ParserProofs.Runtime.FlatStringReturn

structure RestoreScalarInput where
  resultIsAggregate : UInt8
  bridgeable : UInt8

structure RestoreScalarResult where
  mode : UInt8

-- @describe scalar
def run (input : RestoreScalarInput) : RestoreScalarResult :=
  match ParserProofs.restoreMode (input.resultIsAggregate != 0) (input.bridgeable != 0) with
  | .aggregate => ⟨0⟩
  | .bridged => ⟨1⟩
  | .failure => ⟨2⟩

end ParserProofs.Runtime.FlatStringReturn
