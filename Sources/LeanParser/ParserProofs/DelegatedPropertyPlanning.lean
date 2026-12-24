import Std.Data.HashSet.Basic

section
namespace ParserProofs.LazyDelegateArguments

def lockSlot (modeFlags : List Bool) : Nat :=
  let candidates := modeFlags.dropLast.reverse
  match candidates.findIdx? (!·) with
  | some offset => candidates.length - offset
  | none => 0

theorem ignoresInitializer (arguments : List Bool) (first second : Bool) :
    lockSlot (arguments ++ [first]) = lockSlot (arguments ++ [second]) := by
  simp [lockSlot]

theorem noLockAmongModes (count : Nat) (initializer : Bool) :
    lockSlot (List.replicate count true ++ [initializer]) = 0 := by
  simp [lockSlot]

theorem selectsRightmostLock (earlier : List Bool) (trailingModes : Nat) (initializer : Bool) :
    lockSlot ((earlier ++ [false] ++ List.replicate trailingModes true) ++ [initializer]) =
      earlier.length + 1 := by
  have dropInitializer (arguments : List Bool) : (arguments ++ [initializer]).dropLast = arguments := by
    simp
  rw [lockSlot, dropInitializer]
  simp [List.findIdx?_cons]

end ParserProofs.LazyDelegateArguments

end

section

namespace ParserProofs.DelegateFactoryCandidateTiers

abbrev Tier := List UInt64

structure VisibleCandidates where
  localFactories : Tier
  receiver : Tier
  implicitReceivers : List Tier
  scope : Tier
  constructors : Tier

def orderedTiers (candidates : VisibleCandidates) (hasExplicitReceiver : Bool) : List Tier :=
  if hasExplicitReceiver then [candidates.scope]
  else
    [candidates.localFactories, candidates.receiver] ++ candidates.implicitReceivers ++
      [candidates.scope, candidates.constructors]

def select (candidates : VisibleCandidates) (hasExplicitReceiver : Bool) : List Tier := Id.run do
  let mut seen : Std.HashSet UInt64 := {}
  let mut selected : List Tier := []
  for tier in orderedTiers candidates hasExplicitReceiver do
    let mut distinct : Tier := []
    for symbol in tier do
      if !seen.contains symbol then
        seen := seen.insert symbol
        distinct := symbol :: distinct
    if !distinct.isEmpty then
      selected := distinct.reverse :: selected
  return selected.reverse

theorem explicitDependsOnScope (first second : VisibleCandidates) (sameScope : first.scope = second.scope) :
    select first true = select second true := by
  simp [select, orderedTiers, sameScope]

end ParserProofs.DelegateFactoryCandidateTiers

end

section
set_option warningAsError true

namespace ParserProofs.DelegateHandleStoragePlan

def ownerTopLevel : Nat := 0
def ownerClass : Nat := 1
def ownerInterface : Nat := 2
def ownerObject : Nat := 3
def ownerEnumClass : Nat := 4
def ownerOther : Nat := 5

def useGlobal : Nat := 0
def useDispatchField : Nat := 1
def useImplicitField : Nat := 2
def useEnumPropertyHelper : Nat := 3

def choose (ownerKind : Nat) (isObjectLiteralProperty hasFieldOffset hasDispatchReceiver hasImplicitReceiver hasEnumStorageName : Bool) : Nat :=
  if ownerKind == ownerEnumClass && hasImplicitReceiver && hasEnumStorageName then useEnumPropertyHelper
  else if hasFieldOffset &&
      (ownerKind == ownerClass || ownerKind == ownerInterface ||
        (ownerKind == ownerObject && isObjectLiteralProperty)) then
    if hasDispatchReceiver then useDispatchField
    else if hasImplicitReceiver then useImplicitField
    else useGlobal
  else useGlobal

theorem enumHelperPrecedesAnAvailableInstanceField :
    choose ownerEnumClass false true true true true = useEnumPropertyHelper := by decide

theorem classAndInterfaceFieldsPreferTheDispatchReceiver :
    choose ownerClass false true true true false = useDispatchField ∧
    choose ownerInterface false true true true false = useDispatchField ∧
    choose ownerClass false true false true false = useImplicitField := by decide

theorem objectLiteralUsesAFieldButSingletonObjectUsesGlobalStorage :
    choose ownerObject true true false true false = useImplicitField ∧
    choose ownerObject false true false true false = useGlobal := by decide

theorem topLevelAndOtherOwnersUseGlobalStorage :
    choose ownerTopLevel false true true true false = useGlobal ∧
    choose ownerOther false true true true true = useGlobal := by decide

theorem missingFieldOrReceiverUsesGlobalStorage :
    choose ownerClass false false true true false = useGlobal ∧
    choose ownerClass false true false false false = useGlobal := by decide

end ParserProofs.DelegateHandleStoragePlan

end

section
set_option warningAsError true

namespace ParserProofs.DelegateConstraintRefinement

structure Edge where
  subtype : Nat
  supertype : Nat

inductive Bound where
  | lower
  | upper
  deriving DecidableEq

def boundFor (subtypeSolved supertypeSolved : Bool) : Option Bound :=
  match subtypeSolved, supertypeSolved with
  | true, false => some .lower
  | false, true => some .upper
  | _, _ => none

def next (solved : Array Bool) (edges : Array Edge) (round : Nat) : Array (Nat × Bound) :=
  if round >= max 1 solved.size then #[] else Id.run do
    let mut actions := #[]
    let mut index := 0
    for edge in edges do
      if let some bound := boundFor (solved[edge.subtype]?.getD false)
          (solved[edge.supertype]?.getD false) then
        actions := actions.push (index, bound)
      index := index + 1
    return actions

theorem lower_bound_iff (subtypeSolved supertypeSolved : Bool) :
    boundFor subtypeSolved supertypeSolved = some .lower ↔
      subtypeSolved = true ∧ supertypeSolved = false := by
  cases subtypeSolved <;> cases supertypeSolved <;> decide

theorem upper_bound_iff (subtypeSolved supertypeSolved : Bool) :
    boundFor subtypeSolved supertypeSolved = some .upper ↔
      subtypeSolved = false ∧ supertypeSolved = true := by
  cases subtypeSolved <;> cases supertypeSolved <;> decide

theorem stops_at_round_limit (solved : Array Bool) (edges : Array Edge) (round : Nat)
    (exhausted : round ≥ max 1 solved.size) : next solved edges round = #[] := by
  simp [next, exhausted]

theorem preserves_edge_order_and_multiplicity :
    next #[true, false, true] #[⟨1, 2⟩, ⟨0, 1⟩, ⟨0, 2⟩, ⟨0, 1⟩] 0 =
      #[(0, .upper), (1, .lower), (3, .lower)] := by decide +kernel

theorem unbound_cycle_has_no_action :
    next #[false, false] #[⟨0, 1⟩, ⟨1, 0⟩] 0 = #[] := by decide +kernel

end ParserProofs.DelegateConstraintRefinement

end
