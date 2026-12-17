set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.JVMTypeCheckSelection

inductive MutableCollectionKind where
  | mutableIterable
  | mutableIterator
  | mutableCollection
  | mutableList
  | mutableSet
  | mutableMap
  deriving DecidableEq, Repr

inductive CastRoute where
  | runtimeToken
  | inlineReified
  | mutableUnsafeNullable
  | mutableUnsafeNonNull
  | mutableSafe
  | referenceUnsafeNullError
  | referenceUnsafeConvert
  | referenceSafeInstanceOf
  | unsupportedSafeCast
  deriving DecidableEq, Repr

structure CastFacts where
  safe : Bool
  hasSemanticTarget : Bool
  runtimeTokenAvailable : Bool
  inlineReifiedAvailable : Bool
  mutableCollection : Option MutableCollectionKind
  targetNullable : Bool
  objectNullable : Bool
  referenceTargetSupported : Bool
  deriving DecidableEq, Repr

/-- Checked-cast selection. Semantic-target-dependent forms are gated exactly
    like the JVM emitter: a runtime reified token wins first, then an inline
    reified operation, then mutable-collection intrinsics, and only then the
    ordinary reference conversion or instanceof fallback. -/
def decideCast (facts : CastFacts) : CastRoute :=
  if facts.hasSemanticTarget && facts.runtimeTokenAvailable then
    .runtimeToken
  else if facts.hasSemanticTarget && facts.inlineReifiedAvailable then
    .inlineReified
  else if facts.hasSemanticTarget && facts.mutableCollection.isSome then
    if facts.safe then
      .mutableSafe
    else if facts.targetNullable then
      .mutableUnsafeNullable
    else
      .mutableUnsafeNonNull
  else if !facts.safe then
    if !facts.targetNullable && facts.objectNullable && facts.hasSemanticTarget then
      .referenceUnsafeNullError
    else
      .referenceUnsafeConvert
  else if facts.referenceTargetSupported then
    .referenceSafeInstanceOf
  else
    .unsupportedSafeCast

/-- Inline reified casts use opcode 1 for `as` and opcode 2 for `as?`; all
    other routes do not emit an inline reified operation. -/
def castInlineOperation (facts : CastFacts) : UInt8 :=
  if decideCast facts == .inlineReified then
    if facts.safe then 2 else 1
  else
    0

inductive InstanceCheckRoute where
  | runtimeToken
  | inlineReified
  | needReferenceFacts
  | mutableCollectionCheck
  | referenceInstanceOf
  | unsupported
  deriving DecidableEq, Repr

structure InstanceCheckFacts where
  runtimeTokenAvailable : Bool
  inlineReifiedAvailable : Bool
  mutableCollection : Option MutableCollectionKind
  referenceFactsKnown : Bool
  referenceTargetSupported : Bool
  nullableTarget : Bool
  deriving DecidableEq, Repr

/-- Runtime type-check selection. `needReferenceFacts` is an explicit staging
    answer, not a fallback: lowering the erased semantic type can fail, so Swift
    must not compute it while a higher-priority runtime or inline-reified route
    is selected. Once reference facts are supplied, lack of a reference target
    is an error before the mutable-collection versus instanceof choice. -/
def decideInstanceCheck (facts : InstanceCheckFacts) : InstanceCheckRoute :=
  if facts.runtimeTokenAvailable then
    .runtimeToken
  else if facts.inlineReifiedAvailable then
    .inlineReified
  else if !facts.referenceFactsKnown then
    .needReferenceFacts
  else if !facts.referenceTargetSupported then
    .unsupported
  else if facts.mutableCollection.isSome then
    .mutableCollectionCheck
  else
    .referenceInstanceOf

/-- The fallback nullability correction applies only after a mutable-collection
    or ordinary-instanceof route has been selected. Runtime-token and
    inline-reified operations carry their own nullability behavior. -/
def instanceNullIsInstance (facts : InstanceCheckFacts) : Bool :=
  match decideInstanceCheck facts with
  | .mutableCollectionCheck | .referenceInstanceOf => facts.nullableTarget
  | .runtimeToken | .inlineReified | .needReferenceFacts | .unsupported => false

theorem cast_runtime_token_wins (facts : CastFacts) :
    facts.hasSemanticTarget = true → facts.runtimeTokenAvailable = true →
      decideCast facts = .runtimeToken := by
  intro semantic token
  simp [decideCast, semantic, token]

