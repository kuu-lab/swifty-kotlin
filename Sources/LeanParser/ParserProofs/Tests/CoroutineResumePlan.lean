import ParserProofs.CoroutineResumePlan

namespace ParserProofs.Tests.CoroutineResumePlan

private def input (f t r m o p : Bool) : ResumeInput := {
  isFirstBlock := f
  hasTransition := t
  hasThrownResultSlot := r
  isMutexAcquisition := m
  hasOverrideSlot := o
  hasPlanSlot := p
}

#guard needsDispatcherEntry (input true false false false false false) == true
#guard needsDispatcherEntry (input false true false false false false) == true
#guard needsDispatcherEntry (input false false false false false false) == false
#guard exceptionRoute (input false true true false false false) == .copyIntoThrownSlot
#guard exceptionRoute (input false true false false false false) == .exitContinuationAndRethrow
#guard skipCancellationCheck (input false true false true false false) == true
#guard skipCancellationCheck (input false true false false false false) == false
#guard slotSource (input false false false false true true) == .override
#guard slotSource (input false false false false false true) == .plan
#guard slotSource (input false false false false false false) == .none
#guard decodeInput (encodeInput (input true true false true false true)) == input true true false true false true

end ParserProofs.Tests.CoroutineResumePlan
