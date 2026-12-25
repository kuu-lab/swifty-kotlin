import Init.Data.List.Find
import Init.Omega

section

/- Original module: JVMClasspathAndNominalTypes. -/

/-! Package boundaries and JDK import selection used by JVM classpath extraction. -/

namespace ParserProofs.JVMJDKPackageBoundary

def packagePrefixLength (uppercase : List Bool) : Nat :=
  match uppercase.dropLast with
  | _ :: _ :: candidates => 2 + candidates.findIdx id
  | _ => 0

theorem fewerThanThreeComponents (uppercase : List Bool) (h : uppercase.length < 3) :
    packagePrefixLength uppercase = 0 := by
  match uppercase with
  | [] | [_] | [_, _] => rfl
  | _ :: _ :: _ :: _ =>
    simp only [List.length_cons] at h
    omega

theorem scanningTheTerminalCannotChangeTheBoundary (first second terminal : Bool)
    (middle : List Bool) :
    packagePrefixLength ((first :: second :: middle) ++ [terminal]) =
      2 + min ((middle ++ [terminal]).findIdx id) middle.length := by
  have terminalDrop : [terminal].dropLast = [] := rfl
  simp only [packagePrefixLength, List.dropLast_append_of_ne_nil (by simp : [terminal] ≠ []),
    terminalDrop, List.append_nil, List.findIdx_append]
  have middleBound := List.findIdx_le_length (p := id) (xs := middle)
  split <;> omega

end ParserProofs.JVMJDKPackageBoundary

namespace ParserProofs.JVMJDKImportSelection

structure Selection where
  usesKotlinPath : Bool
  recursiveImport : Bool
  includeConcurrentParent : Bool
  deriving DecidableEq

def usesKotlinPath (path : String) : Bool :=
  path == "kotlin.io.path" || path.startsWith "kotlin.io.path." || path == "kotlin.io.Path"

def select (path packagePath : String) : Selection :=
  if usesKotlinPath path then
    ⟨true, false, false⟩
  else
    let concurrent := packagePath == "java/util/concurrent"
    ⟨false, concurrent || packagePath == "java/time" || packagePath == "java/nio", concurrent⟩

theorem kotlin_path_skips_imported_package (path packagePath : String)
    (isPath : usesKotlinPath path = true) :
    select path packagePath = ⟨true, false, false⟩ := by
  simp [select, isPath]

theorem concurrent_parent_requires_recursive_import (path packagePath : String)
    (includesParent : (select path packagePath).includeConcurrentParent = true) :
    (select path packagePath).recursiveImport = true := by
  by_cases isPath : usesKotlinPath path = true
  · simp [select, isPath] at includesParent
  · simp [select, isPath] at includesParent ⊢
    simp [includesParent]

end ParserProofs.JVMJDKImportSelection

section

/- Original module: JVMJavaNominalTypePlanning. -/

/-! Ancestry and Kotlin type mapping for imported JVM Java classes. -/

section
namespace ParserProofs.JVMJavaAncestry

-- Each name is its own inclusive ancestor. The caller queries direct parents,
-- not the imported class, whose visible parent list may have been rewritten.
def propagate (children : Array (List Nat)) (initial : Array UInt64)
    (root : Nat) (bit : UInt64) : Array UInt64 := Id.run do
  let mut masks := initial
  let mut pending := [root]
  -- Mark on enqueue: each vertex is enqueued at most once for this bit.
  masks := masks.set! root (masks[root]! ||| bit)
  for _ in [:children.size] do
    let parent :: rest := pending | break
    pending := rest
    for child in children[parent]! do
      let value := masks[child]!
      if value &&& bit == 0 then
        masks := masks.set! child (value ||| bit)
        pending := child :: pending
  return masks

def classify (children : Array (List Nat)) : Array UInt64 := Id.run do
  let mut masks := Array.replicate children.size (0 : UInt64)
  for root in [:min 4 children.size] do
    masks := propagate children masks root (1 <<< root.toUInt64)
  return masks

end ParserProofs.JVMJavaAncestry
end

section
namespace ParserProofs.JVMJavaToKotlinClassMap

