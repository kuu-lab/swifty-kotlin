/-
Record-shaped NominalAlignment decision for the generated scalar binding.
-/
import ParserProofs.NominalAlignment

namespace ParserProofs.Runtime.NominalAlignment

structure DecisionInput where
  nullabilityOk : UInt8
  sameSymbol : UInt8
  reachable : UInt8

structure DecisionResult where
  tag : UInt8

private def isValid (tag : UInt8) : Bool := tag != 0

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  match ParserProofs.alignNominal (isValid input.nullabilityOk) (isValid input.sameSymbol) (isValid input.reachable) with
  | .reject => ⟨0⟩
  | .direct => ⟨1⟩
  | .lifted => ⟨2⟩

end ParserProofs.Runtime.NominalAlignment
