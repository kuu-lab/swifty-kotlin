import ParserProofs.AnnotationRepeatability

open ParserProofs.AnnotationRepeatability

namespace ParserProofs.Runtime.AnnotationRepeatability

structure Input where
  hasRepeatable : UInt8
  hasJvmRepeatable : UInt8

structure Result where
  reject : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if rejectDuplicate (input.hasRepeatable != 0) (input.hasJvmRepeatable != 0) then 1 else 0⟩

end ParserProofs.Runtime.AnnotationRepeatability
