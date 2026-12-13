import Std.Tactic

namespace ParserProofs.AnnotatedFunctionType

inductive ContextArgument where
  | absent
  | missing
  | invalid
  | count (value : Nat)
  deriving DecidableEq, Repr

inductive Classifier where
  | other
  | functionType
  | negativeArity
  | functionN (arity : Nat)
  deriving DecidableEq, Repr

structure Layout where
  contextEnd : Nat
  receiverIndex : Option Nat
  parameterStart : Nat
  returnIndex : Nat
  deriving DecidableEq, Repr

inductive Decision where
  | unchanged
  | normalize (layout : Layout)
  | missingContextCount
  | invalidContextCount
  | requiresFunctionN (hasContext : Bool)
  | contextCountExceedsArity
  | wrongArgumentCount (hasContext : Bool)
  | missingReceiver
  | extensionOnFunctionZero
  deriving DecidableEq, Repr

def functionNDecision (hasExtension hasContext : Bool)
    (contextCount arity argumentCount : Nat) : Decision :=
  if arity < contextCount then
    .contextCountExceedsArity
  else if argumentCount ≠ arity + 1 then
    .wrongArgumentCount hasContext
  else if hasExtension && contextCount == arity then
    if hasContext then .missingReceiver else .extensionOnFunctionZero
  else
    .normalize ⟨contextCount, if hasExtension then some contextCount else none,
      contextCount + (if hasExtension then 1 else 0), arity⟩

def decide (hasExtension : Bool) (context : ContextArgument)
    (classifier : Classifier) (argumentCount : Nat) : Decision :=
  let withContext (hasContext : Bool) (count : Nat) :=
    match classifier with
    | .other => .requiresFunctionN hasContext
    | .functionType => .unchanged
    | .negativeArity => .contextCountExceedsArity
    | .functionN arity => functionNDecision hasExtension hasContext count arity argumentCount
  match context with
  | .absent => if hasExtension then withContext false 0 else .unchanged
  | .missing => .missingContextCount
  | .invalid => .invalidContextCount
  | .count count => withContext true count

theorem normalizedLayoutPartitionsArguments {hasExtension hasContext : Bool}
    {contextCount arity argumentCount : Nat} {layout : Layout}
    (h : functionNDecision hasExtension hasContext contextCount arity argumentCount =
      .normalize layout) :
    layout.contextEnd ≤ layout.parameterStart ∧
    layout.parameterStart ≤ layout.returnIndex ∧
    layout.returnIndex + 1 = argumentCount ∧
    (match layout.receiverIndex with
      | none => layout.parameterStart = layout.contextEnd
      | some index => index = layout.contextEnd ∧ layout.parameterStart = index + 1) := by
  unfold functionNDecision at h
  split at h
  · contradiction
  split at h
  · contradiction
  split at h
  · split at h <;> contradiction
  · cases h
    cases hasExtension <;> simp_all <;> omega

end ParserProofs.AnnotatedFunctionType
