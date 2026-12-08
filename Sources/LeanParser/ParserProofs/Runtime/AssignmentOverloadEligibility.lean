import ParserProofs.AssignmentOverloadEligibility
import ParserProofs.Runtime.CoroutineReachabilityScan

namespace ParserProofs.Runtime.AssignmentOverloadEligibility

open ParserProofs.AssignmentOverloadEligibility (hasReachableMark)

structure Input where
  graphWords : Array UInt64

structure Result where
  valid : Bool
  eligible : Bool

-- @describe word
def run (input : Input) : Result :=
  match CoroutineReachabilityScan.decodeGraph input.graphWords with
  | none => ⟨false, false⟩
  | some graph => ⟨true, hasReachableMark graph⟩

end ParserProofs.Runtime.AssignmentOverloadEligibility
