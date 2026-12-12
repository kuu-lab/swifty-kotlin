import Std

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
