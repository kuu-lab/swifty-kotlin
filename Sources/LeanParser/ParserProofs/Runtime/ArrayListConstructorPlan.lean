import ParserProofs.ArrayListConstructorPlan

namespace ParserProofs.Runtime.ArrayListConstructorPlan

structure Input where
  argumentCount : UInt64
  signatureParameterCount : UInt64
  hasResolvedConstructor : UInt8
  signatureParameterIsCollection : UInt8
  firstArgumentIsCollection : UInt8
  secondArgumentIsCollection : UInt8

structure Result where
  dropSyntheticReceiver : UInt8
  action : UInt8

private def actionCode : ParserProofs.ArrayListConstructorPlan.Action → UInt8
  | .empty => 0
  | .collectionCopy => 1
  | .initialCapacity => 2

-- @describe scalar
def run (input : Input) : Result := Id.run do
  let decision := ParserProofs.ArrayListConstructorPlan.plan {
    argumentCount := input.argumentCount.toNat
    signatureParameterCount := input.signatureParameterCount.toNat
    hasResolvedConstructor := input.hasResolvedConstructor == 1
    signatureParameterIsCollection := input.signatureParameterIsCollection == 1
    firstArgumentIsCollection := input.firstArgumentIsCollection == 1
    secondArgumentIsCollection := input.secondArgumentIsCollection == 1
  }
  return {
    dropSyntheticReceiver := if decision.dropSyntheticReceiver then 1 else 0
    action := actionCode decision.action
  }

end ParserProofs.Runtime.ArrayListConstructorPlan
