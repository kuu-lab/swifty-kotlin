set_option warningAsError true

namespace ParserProofs.JVMNominalCaptureStorage

inductive CaptureKind where
  | local
  | valueParameter
  | other
  deriving DecidableEq, Repr

inductive CaptureStorage where
  | direct
  | delegatedObjectArray
  | elementArrayCell
  deriving DecidableEq, Repr

structure CaptureFacts where
  hasSymbolInfo : Bool
  kind : CaptureKind
  hasCapturedLocalType : Bool
  hasPropertyType : Bool
  elementIsUnit : Bool
  mutable : Bool
  delegated : Bool
  contractInitialized : Bool
  semanticIsFunctionType : Bool
  lateinit : Bool
  deriving DecidableEq, Repr

structure CapturePlan where
  included : Bool
  captureIndex : Nat
  storage : CaptureStorage
  boxesUnit : Bool
  mutable : Bool
  deferredInitialization : Bool
  attachesFunctionType : Bool
  attachesDelegateSymbol : Bool
  attachesLateName : Bool
  usesCapturedLocalType : Bool
  deriving DecidableEq, Repr

def capturableKind : CaptureKind → Bool
  | .local | .valueParameter => true
  | .other => false

def hasSemanticType (facts : CaptureFacts) : Bool :=
  facts.hasCapturedLocalType || facts.hasPropertyType

def eligible (facts : CaptureFacts) : Bool :=
  facts.hasSymbolInfo && capturableKind facts.kind && hasSemanticType facts

def deferredInitialization (facts : CaptureFacts) : Bool :=
  !facts.mutable && facts.contractInitialized

def storage (facts : CaptureFacts) : CaptureStorage :=
  if facts.delegated then
    .delegatedObjectArray
  else if facts.mutable || deferredInitialization facts then
    .elementArrayCell
  else
    .direct

def includedPlan (facts : CaptureFacts) (captureIndex : Nat) : CapturePlan := {
  included := true
  captureIndex := captureIndex
  storage := storage facts
  boxesUnit := facts.elementIsUnit
  mutable := facts.mutable
  deferredInitialization := deferredInitialization facts
  attachesFunctionType := facts.semanticIsFunctionType
  attachesDelegateSymbol := facts.delegated
  attachesLateName := facts.lateinit
  usesCapturedLocalType := facts.hasCapturedLocalType
}

def excludedPlan (captureIndex : Nat) : CapturePlan := {
  included := false
  captureIndex := captureIndex
  storage := .direct
  boxesUnit := false
  mutable := false
  deferredInitialization := false
  attachesFunctionType := false
  attachesDelegateSymbol := false
  attachesLateName := false
  usesCapturedLocalType := false
}

def layoutFrom (candidates : List CaptureFacts) (nextIndex : Nat) : List CapturePlan :=
  match candidates with
  | [] => []
  | facts :: rest =>
    if eligible facts then
      includedPlan facts nextIndex :: layoutFrom rest (nextIndex + 1)
    else
      excludedPlan nextIndex :: layoutFrom rest nextIndex

def layout (candidates : List CaptureFacts) : List CapturePlan :=
  layoutFrom candidates 0

theorem delegated_capture_uses_object_array (facts : CaptureFacts)
    (h : facts.delegated = true) :
    storage facts = .delegatedObjectArray := by
  simp [storage, h]

theorem mutable_capture_uses_element_array_cell (facts : CaptureFacts)
    (hDelegated : facts.delegated = false) (hMutable : facts.mutable = true) :
    storage facts = .elementArrayCell := by
  simp [storage, hDelegated, hMutable]

theorem deferred_capture_uses_element_array_cell (facts : CaptureFacts)
    (hDelegated : facts.delegated = false) (hMutable : facts.mutable = false)
    (hContract : facts.contractInitialized = true) :
    storage facts = .elementArrayCell := by
  simp [storage, deferredInitialization, hDelegated, hMutable, hContract]

