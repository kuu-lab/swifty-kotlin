namespace ParserProofs.TypeQualifierCallPath

inductive Step where
  | name
  | member (hasTypeArguments hasValueArguments isExplicitCall : Bool)
  | call (hasTypeArguments hasValueArguments isTypeQualifier : Bool)
  deriving DecidableEq, Repr

structure Plan where
  segmentStarts : Array Nat
  isQualified : Bool
  deriving DecidableEq, Repr

private def walk (index : Nat) (result : Plan) (hasArguments : Bool) : List Step → Option Plan
  | [] => some result
  | .member hasTypeArguments false false :: rest =>
    walk (index + 1)
      ⟨result.segmentStarts.push index, result.isQualified || hasArguments⟩ hasTypeArguments rest
  | .call hasTypeArguments false true :: rest =>
    walk (index + 1) result (hasArguments || hasTypeArguments) rest
  | _ => none

def plan : List Step → Option Plan
  | .name :: rest => walk 1 ⟨#[0], false⟩ false rest
  | _ => none

@[simp] theorem nameOnly : plan [.name] = some ⟨#[0], false⟩ := rfl

@[simp] theorem explicitMemberRejected (hasTypeArguments hasValueArguments : Bool) (rest : List Step) :
    plan (.name :: .member hasTypeArguments hasValueArguments true :: rest) = none := by
  cases hasValueArguments <;> rfl

@[simp] theorem memberWithValueArgumentsRejected (hasTypeArguments isExplicitCall : Bool) (rest : List Step) :
    plan (.name :: .member hasTypeArguments true isExplicitCall :: rest) = none := rfl

@[simp] theorem ordinaryCallRejected (hasTypeArguments hasValueArguments : Bool) (rest : List Step) :
    plan (.name :: .call hasTypeArguments hasValueArguments false :: rest) = none := by
  cases hasValueArguments <;> rfl

@[simp] theorem qualifierCallWithValueArgumentsRejected (hasTypeArguments : Bool) (rest : List Step) :
    plan (.name :: .call hasTypeArguments true true :: rest) = none := rfl

theorem trailingQualifierCallKeepsNamedForm (hasTypeArguments : Bool) :
    plan [.name, .member false false false, .call hasTypeArguments false true] =
      some ⟨#[0, 1], false⟩ := rfl

theorem qualifierCallWithTypeArgumentsQualifiesNextSegment (hasTypeArguments : Bool) :
    plan [.name, .call true false true, .member hasTypeArguments false false] =
      some ⟨#[0, 2], true⟩ := rfl

end ParserProofs.TypeQualifierCallPath
