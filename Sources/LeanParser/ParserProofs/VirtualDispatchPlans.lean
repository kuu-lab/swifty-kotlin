section

namespace ParserProofs

structure VirtualCallABIInput where
  typeLoweringAvailable : Bool
  dispatchIsVTable : Bool
  getterArityOne : Bool
  declaredPropertyAggregateResult : Option Bool
  declaredFunctionAggregateResult : Option Bool
  callSiteResultIsAggregate : Bool
  receiverThrowableMessageSlotMatches : Bool
  symbolThrowableMessageSlotMatches : Bool
  receiverAnyToStringSlotMatches : Bool
  symbolIsAnyToString : Bool
  ownerAnyToStringSlotMatches : Bool
  deriving DecidableEq

structure VirtualCallABIDecision where
  declaredAggregateResult : Option Bool
  isThrowableMessageVirtualGetter : Bool
  isAnyToStringRawABISlot : Bool
  returnsAggregate : Bool
  deriving DecidableEq

def virtualCallDeclaredAggregateResult (input : VirtualCallABIInput) : Option Bool :=
  if !input.typeLoweringAvailable then none
  else if input.getterArityOne then
    match input.declaredPropertyAggregateResult with
    | some result => some result
    | none => input.declaredFunctionAggregateResult
  else input.declaredFunctionAggregateResult

def isThrowableMessageVirtualGetter (input : VirtualCallABIInput) : Bool :=
  input.dispatchIsVTable && input.getterArityOne &&
    (input.receiverThrowableMessageSlotMatches || input.symbolThrowableMessageSlotMatches)

def isAnyToStringRawABISlot (input : VirtualCallABIInput) : Bool :=
  input.dispatchIsVTable &&
    (input.receiverAnyToStringSlotMatches || input.symbolIsAnyToString || input.ownerAnyToStringSlotMatches)

def virtualCallReturnsAggregate (input : VirtualCallABIInput) : Bool :=
  input.typeLoweringAvailable && !isThrowableMessageVirtualGetter input &&
    match virtualCallDeclaredAggregateResult input with
    | some result => result
    | none => input.getterArityOne && input.callSiteResultIsAggregate

def decideVirtualCallABI (input : VirtualCallABIInput) : VirtualCallABIDecision :=
  ⟨virtualCallDeclaredAggregateResult input,
    isThrowableMessageVirtualGetter input,
    isAnyToStringRawABISlot input,
    virtualCallReturnsAggregate input⟩

theorem throwableMessageGetterUsesRawReturn (input : VirtualCallABIInput)
    (h : isThrowableMessageVirtualGetter input = true) :
    virtualCallReturnsAggregate input = false := by
  simp [virtualCallReturnsAggregate, h]

theorem aggregateReturnRequiresTypeLowering (input : VirtualCallABIInput)
    (h : virtualCallReturnsAggregate input = true) :
    input.typeLoweringAvailable = true := by
  simp [virtualCallReturnsAggregate] at h
  exact h.1.1

theorem declaredPropertyWinsForGetter (input : VirtualCallABIInput) (result : Bool)
    (h : input.typeLoweringAvailable = true)
    (g : input.getterArityOne = true)
    (p : input.declaredPropertyAggregateResult = some result) :
    virtualCallDeclaredAggregateResult input = some result := by
  simp [virtualCallDeclaredAggregateResult, h, g, p]

theorem nonVTableNeverSelectsAnyToStringRawABI (input : VirtualCallABIInput)
    (h : input.dispatchIsVTable = false) :
    isAnyToStringRawABISlot input = false := by
  simp [isAnyToStringRawABISlot, h]

theorem anyToStringRawABIRequiresVTable (input : VirtualCallABIInput)
    (h : isAnyToStringRawABISlot input = true) :
    input.dispatchIsVTable = true := by
  simp [isAnyToStringRawABISlot] at h
  exact h.1

end ParserProofs

end

