import ParserProofs.JsExportableToFile

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.JsExportableType

open ParserProofs.JsExportableType

structure ScanInput where
  bytes : ByteArray
  nodeCount : UInt64
  edgeCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.JsExportableType.run
def run (input : ScanInput) : ScanResult :=
  let legal := isExportable input.bytes.toList input.nodeCount.toNat input.edgeCount.toNat
  ⟨#[if legal then 1 else 0]⟩

end ParserProofs.Runtime.JsExportableType
end

section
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

-- @describe word ParserProofs.Runtime.JsFileNameAnnotationArguments.run
def run (input : Input) : Result :=
  match decodeKind input.kind, decodeEvidence input.evidence with
  | some kind, some evidence => ⟨encodeDecision (decide kind input.argumentCount.toNat evidence)⟩
  | _, _ => ⟨255⟩

end ParserProofs.Runtime.JsFileNameAnnotationArguments
end
