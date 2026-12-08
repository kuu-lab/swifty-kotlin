import ParserProofs.JsFileNameAnnotationArguments

namespace ParserProofs.Runtime.JsFileNameAnnotationArguments

open ParserProofs.JsFileNameAnnotationArguments

structure Input where
  kind : UInt8
  argumentCount : UInt64
  evidence : UInt8

structure Result where
  decision : UInt8

private def decodeKind : UInt8 → Option AnnotationKind
  | 0 => some .fileName
  | 1 => some .experimentalMarker
  | _ => none

private def decodeEvidence : UInt8 → Option ArgumentEvidence
  | 0 => some .uninspected
  | 1 => some .string
  | 2 => some .nonStringConstant
  | 3 => some .nonStringLiteral
  | 4 => some .unresolved
  | _ => none

private def encodeDecision : Decision → UInt8
  | .accepted => 0
  | .inspectArgument => 1
  | .fileNameArity => 2
  | .markerArity => 3
  | .typeMismatch => 4
  | .notConstant => 5

-- @describe word
def run (input : Input) : Result :=
  match decodeKind input.kind, decodeEvidence input.evidence with
  | some kind, some evidence => ⟨encodeDecision (decide kind input.argumentCount.toNat evidence)⟩
  | _, _ => ⟨255⟩

end ParserProofs.Runtime.JsFileNameAnnotationArguments
