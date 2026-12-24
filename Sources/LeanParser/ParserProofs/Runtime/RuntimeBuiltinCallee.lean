import ParserProofs.StdlibRuntimeCallPlans

namespace ParserProofs.Runtime.RuntimeBuiltinCallee

structure Input where
  calleeKind : ParserProofs.RuntimeBuiltinKind
  argumentCount : UInt8
  firstArgumentKind : ParserProofs.RuntimeBuiltinArgumentKind
  secondArgumentKind : ParserProofs.RuntimeBuiltinArgumentKind

structure Result where
  decision : ParserProofs.RuntimeBuiltinCalleeDecision

-- @describe scalar
def run (input : Input) : Result :=
  ⟨ParserProofs.selectRuntimeBuiltinCallee
    input.calleeKind
    input.argumentCount.toNat
    input.firstArgumentKind
    input.secondArgumentKind⟩

end ParserProofs.Runtime.RuntimeBuiltinCallee