theorem cast_inline_reified_wins_after_runtime_token (facts : CastFacts) :
    facts.hasSemanticTarget = true → facts.runtimeTokenAvailable = false →
      facts.inlineReifiedAvailable = true → decideCast facts = .inlineReified := by
  intro semantic token inlineReified
  simp [decideCast, semantic, token, inlineReified]

theorem cast_mutable_safe_wins_before_reference (facts : CastFacts) (kind : MutableCollectionKind) :
    facts.safe = true → facts.hasSemanticTarget = true → facts.runtimeTokenAvailable = false →
      facts.inlineReifiedAvailable = false → facts.mutableCollection = some kind →
        decideCast facts = .mutableSafe := by
  intro safe semantic token inlineReified collection
  simp [decideCast, safe, semantic, token, inlineReified, collection]

theorem cast_mutable_unsafe_nullability_selects_null_preserving_plan (facts : CastFacts) (kind : MutableCollectionKind) :
    facts.safe = false → facts.hasSemanticTarget = true → facts.runtimeTokenAvailable = false →
      facts.inlineReifiedAvailable = false → facts.mutableCollection = some kind →
        facts.targetNullable = true → decideCast facts = .mutableUnsafeNullable := by
  intro safe semantic token inlineReified collection nullable
  simp [decideCast, safe, semantic, token, inlineReified, collection, nullable]

theorem cast_mutable_unsafe_nonnull_selects_require_nonnull_plan (facts : CastFacts) (kind : MutableCollectionKind) :
    facts.safe = false → facts.hasSemanticTarget = true → facts.runtimeTokenAvailable = false →
      facts.inlineReifiedAvailable = false → facts.mutableCollection = some kind →
        facts.targetNullable = false → decideCast facts = .mutableUnsafeNonNull := by
  intro safe semantic token inlineReified collection nullable
  simp [decideCast, safe, semantic, token, inlineReified, collection, nullable]

theorem cast_reference_null_error_requires_nullable_input_and_nonnull_target (facts : CastFacts) :
    facts.safe = false → facts.hasSemanticTarget = true → facts.runtimeTokenAvailable = false →
      facts.inlineReifiedAvailable = false → facts.mutableCollection = none →
        facts.targetNullable = false → facts.objectNullable = true →
          decideCast facts = .referenceUnsafeNullError := by
  intro safe semantic token inlineReified collection targetNullable objectNullable
  simp [decideCast, safe, semantic, token, inlineReified, collection, targetNullable, objectNullable]

theorem cast_safe_supported_reference_selects_instanceof (facts : CastFacts) :
    facts.safe = true → facts.hasSemanticTarget = false → facts.referenceTargetSupported = true →
      decideCast facts = .referenceSafeInstanceOf := by
  intro safe semantic supported
  simp [decideCast, safe, semantic, supported]

theorem cast_safe_unsupported_reference_selects_error (facts : CastFacts) :
    facts.safe = true → facts.hasSemanticTarget = false → facts.referenceTargetSupported = false →
      decideCast facts = .unsupportedSafeCast := by
  intro safe semantic supported
  simp [decideCast, safe, semantic, supported]

theorem instance_runtime_token_wins (facts : InstanceCheckFacts) :
    facts.runtimeTokenAvailable = true → decideInstanceCheck facts = .runtimeToken := by
  intro token
  simp [decideInstanceCheck, token]

theorem instance_inline_reified_wins_after_runtime_token (facts : InstanceCheckFacts) :
    facts.runtimeTokenAvailable = false → facts.inlineReifiedAvailable = true →
      decideInstanceCheck facts = .inlineReified := by
  intro token inlineReified
  simp [decideInstanceCheck, token, inlineReified]

theorem instance_fallback_waits_for_reference_facts (facts : InstanceCheckFacts) :
    facts.runtimeTokenAvailable = false → facts.inlineReifiedAvailable = false →
      facts.referenceFactsKnown = false → decideInstanceCheck facts = .needReferenceFacts := by
  intro token inlineReified known
  simp [decideInstanceCheck, token, inlineReified, known]

theorem instance_unsupported_reference_wins_before_mutable_collection (facts : InstanceCheckFacts) (kind : MutableCollectionKind) :
    facts.runtimeTokenAvailable = false → facts.inlineReifiedAvailable = false →
      facts.referenceFactsKnown = true → facts.referenceTargetSupported = false →
        facts.mutableCollection = some kind → decideInstanceCheck facts = .unsupported := by
  intro token inlineReified known supported collection
  simp [decideInstanceCheck, token, inlineReified, known, supported]

