/-
Word-ABI wrapper for the symbol-backed Flow consume ownership decision.
-/
import ParserProofs.FlowHandleConsumePlan

namespace ParserProofs.Runtime.FlowHandleConsumePlan

structure Input where
  isSymbolBacked : UInt8
  hasRemainingConsumes : UInt8
  remainingConsumes : UInt64
  isLiveAfter : UInt8

structure Result where
  valid : UInt8
  retainForConsume : UInt8
  updatesRemainingConsumes : UInt8
  remainingConsumes : UInt64
  releaseAfterConsume : UInt8

private def asTag (value : Bool) : UInt8 := if value then 1 else 0

-- @describe word
def run (input : Input) : Result :=
  let decision := ParserProofs.FlowHandleConsumePlan.plan {
    isSymbolBacked := input.isSymbolBacked != 0
    remainingConsumes := if input.hasRemainingConsumes != 0 then some input.remainingConsumes.toNat else none
    isLiveAfter := input.isLiveAfter != 0
  }
  let (updates, remaining) := match decision.updatedRemainingConsumes with
    | some count => ((1 : UInt8), UInt64.ofNat count)
    | none => ((0 : UInt8), input.remainingConsumes)
  {
    valid := 1
    retainForConsume := asTag decision.retainForConsume
    updatesRemainingConsumes := updates
    remainingConsumes := remaining
    releaseAfterConsume := asTag decision.releaseAfterConsume
  }

end ParserProofs.Runtime.FlowHandleConsumePlan
