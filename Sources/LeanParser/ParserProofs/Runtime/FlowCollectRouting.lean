import ParserProofs.FlowArgumentToCollect

namespace ParserProofs.Runtime.FlowCollectRouting

structure Input where
  operation : UInt64
  argumentCount : UInt64
  hasFlowHandle : Bool
  hasRealDeclaration : Bool

structure Verdict where
  target : UInt64
  argumentLayout : UInt64

-- @describe word
def run (input : Input) : Verdict :=
  let plan := ParserProofs.FlowCollectRouting.route
    ⟨input.operation, input.argumentCount, input.hasFlowHandle, input.hasRealDeclaration⟩
  ⟨plan.target, plan.argumentLayout⟩

end ParserProofs.Runtime.FlowCollectRouting
