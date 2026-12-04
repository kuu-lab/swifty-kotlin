import ParserProofs.AssignmentOverloadEligibility
import ParserProofs.Runtime.CoroutineReachabilityScan

namespace ParserProofs.Runtime.AssignmentOverloadEligibility

open ParserProofs.AssignmentOverloadEligibility (decideEligibility)

structure Input where
  graphWords : Array UInt64
  propertyMarked : Bool
  hasMarkedTypes : Bool

structure Result where
  valid : Bool
  needsGraph : Bool
  eligible : Bool

def run (input : Input) : Result :=
  let graph := CoroutineReachabilityScan.decodeGraph input.graphWords
  if !input.graphWords.isEmpty && graph.isNone then ⟨false, false, false⟩
  else match decideEligibility input.propertyMarked input.hasMarkedTypes graph with
    | none => ⟨true, true, false⟩
    | some eligible => ⟨true, false, eligible⟩

end ParserProofs.Runtime.AssignmentOverloadEligibility
