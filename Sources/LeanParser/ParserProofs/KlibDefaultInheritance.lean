import ParserProofs.OverrideDefaultProvider

namespace ParserProofs.KlibDefaultInheritance

structure Signature where
  arity : Nat
  flagCount : Nat
  hasDefault : Bool
  knownOwner : Option Nat
  deriving Inhabited

def select (candidates : Array (List Nat)) (signatures : Array (Option Signature))
    (root : Nat) : Option (Nat × Signature) := do
  let target ← signatures[root]?.join
  let hasDefault := fun id => ((signatures[id]?.join).map (·.hasDefault)).getD false
  let bases := fun id => candidates.getD id []
  let provider ← resolveDefaultProvider bases hasDefault (fun id => !(bases id).isEmpty)
    signatures.size root
  let providerSignature ← signatures[provider]?.join
  let owner := providerSignature.knownOwner.getD provider
  let source ← signatures[owner]?.join
  if source.flagCount = target.arity then
    some (owner, { target with flagCount := source.flagCount, hasDefault := source.hasDefault,
                               knownOwner := some owner })
  else
    none

def plan (candidates : Array (List Nat)) (initial : Array (Option Signature))
    (roots : Array Nat) : Array (Option Nat) := Id.run do
  let mut signatures := initial
  let mut owners := Array.emptyWithCapacity roots.size
  for root in roots do
    if let some (owner, signature) := select candidates signatures root then
      signatures := signatures.setIfInBounds root (some signature)
      owners := owners.push (some owner)
    else
      owners := owners.push none
  return owners

theorem select_preserves_direct_defaults
    (candidates : Array (List Nat)) (signatures : Array (Option Signature))
    (root : Nat) (target : Signature)
    (found : signatures[root]?.join = some target) (direct : target.hasDefault = true) :
    select candidates signatures root = none := by
  simp only [select, Option.bind_eq_bind, found, Option.bind_some, resolveDefaultProvider,
    Option.map, Option.getD, direct, ite_true, Option.bind_none]

theorem select_applies_matching_arity
    (candidates : Array (List Nat)) (signatures : Array (Option Signature))
    (root owner : Nat) (updated : Signature)
    (hit : select candidates signatures root = some (owner, updated)) :
    ∃ source, signatures[owner]?.join = some source ∧ source.flagCount = updated.arity := by
  simp only [select, Option.bind_eq_bind, Option.bind_eq_some_iff] at hit
  obtain ⟨target, _, provider, _, providerSignature, _, source, found, applied⟩ := hit
  split at applied
  next matched =>
    simp only [Option.some.injEq, Prod.mk.injEq] at applied
    rcases applied with ⟨rfl, rfl⟩
    exact ⟨source, found, matched⟩
  next => contradiction

end ParserProofs.KlibDefaultInheritance
