import ParserProofs.IterationResolutionPlans

namespace ParserProofs.Runtime.LoopOperatorLookup

open ParserProofs.LoopOperatorResolution

structure Input where
  step : UInt8
  outcome : UInt8

structure Result where
  nextStep : UInt8

private def decodeStep : UInt8 → Option LookupStep
  | 0 => some .direct
  | 1 => some .memberExtension
  | 2 => some .scopedExtension
  | _ => none

private def decodeOutcome : UInt8 → Option LookupOutcome
  | 0 => some .noCandidates
  | 1 => some .unresolvedCall
  | 2 => some .resolvedCall
  | 3 => some .receiversExhausted
  | _ => none

private def encodeStep : LookupStep → UInt8
  | .direct => 0
  | .memberExtension => 1
  | .scopedExtension => 2
  | .accept => 3
  | .stop => 4

-- @describe scalar
def run (input : Input) : Result :=
  match decodeStep input.step, decodeOutcome input.outcome with
  | some step, some outcome => ⟨encodeStep (nextLookup step outcome)⟩
  | _, _ => ⟨255⟩

end ParserProofs.Runtime.LoopOperatorLookup
