import ParserProofs.ErasedBridgeChecks

namespace ParserProofs.Runtime.ErasedBridgeCastDecision

structure DecisionInput where
  dispatchIsSubtype : UInt8

structure DecisionResult where
  needsCast : UInt8

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  if ParserProofs.ErasedBridgeChecks.needsArgumentCast (input.dispatchIsSubtype != 0) then ⟨1⟩ else ⟨0⟩

end ParserProofs.Runtime.ErasedBridgeCastDecision
