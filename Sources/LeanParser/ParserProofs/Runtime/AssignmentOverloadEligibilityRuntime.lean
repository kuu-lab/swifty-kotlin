import ParserProofs.AssignmentOverloadEligibility
import ParserProofs.Runtime.CoroutineGCRuntime

namespace ParserProofs.Runtime.AssignmentOverloadEligibility

open ParserProofs.AssignmentOverloadEligibility (hasReachableMark)

structure Input where
  graphWords : Array UInt64

structure Result where
  valid : Bool
  eligible : Bool

-- @describe word ParserProofs.Runtime.AssignmentOverloadEligibility.run
def run (input : Input) : Result :=
  match CoroutineReachabilityScan.decodeGraph input.graphWords with
  | none => ⟨false, false⟩
  | some graph => ⟨true, hasReachableMark graph⟩

end ParserProofs.Runtime.AssignmentOverloadEligibility

namespace ParserProofs.Runtime.AssignmentOverloadGate

open ParserProofs.AssignmentOverloadEligibility (Gate checkProperty)

structure Input where
  markedProperties : Array UInt64
  targetProperty : Option UInt64
  hasMarkedTypes : Bool

structure Result where
  gate : Gate

-- @describe word ParserProofs.Runtime.AssignmentOverloadGate.run
def run (input : Input) : Result :=
  match input.targetProperty with
  | some prop => ⟨checkProperty input.markedProperties prop input.hasMarkedTypes⟩
  | none => ⟨if input.hasMarkedTypes then .needsGraph else .reject⟩

end ParserProofs.Runtime.AssignmentOverloadGate
