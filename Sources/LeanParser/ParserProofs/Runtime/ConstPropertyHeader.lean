import ParserProofs.ConstPropertyValidation

namespace ParserProofs.Runtime.ConstPropertyHeader

open ParserProofs.ConstPropertyValidation

structure Input where
  isVar : UInt8
  hasGetter : UInt8
  hasInitializer : UInt8
  annotation : UInt8
  isNonNull : UInt8

structure Result where
  mutableProperty : UInt8
  customGetter : UInt8
  missingInitializer : UInt8
  invalidType : UInt8

private def decodeAnnotation : UInt8 → AnnotationKind
  | 0 => .inferred
  | 1 => .primitive
  | 2 => .string
  | _ => .other

-- @describe scalar
def run (input : Input) : Result :=
  let diagnostics := headerDiagnostics (input.isVar != 0) (input.hasGetter != 0)
    (input.hasInitializer != 0) (decodeAnnotation input.annotation) (input.isNonNull != 0)
  ⟨diagnostics.mutableProperty.toUInt8, diagnostics.customGetter.toUInt8,
    diagnostics.missingInitializer.toUInt8, diagnostics.invalidType.toUInt8⟩

end ParserProofs.Runtime.ConstPropertyHeader