theorem instance_mutable_collection_wins_before_instanceof (facts : InstanceCheckFacts) (kind : MutableCollectionKind) :
    facts.runtimeTokenAvailable = false → facts.inlineReifiedAvailable = false →
      facts.referenceFactsKnown = true → facts.referenceTargetSupported = true →
        facts.mutableCollection = some kind → decideInstanceCheck facts = .mutableCollectionCheck := by
  intro token inlineReified known supported collection
  simp [decideInstanceCheck, token, inlineReified, known, supported, collection]

theorem instance_null_correction_follows_only_nullable_fallbacks (facts : InstanceCheckFacts) (kind : MutableCollectionKind) :
    facts.runtimeTokenAvailable = false → facts.inlineReifiedAvailable = false →
      facts.referenceFactsKnown = true → facts.referenceTargetSupported = true →
        facts.mutableCollection = some kind → facts.nullableTarget = true →
          instanceNullIsInstance facts = true := by
  intro token inlineReified known supported collection nullable
  simp [instanceNullIsInstance, decideInstanceCheck, token, inlineReified, known, supported, collection, nullable]

theorem instance_high_priority_routes_have_no_fallback_null_correction (facts : InstanceCheckFacts) :
    facts.runtimeTokenAvailable = true → instanceNullIsInstance facts = false := by
  intro token
  simp [instanceNullIsInstance, decideInstanceCheck, token]

end ParserProofs.JVMTypeCheckSelection
end

section
namespace ParserProofs.JVMVarargElement

inductive SubstitutionState where
  | unknown
  | unchanged
  | changed
  deriving Repr, DecidableEq

inductive ElementAction where
  | erased
  | specialized
  | needsSubstitution
  deriving Repr, DecidableEq

inductive ArrayRepresentation where
  | primitive
  | reference
  deriving Repr, DecidableEq

structure SelectionFacts where
  hasBinding : Bool
  hasSignature : Bool
  varargIndexInBounds : Bool
  isVararg : Bool
  parameterTypeInBounds : Bool
  deriving Repr, DecidableEq

/-- The call-site facts required before generic substitution may control the
physical vararg component. -/
def factsComplete (facts : SelectionFacts) : Bool :=
  facts.hasBinding && facts.hasSignature && facts.varargIndexInBounds &&
    facts.isVararg && facts.parameterTypeInBounds

/-- Substitution is requested only after the signature facts are complete.
Once supplied, a changed substitution selects the specialized component while
an unchanged substitution keeps the erased component. -/
def selectAction (facts : SelectionFacts) (substitution : SubstitutionState) : ElementAction :=
  if factsComplete facts then
    match substitution with
    | .unknown => .needsSubstitution
    | .unchanged => .erased
    | .changed => .specialized
  else
    .erased

/-- Reference arrays can be retyped with `Arrays.copyOf`. Primitive spread
arrays already carry their exact physical component representation. -/
def spreadNeedsCopy (spread : Bool) (representation : ArrayRepresentation) : Bool :=
  spread &&
    match representation with
    | .primitive => false
    | .reference => true

theorem specialized_iff_complete_and_changed (facts : SelectionFacts) (substitution : SubstitutionState) :
    selectAction facts substitution = .specialized ↔
      factsComplete facts = true ∧ substitution = .changed := by
  by_cases complete : factsComplete facts = true
  · cases substitution <;> simp [selectAction, complete]
  · cases substitution <;> simp [selectAction, complete]

theorem needsSubstitution_iff_complete_and_unknown (facts : SelectionFacts) (substitution : SubstitutionState) :
    selectAction facts substitution = .needsSubstitution ↔
      factsComplete facts = true ∧ substitution = .unknown := by
  by_cases complete : factsComplete facts = true
  · cases substitution <;> simp [selectAction, complete]
  · cases substitution <;> simp [selectAction, complete]

theorem incomplete_facts_select_erased (facts : SelectionFacts) (substitution : SubstitutionState)
    (incomplete : factsComplete facts = false) :
    selectAction facts substitution = .erased := by
  simp [selectAction, incomplete]

theorem unchanged_substitution_selects_erased (facts : SelectionFacts) :
    selectAction facts .unchanged = .erased := by
  by_cases complete : factsComplete facts = true <;> simp [selectAction, complete]

