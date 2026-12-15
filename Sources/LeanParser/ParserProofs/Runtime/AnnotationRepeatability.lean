import ParserProofs.AnnotationRepeatability

open ParserProofs.AnnotationRepeatability

namespace ParserProofs.Runtime.AnnotationRepeatability

structure Input where
  hasRepeatable : Bool
  hasJvmRepeatable : Bool

structure Result where
  reject : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨rejectDuplicate input.hasRepeatable input.hasJvmRepeatable⟩

end ParserProofs.Runtime.AnnotationRepeatability
