import ParserProofs.FlowRewriteCandidate

namespace ParserProofs.Runtime.FlowRewriteCandidate

structure FlowRewriteScalarInput where
  hasSymbol : UInt8
  symbolIsSynthetic : UInt8
  symbolIsSourceBacked : UInt8
  linkNameIsSourceBacked : UInt8
  calleeTag : UInt8
  argumentCount : UInt8
  hasIntegerRuntimeTag : UInt8
  runtimeTag : UInt8

structure FlowRewriteScalarResult where
  isRewriteCandidate : UInt8
  isTransformEmitCall : UInt8

-- @describe scalar
def run (input : FlowRewriteScalarInput) : FlowRewriteScalarResult :=
  let decision := ParserProofs.flowRewriteDecision {
    hasSymbol := input.hasSymbol
    symbolIsSynthetic := input.symbolIsSynthetic
    symbolIsSourceBacked := input.symbolIsSourceBacked
    linkNameIsSourceBacked := input.linkNameIsSourceBacked
    calleeTag := input.calleeTag
    argumentCount := input.argumentCount
    hasIntegerRuntimeTag := input.hasIntegerRuntimeTag
    runtimeTag := input.runtimeTag
  }
  {
    isRewriteCandidate := if decision.isRewriteCandidate then 1 else 0
    isTransformEmitCall := if decision.isTransformEmitCall then 1 else 0
  }

end ParserProofs.Runtime.FlowRewriteCandidate
