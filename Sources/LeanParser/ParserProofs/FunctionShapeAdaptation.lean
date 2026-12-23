import Init.Data.List.Lemmas

section
namespace ParserProofs.FunctionValueSAMWrapper

inductive Plan where
  | noWrapper
  | direct
  | nullPreserving
  deriving DecidableEq

def plan (sourceCanBeNull targetCanBeNull hasInvoke : Bool) : Plan :=
  if !hasInvoke then .noWrapper
  else if !sourceCanBeNull then .direct
  else if targetCanBeNull then .nullPreserving
  else .noWrapper

theorem no_wrapper_iff (source target invoke : Bool) :
    plan source target invoke = .noWrapper ↔
      invoke = false ∨ (source = true ∧ target = false) := by
  cases source <;> cases target <;> cases invoke <;> decide

theorem direct_iff (source target invoke : Bool) :
    plan source target invoke = .direct ↔ source = false ∧ invoke = true := by
  cases source <;> cases target <;> cases invoke <;> decide

theorem null_preserving_iff (source target invoke : Bool) :
    plan source target invoke = .nullPreserving ↔
      source = true ∧ target = true ∧ invoke = true := by
  cases source <;> cases target <;> cases invoke <;> decide

end ParserProofs.FunctionValueSAMWrapper

end

section

namespace ParserProofs.SamFactoryRefinement

structure InputShape where
  params : List UInt64
  receiver : UInt64
  contextReceivers : List UInt64
  isSuspend : Bool
  deriving DecidableEq

structure Candidate where
  shape : InputShape
  annotated : Bool

def acceptsLambdaArity (lambdaParams functionParams : Nat) : Bool :=
  if lambdaParams == 0 then functionParams <= 1 else lambdaParams == functionParams

def allowsReturnTypeRefinement : List Candidate → Bool
  | [] => false
  | first :: rest =>
    (rest.all fun candidate => decide (candidate.shape = first.shape)) &&
      (first.annotated || rest.any Candidate.annotated)

theorem allowsReturnTypeRefinement_iff (first : Candidate) (rest : List Candidate) :
    allowsReturnTypeRefinement (first :: rest) = true ↔
      (∀ candidate ∈ rest, candidate.shape = first.shape) ∧
      (first.annotated = true ∨ ∃ candidate ∈ rest, candidate.annotated = true) := by
  simp [allowsReturnTypeRefinement, List.all_eq_true, List.any_eq_true]

end ParserProofs.SamFactoryRefinement

end

section
namespace ParserProofs.ContextualFunctionConversion

structure Plan where
  contextEnd : Nat
  paramsStart : Nat

def receiverWidth (hasReceiver : Bool) : Nat :=
  if hasReceiver then 1 else 0

def plan (sourceContexts : Nat) (sourceHasReceiver : Bool) (sourceParams targetContexts : Nat)
    (targetHasReceiver : Bool) (targetParams : Nat) : Option Plan :=
  let paramsStart := targetContexts + receiverWidth targetHasReceiver
  if sourceContexts = 0 ∧ sourceHasReceiver = false ∧ targetContexts > 0 ∧
      sourceParams = paramsStart + targetParams then
    some ⟨targetContexts, paramsStart⟩
  else
    none

theorem accepted_iff (sourceContexts : Nat) (sourceHasReceiver : Bool)
    (sourceParams targetContexts : Nat) (targetHasReceiver : Bool) (targetParams : Nat) :
    (plan sourceContexts sourceHasReceiver sourceParams targetContexts
      targetHasReceiver targetParams).isSome = true ↔
    sourceContexts = 0 ∧ sourceHasReceiver = false ∧ targetContexts > 0 ∧
      sourceParams = targetContexts + receiverWidth targetHasReceiver + targetParams := by
  dsimp only [plan]
  split <;> simp_all

theorem partition (sourceContexts : Nat) (sourceHasReceiver : Bool)
    (sourceParams targetContexts : Nat) (targetHasReceiver : Bool) (targetParams : Nat)
    (layout : Plan)
    (accepted : plan sourceContexts sourceHasReceiver sourceParams targetContexts
      targetHasReceiver targetParams = some layout) :
    layout.contextEnd = targetContexts ∧
      layout.paramsStart = layout.contextEnd + receiverWidth targetHasReceiver ∧
      sourceParams = layout.paramsStart + targetParams := by
  dsimp only [plan] at accepted
  split at accepted
  next eligibility =>
    cases accepted
    exact ⟨rfl, rfl, eligibility.2.2.2⟩
  next =>
    contradiction

end ParserProofs.ContextualFunctionConversion

end
