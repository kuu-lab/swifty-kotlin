import ParserProofs.AssignmentOverloadEligibility

namespace ParserProofs.Runtime.AssignmentOverloadGate

open ParserProofs.AssignmentOverloadEligibility (checkProperty)

/-- Property IDs occupy 32 bits. UInt64.max represents an absent target symbol. -/
structure Input where
  markedProperties : Array UInt64
  targetProperty : UInt64
  hasMarkedTypes : Bool

structure Result where
  needsGraph : Bool
  eligible : Bool

-- @describe word
def run (input : Input) : Result :=
  match checkProperty input.markedProperties input.targetProperty input.hasMarkedTypes with
  | .reject => ⟨false, false⟩
  | .eligible => ⟨false, true⟩
  | .needsGraph => ⟨true, false⟩

end ParserProofs.Runtime.AssignmentOverloadGate
