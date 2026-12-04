namespace ParserProofs.ConstPropertyValidation

inductive AnnotationKind where
  | inferred
  | primitive
  | string
  | other
  deriving DecidableEq

def invalidType (annotation : AnnotationKind) (isNonNull : Bool) : Bool :=
  match annotation with
  | .inferred => false
  | .primitive | .string => !isNonNull
  | .other => true

structure HeaderDiagnostics where
  mutableProperty : Bool
  customGetter : Bool
  missingInitializer : Bool
  invalidType : Bool

def headerDiagnostics (isVar hasGetter hasInitializer : Bool)
    (annotation : AnnotationKind) (isNonNull : Bool) : HeaderDiagnostics :=
  ⟨isVar, hasGetter, !hasGetter && !hasInitializer, invalidType annotation isNonNull⟩

theorem getter_excludes_missing_initializer (isVar hasInitializer : Bool)
    (annotation : AnnotationKind) (isNonNull : Bool) :
    (headerDiagnostics isVar true hasInitializer annotation isNonNull).missingInitializer = false :=
  rfl

theorem invalid_type_iff (annotation : AnnotationKind) (isNonNull : Bool) :
    invalidType annotation isNonNull = true ↔
      annotation = .other ∨
        ((annotation = .primitive ∨ annotation = .string) ∧ isNonNull = false) := by
  cases annotation <;> cases isNonNull <;> decide

inductive OwnerSite where
  | file
  | function
  | object
  | companion
  | otherNominal
  deriving DecidableEq

def invalidPosition (site : OwnerSite) : Bool :=
  match site with
  | .file | .object | .companion => false
  | .function | .otherNominal => true

theorem invalid_position_iff (site : OwnerSite) :
    invalidPosition site = true ↔ site = .function ∨ site = .otherNominal := by
  cases site <;> decide

end ParserProofs.ConstPropertyValidation