def mappedTypes : List (String × String) := [
  ("java/lang/CharSequence", "kotlin.CharSequence"),
  ("java/lang/Comparable", "kotlin.Comparable<*>"),
  ("java/lang/Cloneable", "kotlin.Cloneable"),
  ("java/lang/Throwable", "kotlin.Throwable"),
  ("java/lang/Exception", "kotlin.Exception"),
  ("java/lang/RuntimeException", "kotlin.RuntimeException"),
  ("java/lang/Error", "kotlin.Error"),
  ("java/lang/AssertionError", "kotlin.AssertionError"),
  ("java/lang/Integer", "kotlin.Int"),
  ("java/lang/Long", "kotlin.Long"),
  ("java/lang/Double", "kotlin.Double"),
  ("java/lang/Float", "kotlin.Float"),
  ("java/lang/Boolean", "kotlin.Boolean"),
  ("java/lang/Byte", "kotlin.Byte"),
  ("java/lang/Short", "kotlin.Short"),
  ("java/lang/Character", "kotlin.Char"),
  ("java/lang/Number", "kotlin.Number"),
  ("java/lang/StringBuilder", "kotlin.text.StringBuilder"),
  ("java/lang/Appendable", "kotlin.text.Appendable"),
  ("java/lang/Deprecated", "kotlin.Deprecated"),
  ("java/lang/Enum", "kotlin.Enum<*>"),
  ("java/lang/Iterable", "kotlin.collections.Iterable<*>"),
  ("java/util/Iterator", "kotlin.collections.Iterator<*>"),
  ("java/util/Collection", "kotlin.collections.Collection<*>"),
  ("java/util/List", "kotlin.collections.List<*>"),
  ("java/util/Set", "kotlin.collections.Set<*>"),
  ("java/util/Map", "kotlin.collections.Map<*, *>"),
  ("java/util/ListIterator", "kotlin.collections.ListIterator<*>"),
  ("java/util/Map$Entry", "kotlin.collections.Map.Entry<*, *>"),
  -- SequencedCollection.reversed() covariantly returns List while its own signature
  -- erases to SequencedCollection; Collection keeps the stub override return-compatible.
  ("java/util/SequencedCollection", "kotlin.collections.Collection<*>"),
  ("java/util/SequencedSet", "kotlin.collections.Set<*>")
]

def javaLangExceptions : List String := [
  "NoSuchElementException", "UnsupportedOperationException", "Throwable", "Error",
  "AssertionError", "Exception", "RuntimeException", "IllegalArgumentException",
  "IllegalStateException", "IndexOutOfBoundsException", "ArrayIndexOutOfBoundsException",
  "ArithmeticException", "NumberFormatException", "NullPointerException",
  "ClassCastException", "NegativeArraySizeException", "OutOfMemoryError"
]

-- Erased Class references render as Class<*> so generic Class<T> extensions apply (KUU-4524).
def referenceOverrides : List (String × String) := [
  ("java/lang/String", "kotlin.String"),
  ("java/lang/Object", "kotlin.Any"),
  ("kotlin/coroutines/Continuation", "kotlin.coroutines.Continuation<*>"),
  ("java/lang/Class", "java.lang.Class<*>")
]

inductive SupertypeRule where
  | blocked
  | fixed (kotlin : String)
  | whenCovered (kotlin : String)
  | erased
  deriving DecidableEq, Repr

def supertypeOverrides : List (String × SupertypeRule) := [
  ("java/lang/Object", .fixed "kotlin.Any"),
  ("java/lang/String", .fixed "kotlin.String"),
  ("java/lang/Enum", .blocked),
  ("java/lang/Record", .blocked)
]

def signatureOverrides : List (String × String) := [
  ("java/lang/Object", "kotlin.Any"),
  ("java/lang/String", "kotlin.String"),
  ("java/lang/Comparable", "kotlin.Comparable")
]

def annotationTypes : List (String × String) := [
  ("java/lang/Class", "kotlin.reflect.KClass<*>")
]

structure PrimitiveDescriptor where
  descriptor : String
  kotlin : String
  array : Option String
  deriving DecidableEq, Repr

def primitiveDescriptors : List PrimitiveDescriptor := [
  ⟨"B", "kotlin.Byte", some "kotlin.ByteArray"⟩,
  ⟨"C", "kotlin.Char", some "kotlin.CharArray"⟩,
  ⟨"D", "kotlin.Double", some "kotlin.DoubleArray"⟩,
  ⟨"F", "kotlin.Float", some "kotlin.FloatArray"⟩,
  ⟨"I", "kotlin.Int", some "kotlin.IntArray"⟩,
  ⟨"J", "kotlin.Long", some "kotlin.LongArray"⟩,
  ⟨"S", "kotlin.Short", some "kotlin.ShortArray"⟩,
  ⟨"Z", "kotlin.Boolean", some "kotlin.BooleanArray"⟩,
  ⟨"V", "kotlin.Unit", none⟩
]

