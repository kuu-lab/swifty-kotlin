import ParserProofs.ContextualFunctionConversion

namespace ParserProofs.Runtime.ContextualFunctionConversion

structure Input where
  sourceContexts : UInt64
  sourceHasReceiver : Bool
  sourceParams : UInt64
  targetContexts : UInt64
  targetHasReceiver : Bool
  targetParams : UInt64

structure Result where
  accepted : Bool
  contextEnd : UInt64
  paramsStart : UInt64

-- @describe word
def run (input : Input) : Result :=
  match ParserProofs.ContextualFunctionConversion.plan input.sourceContexts.toNat
    input.sourceHasReceiver input.sourceParams.toNat input.targetContexts.toNat
    input.targetHasReceiver input.targetParams.toNat with
  | none => ⟨false, 0, 0⟩
  | some layout => ⟨true, layout.contextEnd.toUInt64, layout.paramsStart.toUInt64⟩

end ParserProofs.Runtime.ContextualFunctionConversion