section

namespace ParserProofs

def firstTrueFrom (row : List Bool) (start : Nat) : Option Nat :=
  match row with
  | [] => none
  | true :: _ => some start
  | false :: rest => firstTrueFrom rest (start + 1)

def firstTrueIndex (row : List Bool) : Option Nat := firstTrueFrom row 0

theorem firstTrueFrom_ge_start (row : List Bool) (start o : Nat)
    (h : firstTrueFrom row start = some o) : o ≥ start := by
  induction row generalizing start with
  | nil => simp [firstTrueFrom] at h
  | cons head rest ih =>
    cases head with
    | true =>
      simp [firstTrueFrom] at h
      subst h
      exact Nat.le_refl start
    | false =>
      simp [firstTrueFrom] at h
      have := ih (start + 1) h
      omega

theorem firstTrueFrom_valid (row : List Bool) (start o : Nat)
    (h : firstTrueFrom row start = some o) :
    row.getD (o - start) false = true := by
  induction row generalizing start with
  | nil => simp [firstTrueFrom] at h
  | cons head rest ih =>
    cases head with
    | true =>
      simp [firstTrueFrom] at h
      subst h
      simp
    | false =>
      simp [firstTrueFrom] at h
      have hge := firstTrueFrom_ge_start rest (start + 1) o h
      have hminus : o - start = (o - (start + 1)) + 1 := by omega
      rw [hminus, List.getD_cons_succ]
      exact ih (start + 1) h

theorem firstTrueFrom_prior (row : List Bool) (start o j : Nat)
    (h : firstTrueFrom row start = some o) (hj : j < o - start) :
    row.getD j false = false := by
  induction row generalizing start j with
  | nil => simp [firstTrueFrom] at h
  | cons head rest ih =>
    cases head with
    | true =>
      simp [firstTrueFrom] at h
      subst h
      simp at hj
    | false =>
      simp [firstTrueFrom] at h
      have hge := firstTrueFrom_ge_start rest (start + 1) o h
      cases j with
      | zero => simp
      | succ m =>
        have hminus : o - start = (o - (start + 1)) + 1 := by omega
        rw [List.getD_cons_succ]
        exact ih (start + 1) m h (by omega)

theorem firstTrueFrom_some_of_exists (row : List Bool) (start : Nat)
    (hsome : ∃ k, row.getD k false = true) :
    (firstTrueFrom row start).isSome := by
  induction row generalizing start with
  | nil =>
    obtain ⟨k, hk⟩ := hsome
    simp at hk
  | cons head rest ih =>
    cases head with
    | true => simp [firstTrueFrom]
    | false =>
      have hrest : ∃ k, rest.getD k false = true := by
        obtain ⟨k, hk⟩ := hsome
        cases k with
        | zero => simp at hk
        | succ m =>
          refine ⟨m, ?_⟩
          rw [List.getD_cons_succ] at hk
          exact hk
      simp [firstTrueFrom]
      exact ih (start + 1) hrest

def selectOwners (matrix : List (List Bool)) : List (Option Nat) :=
  matrix.map firstTrueIndex

theorem firstTrueIndex_valid (row : List Bool) (o : Nat)
    (h : firstTrueIndex row = some o) : row.getD o false = true := by
  have hv := firstTrueFrom_valid row 0 o h
  simpa [firstTrueIndex] using hv

theorem firstTrueIndex_prior (row : List Bool) (o j : Nat)
    (h : firstTrueIndex row = some o) (hj : j < o) :
    row.getD j false = false := by
  have hp := firstTrueFrom_prior row 0 o j h (by simp [firstTrueIndex] at h; omega)
  simpa using hp

theorem firstTrueIndex_some_of_exists (row : List Bool)
    (hsome : ∃ k, row.getD k false = true) :
    (firstTrueIndex row).isSome :=
  firstTrueFrom_some_of_exists row 0 hsome

end ParserProofs

end