def lookup (table : List (String × α)) (name : String) : Option α :=
  (table.find? (·.1 == name)).map (·.2)

def typeBase (kotlin : String) : String :=
  String.ofList (kotlin.toList.takeWhile (· ≠ '<'))

def javaLangPrefix : String := "java/lang/"

def mappedType (name : String) : Option String := lookup mappedTypes name

def isJavaLangException (name : String) : Bool :=
  name.startsWith javaLangPrefix && javaLangExceptions.contains (name.drop javaLangPrefix.length).toString

def mappedException (name : String) : Option String :=
  if isJavaLangException name then mappedType name else none

def referenceType (name : String) : Option String :=
  (lookup referenceOverrides name).or (mappedType name)

-- Supertypes keep the erased JDK name because Java method stubs cannot satisfy the
-- property-style members of Kotlin mapped types; covered classes get no stub, so they
-- fall back to the provided Kotlin counterpart.
def supertypeRule (name : String) : SupertypeRule :=
  match lookup supertypeOverrides name, mappedException name, mappedType name with
  | some rule, _, _ => rule
  | none, some kotlin, _ => .fixed kotlin
  | none, none, some kotlin => .whenCovered (typeBase kotlin)
  | none, none, none => .erased

def supertypeName (covered : Bool) (name : String) : Option (Option String) :=
  match supertypeRule name with
  | .blocked => some none
  | .fixed kotlin => some (some kotlin)
  | .whenCovered kotlin => if covered then some (some kotlin) else none
  | .erased => none

def signatureBase (name : String) : Option String :=
  (lookup signatureOverrides name).or ((mappedType name).map typeBase)

def annotationType (name : String) : Option String := lookup annotationTypes name

def resolvesToKotlinDecl (covered : Bool) (name : String) : Bool :=
  covered && (mappedType name).isSome

def primitiveArrayOf (kotlin : String) : Option String :=
  (primitiveDescriptors.find? (·.kotlin == kotlin)).bind (·.array)

def classNames : List String :=
  (mappedTypes.map (·.1) ++ javaLangExceptions.map (javaLangPrefix ++ ·) ++ referenceOverrides.map (·.1) ++
    supertypeOverrides.map (·.1) ++ signatureOverrides.map (·.1) ++ annotationTypes.map (·.1)).eraseDups

theorem mappedTypesUnique : (mappedTypes.map (·.1)).Nodup := by decide +kernel

theorem descriptorsUnique : (primitiveDescriptors.map (·.descriptor)).Nodup := by decide +kernel

theorem mappedTypesTargetKotlin :
    mappedTypes.all (fun row => row.2.startsWith "kotlin.") = true := by decide +kernel

theorem primitiveArraysAppendArray :
    primitiveDescriptors.all (fun row => row.array.all (· == row.kotlin ++ "Array")) = true := by decide +kernel

theorem mappedExceptionsAreThrowables :
    classNames.all (fun name => (mappedException name).all fun kotlin =>
      ["kotlin.Throwable", "kotlin.Exception", "kotlin.RuntimeException", "kotlin.Error",
       "kotlin.AssertionError"].contains kotlin) = true := by decide +kernel

theorem signatureComparableDropsStarProjection :
    signatureBase "java/lang/Comparable" = some "kotlin.Comparable" ∧
      mappedType "java/lang/Comparable" = some "kotlin.Comparable<*>" := by decide +kernel

theorem signatureBaseIsMappedBase :
    classNames.all (fun name => (lookup signatureOverrides name).isSome ||
      signatureBase name == (mappedType name).map typeBase) = true := by decide +kernel

theorem coveredSupertypeIsMappedBase :
    classNames.all (fun name => (lookup supertypeOverrides name).isSome || (mappedException name).isSome ||
      supertypeName true name == (mappedType name).map (some ∘ typeBase)) = true := by decide +kernel

theorem uncoveredSupertypeKeepsErasedName :
    classNames.all (fun name => (lookup supertypeOverrides name).isSome || (mappedException name).isSome ||
      supertypeName false name == none) = true := by decide +kernel

theorem resolvesToKotlinDeclNeedsCoverage :
    classNames.all (fun name => !resolvesToKotlinDecl false name) = true := by decide +kernel

end ParserProofs.JVMJavaToKotlinClassMap
end

end

end

section

/- Original module: JVMTypeCheckSelectionAndValidation. -/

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

end
