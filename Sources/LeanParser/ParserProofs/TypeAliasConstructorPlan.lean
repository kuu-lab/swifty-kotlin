import Init.Data.Array.Lemmas

namespace ParserProofs.TypeAliasConstructorPlan

inductive OwnerArgument where
  | star
  | concrete
  | parameter (symbol : UInt32)
  deriving Repr, DecidableEq

private def isStar : OwnerArgument → Bool
  | .star => true
  | _ => false

structure Plan where
  aliasBoundTargets : Array (Option Nat)
  constructorIndices : Array Nat
  reifiedIndices : Array Nat
  deriving Repr, DecidableEq

def aliasBoundTarget (aliasSymbols : Array UInt32) : OwnerArgument → Option Nat
  | .parameter symbol => aliasSymbols.idxOf? symbol
  | .star | .concrete => none

def remapReified (classCount aliasCount index : Nat) : Option Nat :=
  if index < classCount then none else some (aliasCount + (index - classCount))

def specialize (classCount parameterCount : Nat) (aliasSymbols : Array UInt32)
    (ownerArguments : Array OwnerArgument) (reified : Array Nat) : Option Plan :=
  if ownerArguments.size ≠ classCount || classCount > parameterCount
      || ownerArguments.any isStar then
    none
  else
    some {
      aliasBoundTargets := ownerArguments.map (aliasBoundTarget aliasSymbols)
      constructorIndices := Array.range' classCount (parameterCount - classCount)
      reifiedIndices := reified.filterMap (remapReified classCount aliasSymbols.size)
    }

theorem wrongOwnerArityRejected (classCount parameterCount : Nat) (aliasSymbols : Array UInt32)
    (ownerArguments : Array OwnerArgument) (reified : Array Nat)
    (wrongArity : ownerArguments.size ≠ classCount) :
    specialize classCount parameterCount aliasSymbols ownerArguments reified = none := by
  simp [specialize, wrongArity]

theorem starRejected (classCount parameterCount : Nat) (aliasSymbols : Array UInt32)
    (ownerArguments : Array OwnerArgument) (reified : Array Nat)
    (hasStar : OwnerArgument.star ∈ ownerArguments) :
    specialize classCount parameterCount aliasSymbols ownerArguments reified = none := by
  obtain ⟨index, within, star⟩ := Array.mem_iff_getElem.mp hasStar
  have found : ownerArguments.any isStar = true :=
    Array.any_eq_true.mpr ⟨index, within, by simp [star, isStar]⟩
  simp [specialize, found]

theorem aliasBoundTargetsInOwnerOrder (classCount parameterCount : Nat) (aliasSymbols : Array UInt32)
    (ownerArguments : Array OwnerArgument) (reified : Array Nat) (plan : Plan)
    (planned : specialize classCount parameterCount aliasSymbols ownerArguments reified = some plan)
    (index : Nat) :
    plan.aliasBoundTargets[index]? = ownerArguments[index]?.map (aliasBoundTarget aliasSymbols) := by
  unfold specialize at planned
  split at planned
  · contradiction
  · cases planned
    simp

theorem constructorIndicesInOrder (classCount parameterCount : Nat) (aliasSymbols : Array UInt32)
    (ownerArguments : Array OwnerArgument) (reified : Array Nat) (plan : Plan)
    (planned : specialize classCount parameterCount aliasSymbols ownerArguments reified = some plan)
    (index : Nat) :
    plan.constructorIndices[index]? =
      if index < parameterCount - classCount then some (classCount + index) else none := by
  unfold specialize at planned
  split at planned
  · contradiction
  · cases planned
    simp [Array.getElem?_range']

theorem classReifiedRemoved (classCount aliasCount index : Nat) (classIndex : index < classCount) :
    remapReified classCount aliasCount index = none := by
  simp [remapReified, classIndex]

theorem constructorReifiedPreservesOffset (classCount aliasCount offset : Nat) :
    remapReified classCount aliasCount (classCount + offset) = some (aliasCount + offset) := by
  simp [remapReified, Nat.not_lt.mpr (Nat.le_add_right classCount offset), Nat.add_sub_cancel_left]

end ParserProofs.TypeAliasConstructorPlan
