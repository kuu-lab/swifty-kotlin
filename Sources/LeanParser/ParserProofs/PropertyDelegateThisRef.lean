set_option warningAsError true

namespace ParserProofs.PropertyDelegateThisRef

/-- The lexical owner kinds that can supply a dispatch receiver. `other`
    covers a present owner that is not a nominal dispatch owner, while `none`
    covers top-level and ownerless declarations. -/
inductive OwnerKind where
  | none
  | class_
  | interface
  | object
  | enumClass
  | other
  deriving DecidableEq

inductive Operation where
  | accessor
  | provideDelegate
  deriving DecidableEq

/-- The receiver source selected for the delegate convention call. The two
    owner fallback routes stay distinct because accessors use an empty argument
    list while `provideDelegate` uses the owner's type parameters. -/
inductive Route where
  | nullableAny
  | extensionReceiver
  | implicitReceiver
  | ownerTypeEmptyArgs
  | ownerTypeTypeParameterArgs
  | dispatchReceiver
  deriving DecidableEq

structure Plan where
  route : Route
  receiverIndex : Option Nat
  deriving DecidableEq

def fixed (route : Route) : Plan := ⟨route, none⟩

def isDispatchOwner : OwnerKind → Bool
  | .class_ | .interface | .object | .enumClass => true
  | .none | .other => false

/-- The index of the first receiver whose type is a nominal subtype of the
    property owner. Subtype checks themselves are host type-system oracle
    inputs; this function only preserves their lookup order. -/
def firstSubtypeIndex (receiverSubtypes : List Bool) : Option Nat :=
  ((receiverSubtypes.zipIdx).find? fun entry => entry.1).map Prod.snd

def selectAccessorPlan (propertyIsLocal hasExtensionReceiver hasImplicitReceiver : Bool)
    (owner : OwnerKind) : Plan :=
  if propertyIsLocal then fixed .nullableAny
  else if hasExtensionReceiver then fixed .extensionReceiver
  else if isDispatchOwner owner then
    if hasImplicitReceiver then fixed .implicitReceiver else fixed .ownerTypeEmptyArgs
  else fixed .nullableAny

def selectProvideDelegatePlan (propertyIsLocal hasExtensionReceiver hasImplicitReceiver : Bool)
    (owner : OwnerKind) (receiverSubtypes : List Bool) : Plan :=
  if propertyIsLocal then fixed .nullableAny
  else if isDispatchOwner owner then
    match firstSubtypeIndex receiverSubtypes with
    | some index => ⟨.dispatchReceiver, some index⟩
    | none => fixed .ownerTypeTypeParameterArgs
  else selectAccessorPlan false hasExtensionReceiver hasImplicitReceiver owner

def selectPlan (operation : Operation) (propertyIsLocal hasExtensionReceiver hasImplicitReceiver : Bool)
    (owner : OwnerKind) (receiverSubtypes : List Bool) : Plan :=
  match operation with
  | .accessor => selectAccessorPlan propertyIsLocal hasExtensionReceiver hasImplicitReceiver owner
  | .provideDelegate =>
      selectProvideDelegatePlan propertyIsLocal hasExtensionReceiver hasImplicitReceiver owner receiverSubtypes

/-- The ordered-receiver search is exactly the first matching entry in the
    zipped input order: the match is true and every preceding entry is false. -/
theorem first_subtype_search_order (receiverSubtypes : List Bool) (entry : Bool × Nat) :
    (receiverSubtypes.zipIdx.find? fun item => item.1) = some entry ↔
      entry.1 = true ∧
        ∃ before after, receiverSubtypes.zipIdx = before ++ entry :: after ∧
          ∀ prior ∈ before, (!prior.1) = true := by
  simpa using
    (List.find?_eq_some_iff_append (xs := receiverSubtypes.zipIdx)
      (p := fun item : Bool × Nat => item.1) (b := entry))

theorem first_subtype_index_is_ordered_match (receiverSubtypes : List Bool) (index : Nat) :
    firstSubtypeIndex receiverSubtypes = some index →
      ∃ entry, entry.2 = index ∧ entry.1 = true ∧
        ∃ before after, receiverSubtypes.zipIdx = before ++ entry :: after ∧
          ∀ prior ∈ before, (!prior.1) = true := by
  intro found
  unfold firstSubtypeIndex at found
  rw [Option.map_eq_some_iff] at found
  obtain ⟨entry, matched, indexEq⟩ := found
  refine ⟨entry, indexEq, ?_⟩
  exact (first_subtype_search_order receiverSubtypes entry).mp matched

theorem local_wins_for_every_operation (operation : Operation)
    (hasExtensionReceiver hasImplicitReceiver : Bool) (owner : OwnerKind) (receiverSubtypes : List Bool) :
    selectPlan operation true hasExtensionReceiver hasImplicitReceiver owner receiverSubtypes = fixed .nullableAny := by
  cases operation <;> rfl

theorem accessor_extension_beats_owner (hasImplicitReceiver : Bool) (owner : OwnerKind) :
    selectAccessorPlan false true hasImplicitReceiver owner = fixed .extensionReceiver := rfl

theorem accessor_dispatch_owner_uses_implicit_receiver (owner : OwnerKind)
    (dispatch : isDispatchOwner owner = true) :
    selectAccessorPlan false false true owner = fixed .implicitReceiver := by
  simp [selectAccessorPlan, dispatch]

theorem accessor_dispatch_owner_falls_back_to_empty_owner_type (owner : OwnerKind)
    (dispatch : isDispatchOwner owner = true) :
    selectAccessorPlan false false false owner = fixed .ownerTypeEmptyArgs := by
  simp [selectAccessorPlan, dispatch]

theorem provide_delegate_uses_first_ordered_subtype (owner : OwnerKind) (receiverSubtypes : List Bool)
    (index : Nat) (dispatch : isDispatchOwner owner = true)
    (found : firstSubtypeIndex receiverSubtypes = some index) :
    selectProvideDelegatePlan false false false owner receiverSubtypes = ⟨.dispatchReceiver, some index⟩ := by
  simp [selectProvideDelegatePlan, dispatch, found]

theorem provide_delegate_falls_back_to_generic_owner_type (owner : OwnerKind)
    (dispatch : isDispatchOwner owner = true) :
    selectProvideDelegatePlan false false false owner [] = fixed .ownerTypeTypeParameterArgs := by
  simp [selectProvideDelegatePlan, dispatch, firstSubtypeIndex]

theorem provide_delegate_non_owner_uses_accessor_shape
    (hasExtensionReceiver hasImplicitReceiver : Bool) (owner : OwnerKind) (receiverSubtypes : List Bool)
    (notDispatch : isDispatchOwner owner = false) :
    selectProvideDelegatePlan false hasExtensionReceiver hasImplicitReceiver owner receiverSubtypes =
      selectAccessorPlan false hasExtensionReceiver hasImplicitReceiver owner := by
  simp [selectProvideDelegatePlan, notDispatch]

theorem top_level_without_extension_is_nullable_any (operation : Operation) (hasImplicitReceiver : Bool) :
    selectPlan operation false false hasImplicitReceiver .none [] = fixed .nullableAny := by
  cases operation <;> rfl

theorem extension_receiver_differs_from_top_level (operation : Operation) (hasImplicitReceiver : Bool) :
    selectPlan operation false true hasImplicitReceiver .none [] = fixed .extensionReceiver := by
  cases operation <;> rfl

end ParserProofs.PropertyDelegateThisRef