theorem known_substitution_never_needs_substitution (facts : SelectionFacts) (substitution : SubstitutionState)
    (known : substitution ≠ .unknown) :
    selectAction facts substitution ≠ .needsSubstitution := by
  cases substitution <;> by_cases complete : factsComplete facts = true <;> simp [selectAction, complete] at known ⊢

theorem spread_copy_iff_spread_reference_array
    (spread : Bool) (representation : ArrayRepresentation) :
    spreadNeedsCopy spread representation = true ↔
      spread = true ∧ representation = .reference := by
  cases spread <;> cases representation <;> simp [spreadNeedsCopy]

theorem primitive_spread_array_is_not_copied :
    spreadNeedsCopy true .primitive = false := rfl

theorem non_spread_input_is_not_copied (representation : ArrayRepresentation) :
    spreadNeedsCopy false representation = false := by
  cases representation <;> rfl

end ParserProofs.JVMVarargElement
end

section
namespace ParserProofs.JvmRecordValidation

def headerWidth : Nat := 5
def paramWidth : Nat := 2
def superWidth : Nat := 3

def byteAt (bytes : List UInt8) (index : Nat) : Nat :=
  (bytes.getD index 0).toNat

def flagAt (bytes : List UInt8) (index : Nat) : Bool :=
  byteAt bytes index != 0

def diagTargetTooOld : Nat := 0
def diagLocalClass : Nat := 1
def diagInvalidShape : Nat := 2
def diagNotRecordClass : Nat := 3
def diagNoConstructorParams : Nat := 4
def diagMutableConstructorProperty : Nat := 5
def diagNonFinalVararg : Nat := 6
def diagDelegatedInterface : Nat := 7
def diagClassSupertype : Nat := 8
def diagAdditionalField : Nat := 9

def appendDiag (acc : List Nat) (kind target : Nat) : List Nat :=
  acc ++ [kind, target]

def validInputLength (bytes : List UInt8) (paramCount superCount propertyCount : Nat) : Bool :=
  bytes.length == headerWidth + paramCount * paramWidth + superCount * superWidth + propertyCount

def paramOffset (index : Nat) : Nat := headerWidth + index * paramWidth

def superOffset (paramCount index : Nat) : Nat :=
  headerWidth + paramCount * paramWidth + index * superWidth

def propertyOffset (paramCount superCount index : Nat) : Nat :=
  headerWidth + paramCount * paramWidth + superCount * superWidth + index

def parameterDiagnostics (bytes : List UInt8) (paramCount : Nat) : List Nat :=
  (List.range paramCount).foldl (fun acc index =>
    let offset := paramOffset index
    let mutable := flagAt bytes offset
    let vararg := flagAt bytes (offset + 1)
    let afterMutable := if mutable then appendDiag acc diagMutableConstructorProperty 0 else acc
    if vararg && index + 1 != paramCount then appendDiag afterMutable diagNonFinalVararg 0 else afterMutable) []

def supertypeDiagnostics (bytes : List UInt8) (paramCount superCount : Nat) : List Nat :=
  (List.range superCount).foldl (fun acc index =>
    let offset := superOffset paramCount index
    if flagAt bytes offset then
      appendDiag acc diagDelegatedInterface index
    else if flagAt bytes (offset + 1) || flagAt bytes (offset + 2) then
      appendDiag acc diagClassSupertype index
    else
      acc) []

def propertyDiagnostics (bytes : List UInt8) (paramCount superCount propertyCount : Nat) : List Nat :=
  (List.range propertyCount).foldl (fun acc index =>
    if flagAt bytes (propertyOffset paramCount superCount index) then
      appendDiag acc diagAdditionalField index
    else
      acc) []

def diagnostics (bytes : List UInt8) (paramCount superCount propertyCount : Nat) : List Nat :=
  if !validInputLength bytes paramCount superCount propertyCount then []
  else if !flagAt bytes 0 then [diagNotRecordClass, 0]
  else if flagAt bytes 1 then [diagTargetTooOld, 0]
  else if flagAt bytes 2 then [diagLocalClass, 0]
  else if flagAt bytes 3 then [diagInvalidShape, 0]
  else if !flagAt bytes 4 then [diagNotRecordClass, 0]
  else
    let initial := if paramCount == 0 then [diagNoConstructorParams, 0] else []
    initial ++ parameterDiagnostics bytes paramCount ++
      supertypeDiagnostics bytes paramCount superCount ++
      propertyDiagnostics bytes paramCount superCount propertyCount

