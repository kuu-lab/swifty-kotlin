import ParserProofs.JsStaticValidation
import ParserProofs.Runtime.AnnotationUseSiteTarget

namespace ParserProofs.Runtime.JsStaticValidation

open ParserProofs.JsStaticValidation

structure Input where
  origin : UInt8
  target : UInt8
  isMember : UInt8
  inCompanion : UInt8
  declarationPublic : UInt8
  getterVisibility : UInt8
  setterVisibility : UInt8
  isConst : UInt8

structure Result where
  site : UInt8
  diagnostics : UInt8

def decodeOrigin : UInt8 → Option Origin
  | 1 => some .function
  | 2 => some .property
  | 3 => some .getter
  | 4 => some .setter
  | _ => none

def decodeVisibility : UInt8 → Option Bool
  | 1 => some true
  | 2 => some false
  | _ => none

def encodeSite : Site → UInt8
  | .function | .property => 1
  | .getter => 2
  | .setter => 3

def encodeDiagnostics (result : Diagnostics) : UInt8 :=
  (if result.outsideCompanion then 1 else 0) |||
  (if result.nonPublic then 2 else 0) |||
  (if result.constProperty then 4 else 0)

-- @describe scalar
def run (input : Input) : Result :=
  let target := if input.target == 255 then none
    else some (ParserProofs.Runtime.AnnotationUseSiteTarget.decodeTarget input.target)
  match (decodeOrigin input.origin).bind (fun origin => resolveSite origin target) with
  | none => ⟨0, 0⟩
  | some site =>
    ⟨encodeSite site, encodeDiagnostics (diagnostics site (input.isMember != 0) (input.inCompanion != 0)
      (input.declarationPublic != 0) (decodeVisibility input.getterVisibility)
      (decodeVisibility input.setterVisibility) (input.isConst != 0))⟩

end ParserProofs.Runtime.JsStaticValidation
