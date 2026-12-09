import ParserProofs.ArrayMemberFallback

namespace ParserProofs.Runtime.ArrayMemberFallback

structure Input where
  memberTag : UInt8
  argumentCount : UInt8

structure Result where
  supported : UInt8
  arityValid : UInt8
  returnsCollection : UInt8
  resultKind : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let decision := ParserProofs.arrayMemberFallbackDecision input.memberTag input.argumentCount
  ⟨decision.supported, decision.arityValid, decision.returnsCollection, decision.resultKind⟩

end ParserProofs.Runtime.ArrayMemberFallback
