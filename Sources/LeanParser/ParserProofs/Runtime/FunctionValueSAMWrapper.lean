import ParserProofs.FunctionValueSAMWrapper

namespace ParserProofs.Runtime.FunctionValueSAMWrapper

open ParserProofs.FunctionValueSAMWrapper

structure Input where
  sourceCanBeNull : UInt8
  targetCanBeNull : UInt8
  hasInvoke : UInt8

structure Result where
  planCode : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨match plan (input.sourceCanBeNull != 0) (input.targetCanBeNull != 0) (input.hasInvoke != 0) with
  | .noWrapper => 0
  | .direct => 1
  | .nullPreserving => 2⟩

end ParserProofs.Runtime.FunctionValueSAMWrapper
