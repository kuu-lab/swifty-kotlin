import ParserProofs.JsFileNameAnnotationArguments

namespace ParserProofs.Runtime.JsFileNameAnnotationArguments

open ParserProofs.JsFileNameAnnotationArguments

structure Input where
  kind : AnnotationKind
  argumentCount : UInt64
  evidence : ArgumentEvidence

structure Result where
  decision : Decision

-- @describe word
def run (input : Input) : Result :=
  ⟨decide input.kind input.argumentCount.toNat input.evidence⟩

end ParserProofs.Runtime.JsFileNameAnnotationArguments
