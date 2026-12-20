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
  kind : AnnotationKind
  argumentCount : UInt64
  evidence : ArgumentEvidence

structure Result where
  decision : Decision

-- @describe word ParserProofs.Runtime.JsFileNameAnnotationArguments.run
def run (input : Input) : Result :=
  ⟨decide input.kind input.argumentCount.toNat input.evidence⟩

end ParserProofs.Runtime.JsFileNameAnnotationArguments
end
