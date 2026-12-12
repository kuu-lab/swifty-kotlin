set_option warningAsError true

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
  simp [decideInstanceCheck, token, inlineReified, known, supported, collection]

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
