namespace ParserProofs

inductive RuntimeBuiltinKind where
  | other
  | primitiveArray
  | regex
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
  deriving DecidableEq

def selectRuntimeBuiltinCallee
    (calleeKind : RuntimeBuiltinKind)
    (argumentCount : Nat)
    (_firstArgumentKind : RuntimeBuiltinArgumentKind)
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

end ParserProofs