theorem malformed_input_has_no_plan
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hInvalid : validInputLength bytes paramCount superCount propertyCount = false) :
    diagnostics bytes paramCount superCount propertyCount = [] := by
  simp [diagnostics, hInvalid]

theorem early_exit_not_record_class_header
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = false) :
    diagnostics bytes paramCount superCount propertyCount = [diagNotRecordClass, 0] := by
  simp [diagnostics, hValid, h0]

theorem early_exit_target_too_old
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = true)
    (h1 : flagAt bytes 1 = true) :
    diagnostics bytes paramCount superCount propertyCount = [diagTargetTooOld, 0] := by
  simp [diagnostics, hValid, h0, h1]

theorem early_exit_local_class
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = true)
    (h1 : flagAt bytes 1 = false)
    (h2 : flagAt bytes 2 = true) :
    diagnostics bytes paramCount superCount propertyCount = [diagLocalClass, 0] := by
  simp [diagnostics, hValid, h0, h1, h2]

theorem early_exit_invalid_shape
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = true)
    (h1 : flagAt bytes 1 = false)
    (h2 : flagAt bytes 2 = false)
    (h3 : flagAt bytes 3 = true) :
    diagnostics bytes paramCount superCount propertyCount = [diagInvalidShape, 0] := by
  simp [diagnostics, hValid, h0, h1, h2, h3]

theorem early_exit_not_record_class_tail
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = true)
    (h1 : flagAt bytes 1 = false)
    (h2 : flagAt bytes 2 = false)
    (h3 : flagAt bytes 3 = false)
    (h4 : flagAt bytes 4 = false) :
    diagnostics bytes paramCount superCount propertyCount = [diagNotRecordClass, 0] := by
  simp [diagnostics, hValid, h0, h1, h2, h3, h4]

theorem post_gate_order_is_parameters_then_supertypes_then_properties
    (bytes : List UInt8) (paramCount superCount propertyCount : Nat)
    (hValid : validInputLength bytes paramCount superCount propertyCount = true)
    (h0 : flagAt bytes 0 = true)
    (h1 : flagAt bytes 1 = false)
    (h2 : flagAt bytes 2 = false)
    (h3 : flagAt bytes 3 = false)
    (h4 : flagAt bytes 4 = true) :
    diagnostics bytes paramCount superCount propertyCount =
      (if paramCount == 0 then [diagNoConstructorParams, 0] else []) ++
        parameterDiagnostics bytes paramCount ++
        supertypeDiagnostics bytes paramCount superCount ++
        propertyDiagnostics bytes paramCount superCount propertyCount := by
  simp [diagnostics, hValid, h0, h1, h2, h3, h4]

private def parameterStep (bytes : List UInt8) (paramCount : Nat) (acc : List Nat) (index : Nat) : List Nat :=
  let offset := paramOffset index
  let mutable := flagAt bytes offset
  let vararg := flagAt bytes (offset + 1)
  let afterMutable := if mutable then appendDiag acc diagMutableConstructorProperty 0 else acc
  if vararg && index + 1 != paramCount then appendDiag afterMutable diagNonFinalVararg 0 else afterMutable

theorem final_parameter_vararg_is_allowed
    (bytes : List UInt8) (n : Nat) (acc : List Nat) :
    parameterStep bytes (n + 1) acc n =
      if flagAt bytes (paramOffset n) then appendDiag acc diagMutableConstructorProperty 0 else acc := by
  simp [parameterStep]

theorem non_final_mutable_vararg_reports_mutable_before_vararg
    (bytes : List UInt8) (paramCount index : Nat) (acc : List Nat)
    (hMutable : flagAt bytes (paramOffset index) = true)
    (hVararg : flagAt bytes (paramOffset index + 1) = true)
    (hNonFinal : index + 1 ≠ paramCount) :
    parameterStep bytes paramCount acc index =
      acc ++ [diagMutableConstructorProperty, 0, diagNonFinalVararg, 0] := by
  simp [parameterStep, appendDiag, hMutable, hVararg, hNonFinal, List.append_assoc]

theorem parameterDiagnostics_step_last (bytes : List UInt8) (n : Nat) :
    parameterDiagnostics bytes (n + 1) =
      parameterStep bytes (n + 1) ((List.range n).foldl (parameterStep bytes (n + 1)) []) n := by
  change (List.range (n + 1)).foldl (parameterStep bytes (n + 1)) [] = _
  rw [List.range_succ, List.foldl_append]
  rfl

end ParserProofs.JvmRecordValidation
end
