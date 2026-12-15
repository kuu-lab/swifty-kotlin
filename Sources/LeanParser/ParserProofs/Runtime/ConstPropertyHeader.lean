import ParserProofs.ConstPropertyValidation

namespace ParserProofs.Runtime.ConstPropertyHeader

open ParserProofs.ConstPropertyValidation

structure Input where
  isVar : Bool
  hasGetter : Bool
  hasInitializer : Bool
  annotation : AnnotationKind
  isNonNull : Bool

structure Result where
  mutableProperty : Bool
  customGetter : Bool
  missingInitializer : Bool
  invalidType : Bool

-- @describe scalar
def run (input : Input) : Result :=
  let diagnostics := headerDiagnostics input.isVar input.hasGetter
    input.hasInitializer input.annotation input.isNonNull
  ⟨diagnostics.mutableProperty, diagnostics.customGetter,
    diagnostics.missingInitializer, diagnostics.invalidType⟩

end ParserProofs.Runtime.ConstPropertyHeader
