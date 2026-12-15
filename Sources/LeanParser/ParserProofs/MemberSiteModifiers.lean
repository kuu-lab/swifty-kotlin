namespace ParserProofs.MemberSiteModifiers

inductive Owner where
  | interface | annotationClass
  deriving DecidableEq

inductive Member where
  | function | property | nestedNominal
  deriving DecidableEq

inductive Modifier where
  | internalScope | privateScope | protectedScope | final | external | override
  deriving DecidableEq

inductive Diagnostic where
  | modifier (modifier : Modifier)
  | overrideKeyword
  deriving DecidableEq

def plan (owner : Owner) (member : Member) (present covered : Modifier → Bool)
    (hasOverrideKeyword : Bool) : List Diagnostic :=
  let uncovered := fun modifier => present modifier && !covered modifier
  match owner with
  | .interface =>
    ([.internalScope, .final].filter uncovered).map Diagnostic.modifier ++
      (if member == .function && present .external then [.modifier .external] else [])
  | .annotationClass =>
    if member == .nestedNominal then []
    else
      ([.privateScope, .protectedScope, .internalScope, .override].filter uncovered).map fun modifier =>
        if modifier == .override && hasOverrideKeyword then .overrideKeyword else .modifier modifier

theorem coveredInterfaceModifiers (member : Member) (present : Modifier → Bool)
    (hasOverrideKeyword : Bool) :
    plan .interface member present (fun _ => true) hasOverrideKeyword =
      if member == .function && present .external then [.modifier .external] else [] := by
  simp [plan, List.filter]

theorem coveredAnnotationModifiers (member : Member) (present : Modifier → Bool)
    (hasOverrideKeyword : Bool) :
    plan .annotationClass member present (fun _ => true) hasOverrideKeyword = [] := by
  simp [plan, List.filter]

end ParserProofs.MemberSiteModifiers
