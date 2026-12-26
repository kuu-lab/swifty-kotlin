import ParserProofs.Annotation
import ParserProofs.JsExportableToFile

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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
end

section
namespace ParserProofs.Runtime.JsStaticValidation

open ParserProofs.JsStaticValidation

structure Input where
  origin : Option Origin
  target : Option ParserProofs.AnnotationUseSiteTarget.Target
  isMember : Bool
  inCompanion : Bool
  declarationPublic : Bool
  getterVisibility : Option Bool
  setterVisibility : Option Bool
  isConst : Bool

structure Result where
  site : Option Site
  outsideCompanion : Bool
  nonPublic : Bool
  constProperty : Bool

-- @describe scalar ParserProofs.Runtime.JsStaticValidation.run
def run (input : Input) : Result :=
  match input.origin.bind (fun origin => resolveSite origin input.target) with
  | none => ⟨none, false, false, false⟩
  | some site =>
    let result := diagnostics site input.isMember input.inCompanion
      input.declarationPublic input.getterVisibility input.setterVisibility input.isConst
    ⟨some site, result.outsideCompanion, result.nonPublic, result.constProperty⟩

end ParserProofs.Runtime.JsStaticValidation
end
