/-
Record-shaped coroutine resume decision for the generated scalar binding.
-/
import ParserProofs.CoroutineResumePlan

namespace ParserProofs.Runtime.CoroutineResumePlan

structure ResumeScalarInput where
  isFirstBlock : UInt8
  hasTransition : UInt8
  hasThrownResultSlot : UInt8
  isMutexAcquisition : UInt8
  hasOverrideSlot : UInt8
  hasPlanSlot : UInt8

structure ResumeScalarResult where
  needsDispatcherEntry : UInt8
  exceptionRoute : UInt8
  skipCancellationCheck : UInt8
  slotSource : UInt8

private def boolOf (tag : UInt8) : Bool := tag != 0

-- @describe scalar
def run (input : ResumeScalarInput) : ResumeScalarResult :=
  let semantic : ParserProofs.ResumeInput := {
    isFirstBlock := boolOf input.isFirstBlock
    hasTransition := boolOf input.hasTransition
    hasThrownResultSlot := boolOf input.hasThrownResultSlot
    isMutexAcquisition := boolOf input.isMutexAcquisition
    hasOverrideSlot := boolOf input.hasOverrideSlot
    hasPlanSlot := boolOf input.hasPlanSlot
  }
  let routeTag : UInt8 := match ParserProofs.exceptionRoute semantic with
    | .copyIntoThrownSlot => 0
    | .exitContinuationAndRethrow => 1
  let sourceTag : UInt8 := match ParserProofs.slotSource semantic with
    | .none => 0
    | .plan => 1
    | .override => 2
  {
    needsDispatcherEntry := if ParserProofs.needsDispatcherEntry semantic then 1 else 0
    exceptionRoute := routeTag
    skipCancellationCheck := if ParserProofs.skipCancellationCheck semantic then 1 else 0
    slotSource := sourceTag
  }

end ParserProofs.Runtime.CoroutineResumePlan
