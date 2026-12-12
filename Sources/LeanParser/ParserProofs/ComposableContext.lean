set_option warningAsError true

namespace ParserProofs.ComposableContext

/-- Bit layout for one enclosing lambda in the generated typed bridge. -/
def disallowedBit : UInt64 := 1
def composableBit : UInt64 := 2
def inlineLambdaBit : UInt64 := 4
def inlineAnonymousFunctionBit : UInt64 := 8

def hasFact (facts bit : UInt64) : Bool :=
  (facts &&& bit) != 0

/-- The two facts emitted by composable context validation. -/
structure CompositionState where
  allowed : Bool
  isReadOnly : Bool
  deriving DecidableEq, Repr

def initialState : CompositionState :=
  ⟨false, false⟩

/-- A composable enclosing function enables composition and contributes its
    read-only bit. A suppressed non-composable function enables composition but
    never makes the context read-only. -/
def functionState (hasFunction isComposable isReadOnly isSuppressed : Bool) : CompositionState :=
  if hasFunction && isComposable then
    ⟨true, isReadOnly⟩
  else if hasFunction && isSuppressed then
    ⟨true, false⟩
  else
    initialState

/-- Apply one enclosing lambda in source nesting order. Disallowed and
    non-inline lambdas reset both facts; composable lambdas enable composition
    without changing read-only state; inline lambdas and inline anonymous
    functions are transparent. -/
def applyLambdaTransition (state : CompositionState) (facts : UInt64) : CompositionState :=
  if hasFact facts disallowedBit then
    ⟨false, false⟩
  else if hasFact facts composableBit then
    { state with allowed := true }
  else if !hasFact facts inlineLambdaBit && !hasFact facts inlineAnonymousFunctionBit then
    ⟨false, false⟩
  else
    state

/-- Evaluate the function context and then every enclosing lambda in the same
    order as the production implementation. -/
def evaluate
    (lambdaFacts : Array UInt64)
    (hasFunction isComposable isReadOnly isSuppressed : Bool) : CompositionState :=
  lambdaFacts.foldl applyLambdaTransition (functionState hasFunction isComposable isReadOnly isSuppressed)

def allowsComposition
    (lambdaFacts : Array UInt64)
    (hasFunction isComposable isReadOnly isSuppressed : Bool) : Bool :=
  (evaluate lambdaFacts hasFunction isComposable isReadOnly isSuppressed).allowed

def isReadOnlyComposition
    (lambdaFacts : Array UInt64)
    (hasFunction isComposable isReadOnly isSuppressed : Bool) : Bool :=
  (evaluate lambdaFacts hasFunction isComposable isReadOnly isSuppressed).isReadOnly

theorem composable_function_carries_readonly (isReadOnly : Bool) :
    functionState true true isReadOnly false = ⟨true, isReadOnly⟩ := by
  simp [functionState]

theorem suppressed_noncomposable_function_allows_without_readonly (isReadOnly : Bool) :
    functionState true false isReadOnly true = ⟨true, false⟩ := by
  simp [functionState]

theorem disallowed_lambda_resets_state (state : CompositionState) (facts : UInt64)
    (h : hasFact facts disallowedBit = true) :
    applyLambdaTransition state facts = ⟨false, false⟩ := by
  simp [applyLambdaTransition, h]

theorem composable_lambda_enables_and_preserves_readonly (state : CompositionState) (facts : UInt64)
    (hdisallowed : hasFact facts disallowedBit = false)
    (hcomposable : hasFact facts composableBit = true) :
    applyLambdaTransition state facts = { state with allowed := true } := by
  simp [applyLambdaTransition, hdisallowed, hcomposable]

theorem non_inline_lambda_resets_state (state : CompositionState) (facts : UInt64)
    (hdisallowed : hasFact facts disallowedBit = false)
    (hcomposable : hasFact facts composableBit = false)
    (hinlineLambda : hasFact facts inlineLambdaBit = false)
    (hinlineAnonymous : hasFact facts inlineAnonymousFunctionBit = false) :
    applyLambdaTransition state facts = ⟨false, false⟩ := by
  simp [applyLambdaTransition, hdisallowed, hcomposable, hinlineLambda, hinlineAnonymous]

theorem inline_lambda_is_transparent (state : CompositionState) (facts : UInt64)
    (hdisallowed : hasFact facts disallowedBit = false)
    (hcomposable : hasFact facts composableBit = false)
    (hinline : hasFact facts inlineLambdaBit = true ∨ hasFact facts inlineAnonymousFunctionBit = true) :
    applyLambdaTransition state facts = state := by
  cases hinline with
  | inl hinlineLambda =>
      simp [applyLambdaTransition, hdisallowed, hcomposable, hinlineLambda]
  | inr hinlineAnonymous =>
      simp [applyLambdaTransition, hdisallowed, hcomposable, hinlineAnonymous]

theorem empty_context_is_not_composable_instance :
    evaluate #[] false false false false = ⟨false, false⟩ := by
  native_decide

theorem transition_order_and_precedence_instances :
    evaluate #[composableBit] true true true false = ⟨true, true⟩ ∧
    evaluate #[composableBit + disallowedBit] true true true false = ⟨false, false⟩ ∧
    evaluate #[inlineLambdaBit] true true false false = ⟨true, false⟩ ∧
    evaluate #[inlineAnonymousFunctionBit] true false false true = ⟨true, false⟩ ∧
    evaluate #[0] true true true false = ⟨false, false⟩ := by
  native_decide

end ParserProofs.ComposableContext
