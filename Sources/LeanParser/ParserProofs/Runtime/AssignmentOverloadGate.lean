import ParserProofs.AssignmentOverloadEligibility

namespace ParserProofs.Runtime.AssignmentOverloadGate

open ParserProofs.AssignmentOverloadEligibility (Gate checkProperty)

structure Input where
  markedProperties : Array UInt64
  targetProperty : Option UInt64
  hasMarkedTypes : Bool

structure Result where
  gate : Gate

-- @describe word
def run (input : Input) : Result :=
  match input.targetProperty with
  | some prop => ⟨checkProperty input.markedProperties prop input.hasMarkedTypes⟩
  | none => ⟨if input.hasMarkedTypes then .needsGraph else .reject⟩

end ParserProofs.Runtime.AssignmentOverloadGate
