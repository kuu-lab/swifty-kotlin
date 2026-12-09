namespace ParserProofs.JavaPlatformNullReturningSignatures

inductive TypeKind where
  | other
  | typeParameter
  | classType
  | stringOrAny
  deriving DecidableEq

inductive ReturnAdjustment where
  | keep
  | makePlatform
  | makePlatformWithArguments
  deriving DecidableEq

def returnAdjustment (kind : TypeKind) (nullable isClassParameter : Bool) : ReturnAdjustment :=
  if !nullable then .keep else
    match kind with
    | .other => .keep
    | .typeParameter => if isClassParameter then .makePlatform else .keep
    | .classType => .makePlatformWithArguments
    | .stringOrAny => .makePlatform

def adjustArgument (kind : TypeKind) : Bool :=
  match kind with
  | .typeParameter => true
  | _ => false

theorem rewritesArgumentsIffNullableClass (kind : TypeKind) (nullable isClassParameter : Bool) :
    returnAdjustment kind nullable isClassParameter = .makePlatformWithArguments ↔
      kind = .classType ∧ nullable = true := by
  cases kind <;> cases nullable <;> cases isClassParameter <;> decide

theorem adjustsReturnOnlyIffNullableStringAnyOrClassParameter
    (kind : TypeKind) (nullable isClassParameter : Bool) :
    returnAdjustment kind nullable isClassParameter = .makePlatform ↔
      nullable = true ∧ (kind = .stringOrAny ∨ (kind = .typeParameter ∧ isClassParameter = true)) := by
  cases kind <;> cases nullable <;> cases isClassParameter <;> decide

theorem adjustsArgumentIffTypeParameter (kind : TypeKind) :
    adjustArgument kind = true ↔ kind = .typeParameter := by
  cases kind <;> decide

end ParserProofs.JavaPlatformNullReturningSignatures
