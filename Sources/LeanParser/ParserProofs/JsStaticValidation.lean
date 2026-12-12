import ParserProofs.AnnotationUseSiteTarget

namespace ParserProofs.JsStaticValidation

open ParserProofs.AnnotationUseSiteTarget (Target)

inductive Origin where
  | function
  | property
  | getter
  | setter
  deriving DecidableEq

inductive Site where
  | function
  | property
  | getter
  | setter
  deriving DecidableEq

def resolveSite (origin : Origin) (target : Option Target) : Option Site :=
  match origin, target with
  | .function, _ => some .function
  | .property, none | .property, some .property => some .property
  | .property, some .get | .getter, _ => some .getter
  | .property, some .set | .setter, _ => some .setter
  | .property, some _ => none

def isPublicAt (site : Site) (declarationPublic : Bool) (getterPublic setterPublic : Option Bool) : Bool :=
  let getter := getterPublic.getD declarationPublic
  let setter := setterPublic.getD declarationPublic
  match site with
  | .function => declarationPublic
  | .property => declarationPublic && getter && setter
  | .getter => getter
  | .setter => setter

structure Diagnostics where
  outsideCompanion : Bool
  nonPublic : Bool
  constProperty : Bool
  deriving DecidableEq

def diagnostics (site : Site) (isMember inCompanion declarationPublic : Bool)
    (getterPublic setterPublic : Option Bool) (isConst : Bool) : Diagnostics :=
  ⟨isMember && !inCompanion, !isPublicAt site declarationPublic getterPublic setterPublic,
    decide (site = .property) && isConst⟩

theorem property_routing (target : Option Target) :
    resolveSite .property target =
      match target with
      | none | some .property => some .property
      | some .get => some .getter
      | some .set => some .setter
      | _ => none := by
  cases target with
  | none => rfl
  | some target => cases target <;> rfl

theorem accessor_routing_uses_origin (target : Option Target) :
    resolveSite .getter target = some .getter ∧ resolveSite .setter target = some .setter :=
  ⟨rfl, rfl⟩

theorem property_public_iff_all_public (declarationPublic : Bool) (getter setter : Option Bool) :
    isPublicAt .property declarationPublic getter setter = true ↔
      declarationPublic = true ∧ getter.getD declarationPublic = true ∧
        setter.getD declarationPublic = true := by
  simp [isPublicAt, Bool.and_eq_true, and_assoc]

theorem accessor_visibility_is_local (declarationPublic : Bool) (getter setter : Option Bool) :
    isPublicAt .getter declarationPublic getter setter = getter.getD declarationPublic ∧
      isPublicAt .setter declarationPublic getter setter = setter.getD declarationPublic :=
  ⟨rfl, rfl⟩

theorem diagnostics_exact (site : Site) (isMember inCompanion declarationPublic : Bool)
    (getter setter : Option Bool) (isConst : Bool) :
    let result := diagnostics site isMember inCompanion declarationPublic getter setter isConst
    (result.outsideCompanion = true ↔ isMember = true ∧ inCompanion = false) ∧
    (result.nonPublic = true ↔ isPublicAt site declarationPublic getter setter = false) ∧
    (result.constProperty = true ↔ site = .property ∧ isConst = true) := by
  simp [diagnostics]

end ParserProofs.JsStaticValidation
