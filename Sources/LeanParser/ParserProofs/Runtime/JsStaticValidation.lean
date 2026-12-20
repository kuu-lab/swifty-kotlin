import ParserProofs.JsStaticValidation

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

-- @describe scalar
def run (input : Input) : Result :=
  match input.origin.bind (fun origin => resolveSite origin input.target) with
  | none => ⟨none, false, false, false⟩
  | some site =>
    let result := diagnostics site input.isMember input.inCompanion
      input.declarationPublic input.getterVisibility input.setterVisibility input.isConst
    ⟨some site, result.outsideCompanion, result.nonPublic, result.constProperty⟩

end ParserProofs.Runtime.JsStaticValidation