theorem plain_capture_uses_direct_storage (facts : CaptureFacts)
    (hDelegated : facts.delegated = false) (hMutable : facts.mutable = false)
    (hContract : facts.contractInitialized = false) :
    storage facts = .direct := by
  simp [storage, deferredInitialization, hDelegated, hMutable, hContract]

theorem delegated_storage_overrides_mutable_cell (facts : CaptureFacts)
    (hDelegated : facts.delegated = true) :
    storage facts = .delegatedObjectArray := by
  simp [storage, hDelegated]

theorem deferred_capture_is_immutable (facts : CaptureFacts)
    (h : deferredInitialization facts = true) :
    facts.mutable = false := by
  cases hMutable : facts.mutable <;> simp [deferredInitialization, hMutable] at h ⊢

theorem missing_symbol_info_is_excluded (facts : CaptureFacts)
    (h : facts.hasSymbolInfo = false) :
    eligible facts = false := by
  simp [eligible, h]

theorem non_local_kind_is_excluded (facts : CaptureFacts)
    (h : facts.kind = .other) :
    eligible facts = false := by
  simp [eligible, capturableKind, h]

theorem missing_semantic_type_is_excluded (facts : CaptureFacts)
    (hCaptured : facts.hasCapturedLocalType = false) (hProperty : facts.hasPropertyType = false) :
    eligible facts = false := by
  simp [eligible, hasSemanticType, hCaptured, hProperty]

theorem captured_local_type_is_preferred (facts : CaptureFacts)
    (h : facts.hasCapturedLocalType = true) :
    (includedPlan facts index).usesCapturedLocalType = true := by
  simp [includedPlan, h]

theorem erased_unit_is_boxed (facts : CaptureFacts) (index : Nat)
    (h : facts.elementIsUnit = true) :
    (includedPlan facts index).boxesUnit = true := by
  simp [includedPlan, h]

theorem layoutFrom_length_is_input_length (candidates : List CaptureFacts) (nextIndex : Nat) :
    (layoutFrom candidates nextIndex).length = candidates.length := by
  induction candidates generalizing nextIndex with
  | nil => simp [layoutFrom]
  | cons facts rest ih =>
      by_cases h : eligible facts <;> simp [layoutFrom, h, ih]

theorem layout_length_is_input_length (candidates : List CaptureFacts) :
    (layout candidates).length = candidates.length := by
  simp [layout, layoutFrom_length_is_input_length]

theorem excluded_candidate_does_not_consume_capture_index (facts : CaptureFacts)
    (rest : List CaptureFacts) (nextIndex : Nat) (h : eligible facts = false) :
    layoutFrom (facts :: rest) nextIndex = excludedPlan nextIndex :: layoutFrom rest nextIndex := by
  simp [layoutFrom, h]

theorem included_candidate_consumes_one_capture_index (facts : CaptureFacts)
    (rest : List CaptureFacts) (nextIndex : Nat) (h : eligible facts = true) :
    layoutFrom (facts :: rest) nextIndex = includedPlan facts nextIndex :: layoutFrom rest (nextIndex + 1) := by
  simp [layoutFrom, h]

private def capturableFacts (elementIsUnit mutable delegated contractInitialized : Bool) : CaptureFacts := {
  hasSymbolInfo := true
  kind := .local
  hasCapturedLocalType := true
  hasPropertyType := false
  elementIsUnit := elementIsUnit
  mutable := mutable
  delegated := delegated
  contractInitialized := contractInitialized
  semanticIsFunctionType := false
  lateinit := false
}

theorem skipped_rows_compact_capture_indices :
    layout [
      capturableFacts false false false false,
      { capturableFacts false false false false with hasSymbolInfo := false },
      capturableFacts true true false false,
      capturableFacts false false true false
    ] = [
      includedPlan (capturableFacts false false false false) 0,
      excludedPlan 1,
      includedPlan (capturableFacts true true false false) 1,
      includedPlan (capturableFacts false false true false) 2
    ] := by
  native_decide

end ParserProofs.JVMNominalCaptureStorage
