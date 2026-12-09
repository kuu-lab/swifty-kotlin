set_option warningAsError true

namespace ParserProofs.DiamondOverride

structure InterfaceProvider where
  implementation : Nat
  directInterface : Nat
  ownerInterface : Nat
  depth : Nat
  isConcrete : Bool
  isOverride : Bool

inductive Conflict where
  | superclass (providers : List Nat)
  | interfaces (providers : List Nat)
  deriving DecidableEq

def uncoveredProviders (inherits : Nat → Nat → Bool) (covered : Nat → Bool)
    (providers : List InterfaceProvider) : List InterfaceProvider :=
  providers.filter fun candidate =>
    !covered candidate.ownerInterface &&
      !providers.any (fun other =>
        other.implementation != candidate.implementation && other.isOverride &&
          inherits other.ownerInterface candidate.ownerInterface)

def classify (superclassMembers : List Nat) (uncovered : List InterfaceProvider) :
    Option Conflict :=
  if !superclassMembers.isEmpty && uncovered.any (·.isConcrete) then
    some (.superclass (superclassMembers ++ uncovered.map (·.implementation)))
  else
    match (uncovered.map (·.depth)).min? with
    | none => none
    | some depth =>
      let nearest := uncovered.filter (·.depth == depth)
      let branches := (nearest.map (·.directInterface)).eraseDups
      if nearest.any (·.isConcrete) && 1 < (nearest.map (·.implementation)).eraseDups.length &&
          1 < branches.length then
        some (.interfaces (branches.mergeSort (· ≤ ·)))
      else none

def decide (inherits : Nat → Nat → Bool) (covered : Nat → Bool)
    (superclassMembers : List Nat) (providers : List InterfaceProvider) : Option Conflict :=
  classify superclassMembers (uncoveredProviders inherits covered providers)

theorem covered_provider_excluded (inherits : Nat → Nat → Bool) (covered : Nat → Bool)
    (providers : List InterfaceProvider) (candidate : InterfaceProvider)
    (isCovered : covered candidate.ownerInterface = true) :
    candidate ∉ uncoveredProviders inherits covered providers := by
  simp [uncoveredProviders, isCovered]

theorem superclass_conflict_keeps_all_uncovered (superclassMembers : List Nat)
    (uncovered : List InterfaceProvider) (hasSuperclass : superclassMembers.isEmpty = false)
    (hasConcrete : uncovered.any (·.isConcrete) = true) :
    classify superclassMembers uncovered =
      some (.superclass (superclassMembers ++ uncovered.map (·.implementation))) := by
  simp [classify, hasSuperclass, hasConcrete]

end ParserProofs.DiamondOverride
