namespace ParserProofs

inductive RuntimeBuiltinKind where
  | other
  | primitiveArray
  | regex
  | stringBuilder
  deriving DecidableEq

inductive RuntimeBuiltinArgumentKind where
  | unresolved
  | string
  | charSequence
  | setLike
  | other
  deriving DecidableEq

inductive RuntimeBuiltinCalleeDecision where
  | noRewrite
  | primitiveArray
  | regexPattern
  | regexOption
  | regexOptions
  | stringBuilderEmpty
  | stringBuilderString
  | stringBuilderCharSequence
  | stringBuilderCapacity
  | stringBuilderUnresolved
  deriving DecidableEq

def selectRuntimeBuiltinCallee
    (calleeKind : RuntimeBuiltinKind)
    (argumentCount : Nat)
    (firstArgumentKind : RuntimeBuiltinArgumentKind)
    (secondArgumentKind : RuntimeBuiltinArgumentKind) : RuntimeBuiltinCalleeDecision :=
  match calleeKind with
  | .other => .noRewrite
  | .primitiveArray => if argumentCount == 1 then .primitiveArray else .noRewrite
  | .regex =>
      match argumentCount, secondArgumentKind with
      | 1, _ => .regexPattern
      | 2, .setLike => .regexOptions
      | 2, _ => .regexOption
      | _, _ => .noRewrite
  | .stringBuilder =>
      match argumentCount, firstArgumentKind with
      | 0, _ => .stringBuilderEmpty
      | 1, .string => .stringBuilderString
      | 1, .charSequence => .stringBuilderCharSequence
      | 1, .unresolved => .stringBuilderUnresolved
      | 1, .setLike => .stringBuilderCapacity
      | 1, .other => .stringBuilderCapacity
      | _, _ => .noRewrite

theorem primitiveArrayRequiresOneArgument
    (argumentCount : Nat)
    (first second : RuntimeBuiltinArgumentKind)
    (h : argumentCount ≠ 1) :
    selectRuntimeBuiltinCallee .primitiveArray argumentCount first second = .noRewrite := by
  simp [selectRuntimeBuiltinCallee, h]

theorem regexArityIsChecked
    (argumentCount : Nat)
    (first second : RuntimeBuiltinArgumentKind)
    (notOne : argumentCount ≠ 1)
    (notTwo : argumentCount ≠ 2) :
    selectRuntimeBuiltinCallee .regex argumentCount first second = .noRewrite := by
  cases argumentCount <;> simp_all [selectRuntimeBuiltinCallee]

theorem regexSetArgumentSelectsOptions (first : RuntimeBuiltinArgumentKind) :
    selectRuntimeBuiltinCallee .regex 2 first .setLike = .regexOptions := by
  cases first <;> decide

theorem regexNonSetArgumentSelectsOption (first second : RuntimeBuiltinArgumentKind)
    (h : second ≠ .setLike) :
    selectRuntimeBuiltinCallee .regex 2 first second = .regexOption := by
  cases first <;> cases second <;> simp_all [selectRuntimeBuiltinCallee]

theorem stringBuilderArityIsChecked (first second : RuntimeBuiltinArgumentKind) :
    selectRuntimeBuiltinCallee .stringBuilder 2 first second = .noRewrite := by
  cases first <;> cases second <;> decide

theorem stringBuilderRequiresZeroOrOneArgument
    (argumentCount : Nat)
    (first second : RuntimeBuiltinArgumentKind)
    (notZero : argumentCount ≠ 0)
    (notOne : argumentCount ≠ 1) :
    selectRuntimeBuiltinCallee .stringBuilder argumentCount first second = .noRewrite := by
  cases argumentCount <;> simp_all [selectRuntimeBuiltinCallee]

theorem stringBuilderArgumentKindSelectsConstructor (second : RuntimeBuiltinArgumentKind) :
    selectRuntimeBuiltinCallee .stringBuilder 1 .string second = .stringBuilderString ∧
    selectRuntimeBuiltinCallee .stringBuilder 1 .charSequence second = .stringBuilderCharSequence ∧
    selectRuntimeBuiltinCallee .stringBuilder 1 .setLike second = .stringBuilderCapacity ∧
    selectRuntimeBuiltinCallee .stringBuilder 1 .other second = .stringBuilderCapacity ∧
    selectRuntimeBuiltinCallee .stringBuilder 1 .unresolved second = .stringBuilderUnresolved := by
  cases second <;> decide

end ParserProofs
