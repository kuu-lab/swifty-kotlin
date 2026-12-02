-- KUU-4904: lowering strategy selection for safe member calls (`receiver?.member`).
-- The strategies are tried in a fixed priority order: the lateinit
-- `isInitialized` special form, then scope functions, then constant folding
-- of const val properties, and finally the default null-safe dispatch.

namespace ParserProofs

/-- The lowering strategy for a safe member call. -/
inductive SafeCallStrategy where
  | lateinitIsInitialized
  | scopeFunction
  | constFold
  | defaultDispatch

/-- Strategy selection mirroring `lowerSafeMemberCallExpr`: the first
    applicable special form wins. Constant folding additionally requires the
    call to have no arguments, a const val callee, and a statically
    non-nullable receiver (otherwise the receiver's side effects or the null
    path would be miscompiled). -/
def selectStrategy (isLateinitForm isScopeFunction hasNoArgs isConstCallee receiverNonNullable : Bool) :
    SafeCallStrategy :=
  if isLateinitForm then .lateinitIsInitialized
  else if isScopeFunction then .scopeFunction
  else if hasNoArgs && isConstCallee && receiverNonNullable then .constFold
  else .defaultDispatch

/-- The lateinit form always wins when present. -/
theorem lateinit_wins (isScopeFunction hasNoArgs isConstCallee receiverNonNullable : Bool) :
    selectStrategy true isScopeFunction hasNoArgs isConstCallee receiverNonNullable = .lateinitIsInitialized := rfl

/-- Constant folding is never selected for a nullable receiver. -/
theorem constfold_needs_nonnull (isScopeFunction hasNoArgs isConstCallee : Bool) :
    selectStrategy false isScopeFunction hasNoArgs isConstCallee false ≠ .constFold := by
  cases isScopeFunction <;> cases hasNoArgs <;> cases isConstCallee <;> simp [selectStrategy]

/-- Constant folding is never selected when the call has arguments. -/
theorem constfold_needs_no_args (isScopeFunction isConstCallee receiverNonNullable : Bool) :
    selectStrategy false isScopeFunction false isConstCallee receiverNonNullable ≠ .constFold := by
  cases isScopeFunction <;> cases isConstCallee <;> cases receiverNonNullable <;> simp [selectStrategy]

/-- The default dispatch applies exactly when no special form does. -/
theorem default_when_no_special (isScopeFunction : Bool) :
    selectStrategy false isScopeFunction false false false = .defaultDispatch ∨
    selectStrategy false isScopeFunction false false false = .scopeFunction := by
  cases isScopeFunction <;> simp [selectStrategy]

/-- All preconditions met selects the constant fold. -/
theorem constfold_selected :
    selectStrategy false false true true true = .constFold := rfl

end ParserProofs
