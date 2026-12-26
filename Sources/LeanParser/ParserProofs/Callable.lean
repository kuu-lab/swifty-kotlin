import Std.Data.HashSet.Basic

set_option warningAsError true

namespace ParserProofs.CallableConflict

structure Declaration where
  isExpect : Bool := false
  isActual : Bool := false
  isSynthetic : Bool := false
  isPrivate : Bool := false
  isTopLevel : Bool := false
  isImported : Bool := false
  isBundledStdlib : Bool := false

inductive Comparison where
  | skip
  | source
  | jvmErased
  deriving DecidableEq, Repr

def expectActualPair (incoming existing : Declaration) : Bool :=
  incoming.isExpect != incoming.isActual &&
  existing.isExpect != existing.isActual &&
  incoming.isExpect != existing.isExpect

def privateAcrossFiles (incoming existing : Declaration) (differentFiles : Bool) : Bool :=
  incoming.isPrivate && existing.isPrivate && incoming.isTopLevel && existing.isTopLevel &&
  differentFiles

def comparison (incoming existing : Declaration)
    (isJVM importedStub differentFiles : Bool) : Comparison :=
  if isJVM && importedStub then .skip
  else if expectActualPair incoming existing ||
      incoming.isSynthetic != existing.isSynthetic ||
      privateAcrossFiles incoming existing differentFiles then .skip
  else if isJVM then .jvmErased
  else if incoming.isImported || existing.isImported ||
      incoming.isBundledStdlib || existing.isBundledStdlib then .skip
  else .source

theorem jvmImportedStubSkips (incoming existing : Declaration) (differentFiles : Bool) :
    comparison incoming existing true true differentFiles = .skip := by
  simp [comparison]

theorem privateAcrossFilesSkips (incoming existing : Declaration)
    (isJVM importedStub differentFiles : Bool)
    (disjoint : privateAcrossFiles incoming existing differentFiles = true) :
    comparison incoming existing isJVM importedStub differentFiles = .skip := by
  simp [comparison, disjoint]

theorem jvmDoesNotUseSourceExemptions (incoming existing : Declaration) (differentFiles : Bool)
    (eligible : (expectActualPair incoming existing ||
      incoming.isSynthetic != existing.isSynthetic ||
      privateAcrossFiles incoming existing differentFiles) = false) :
    comparison incoming existing true false differentFiles = .jvmErased := by
  simp [comparison, eligible]

end ParserProofs.CallableConflict

namespace ParserProofs.CallableInvocationScope

inductive NamedImport where
  | unrelated
  | unaliased
  | matchingAlias
  | differentAlias
  deriving DecidableEq

structure Lookup where
  hasNominalOwner : Unit → Bool
  isMemberExtension : Unit → Bool
  importCount : Unit → Option Nat
  namedImport : Nat → NamedImport
  isSamePackage : Unit → Bool
  hasWildcardImport : Unit → Bool

def hasNamedImport (lookup : Nat → NamedImport) (index : Nat) : Nat → Bool
  | 0 => false
  | remaining + 1 =>
    match lookup index with
    | .unaliased | .matchingAlias => true
    | .unrelated | .differentAlias => hasNamedImport lookup (index + 1) remaining

def priority (isLocal : Bool) (lookup : Lookup) : UInt8 :=
  if isLocal then 1
  else if lookup.hasNominalOwner () then
    if lookup.isMemberExtension () then 1 else 0
  else match lookup.importCount () with
    | none => 0
    | some count =>
      if hasNamedImport lookup.namedImport 0 count then 2
      else if lookup.isSamePackage () then 3
      else if lookup.hasWildcardImport () then 4
      else 5

theorem local_precedes_lookup (lookup : Lookup) : priority true lookup = 1 := rfl

theorem nominal_owner_precedes_imports (lookup : Lookup) (owner : lookup.hasNominalOwner () = true) :
    priority false lookup = (if lookup.isMemberExtension () then 1 else 0) := by
  simp [priority, owner]

theorem explicit_import_precedes_package
    (lookup : Lookup) (count : Nat) (owner : lookup.hasNominalOwner () = false)
    (file : lookup.importCount () = some count) (named : hasNamedImport lookup.namedImport 0 count = true) :
    priority false lookup = 2 := by
  simp [priority, owner, file, named]

theorem same_package_precedes_wildcard
    (lookup : Lookup) (count : Nat) (owner : lookup.hasNominalOwner () = false)
    (file : lookup.importCount () = some count) (named : hasNamedImport lookup.namedImport 0 count = false)
    (samePackage : lookup.isSamePackage () = true) :
    priority false lookup = 3 := by
  simp [priority, owner, file, named, samePackage]

end ParserProofs.CallableInvocationScope

/-
Callable-value invoke ABI selection. The runtime dispatch ABI is keyed by the
source-level value arity: context receivers first, then the extension receiver,
then ordinary value parameters. The callable object itself is not part of this
arity; lowering prepends it separately.
-/

namespace ParserProofs.CallableInvokeABI

structure InvokeShape where
  contextReceiverCount : Nat
  valueParameterCount : Nat
  hasExtensionReceiver : Bool
  isSuspend : Bool
deriving Repr, DecidableEq

def valueArity (shape : InvokeShape) : Nat :=
  shape.contextReceiverCount + (if shape.hasExtensionReceiver then 1 else 0) + shape.valueParameterCount

inductive InvokeSelection where
  | fallback
  | regular (arity : Nat)
  | suspend (arity : Nat)
deriving Repr, DecidableEq

def selectInvokeABI (shape : InvokeShape) : InvokeSelection :=
  let arity := valueArity shape
  if shape.isSuspend then
    if arity ≤ 6 then .suspend arity else .fallback
  else
    if arity ≤ 22 then .regular arity else .fallback

theorem value_arity_counts_receivers_before_parameters :
    valueArity ⟨2, 3, true, false⟩ = 6 := by
  decide

theorem value_arity_ignores_the_callable_object :
    valueArity ⟨0, 0, false, false⟩ = 0 := by
  decide

theorem value_arity_matches_legacy_component_sum (shape : InvokeShape) :
    valueArity shape =
      shape.contextReceiverCount + shape.valueParameterCount +
        (if shape.hasExtensionReceiver then 1 else 0) := by
  cases receiver : shape.hasExtensionReceiver <;> simp [valueArity, receiver, Nat.add_assoc, Nat.add_comm, Nat.add_left_comm]

theorem regular_within_limit_selects_regular (shape : InvokeShape)
    (regular : shape.isSuspend = false) (withinLimit : valueArity shape ≤ 22) :
    selectInvokeABI shape = .regular (valueArity shape) := by
  simp [selectInvokeABI, regular, withinLimit]

theorem suspend_within_limit_selects_suspend (shape : InvokeShape)
    (suspend : shape.isSuspend = true) (withinLimit : valueArity shape ≤ 6) :
    selectInvokeABI shape = .suspend (valueArity shape) := by
  simp [selectInvokeABI, suspend, withinLimit]

theorem regular_selection_is_in_range {shape : InvokeShape} {arity : Nat}
    (selected : selectInvokeABI shape = .regular arity) :
    shape.isSuspend = false ∧ arity ≤ 22 := by
  unfold selectInvokeABI at selected
  by_cases suspend : shape.isSuspend = true
  · simp [suspend] at selected
    split at selected <;> contradiction
  · have isFalse : shape.isSuspend = false := Bool.eq_false_of_ne_true suspend
    simp [isFalse] at selected
    by_cases inRange : valueArity shape ≤ 22
    · simp [inRange] at selected
      cases selected
      exact ⟨isFalse, inRange⟩
    · simp [inRange] at selected

theorem suspend_selection_is_in_range {shape : InvokeShape} {arity : Nat}
    (selected : selectInvokeABI shape = .suspend arity) :
    shape.isSuspend = true ∧ arity ≤ 6 := by
  unfold selectInvokeABI at selected
  by_cases suspend : shape.isSuspend = true
  · simp [suspend] at selected
    by_cases inRange : valueArity shape ≤ 6
    · simp [inRange] at selected
      cases selected
      exact ⟨suspend, inRange⟩
    · simp [inRange] at selected
  · have isFalse : shape.isSuspend = false := Bool.eq_false_of_ne_true suspend
    simp [isFalse] at selected
    split at selected <;> contradiction

theorem regular_above_limit_falls_back (shape : InvokeShape)
    (regular : shape.isSuspend = false) (aboveLimit : ¬ valueArity shape ≤ 22) :
    selectInvokeABI shape = .fallback := by
  simp [selectInvokeABI, regular, aboveLimit]

theorem suspend_above_limit_falls_back (shape : InvokeShape)
    (suspend : shape.isSuspend = true) (aboveLimit : ¬ valueArity shape ≤ 6) :
    selectInvokeABI shape = .fallback := by
  simp [selectInvokeABI, suspend, aboveLimit]

theorem regular_boundary_is_selected :
    selectInvokeABI ⟨0, 22, false, false⟩ = .regular 22 := by
  decide

theorem regular_above_boundary_falls_back :
    selectInvokeABI ⟨0, 23, false, false⟩ = .fallback := by
  decide

theorem suspend_boundary_is_selected :
    selectInvokeABI ⟨0, 6, false, true⟩ = .suspend 6 := by
  decide

theorem suspend_above_boundary_falls_back :
    selectInvokeABI ⟨0, 7, false, true⟩ = .fallback := by
  decide

theorem mixed_context_extension_and_parameters_share_one_arity :
    selectInvokeABI ⟨2, 3, true, false⟩ = .regular 6 ∧
      selectInvokeABI ⟨2, 3, true, true⟩ = .suspend 6 := by
  decide

end ParserProofs.CallableInvokeABI

namespace ParserProofs.CallableReferenceDescription

inductive TargetKind where
  | missing
  | constructor
  | other
  deriving DecidableEq, Repr

inductive OwnerKind where
  | none
  | class
  | interface
  | object
  | enumClass
  | annotationClass
  | other
  deriving DecidableEq, Repr

inductive FunctionForm where
  | fallback
  | constructor
  | innerConstructor
  | member
  | memberExtension
  | extension
  | topLevel
  deriving DecidableEq, Repr

inductive PropertyForm where
  | unresolved
  | topLevel
  | member
  | extension
  | memberExtension
  deriving DecidableEq, Repr

structure FunctionTypeFacts where
  parameterTypeNames : List String
  returnTypeName : String
  isSuspend : Bool
  deriving DecidableEq, Repr

structure SignatureFacts where
  receiverTypeName : Option String
  parameterTypeNames : List String
  returnTypeName : String
  deriving DecidableEq, Repr

structure FunctionReferenceFacts where
  name : String
  callableType : Option FunctionTypeFacts
  signature : Option SignatureFacts
  targetKind : TargetKind
  targetIsMemberExtension : Bool
  ownerReceiverTypeName : Option String
  innerConstructorOuterTypeName : Option String
  deriving DecidableEq, Repr

structure PropertyReferenceFacts where
  memberName : String
  isMutable : Bool
  returnTypeName : String
  hasPropertySymbol : Bool
  ownerKind : OwnerKind
  ownerQualifiedName : String
  extensionReceiverTypeName : Option String
  deriving DecidableEq, Repr

def commaJoin : List String → String
  | [] => ""
  | first :: rest => rest.foldl (fun rendered item => rendered ++ ", " ++ item) first

def signatureReceiverTypeName (facts : FunctionReferenceFacts) : Option String := do
  let signature ← facts.signature
  signature.receiverTypeName

def valueReceiverTypeName (facts : FunctionReferenceFacts) : Option String :=
  match signatureReceiverTypeName facts with
  | some receiver => some receiver
  | none => facts.ownerReceiverTypeName

def functionForm (facts : FunctionReferenceFacts) : FunctionForm :=
  if facts.callableType.isNone then
    .fallback
  else if facts.targetKind == .constructor then
    if facts.innerConstructorOuterTypeName.isSome then .innerConstructor else .constructor
  else if facts.targetIsMemberExtension && (valueReceiverTypeName facts).isSome then
    .memberExtension
  else if facts.ownerReceiverTypeName.isSome then
    .member
  else if (signatureReceiverTypeName facts).isSome then
    .extension
  else
    .topLevel

def functionReceiverTypeName (facts : FunctionReferenceFacts) : Option String :=
  match functionForm facts with
  | .constructor | .innerConstructor => facts.innerConstructorOuterTypeName
  | .memberExtension => valueReceiverTypeName facts
  | .extension => signatureReceiverTypeName facts
  | .member => valueReceiverTypeName facts
  | .topLevel | .fallback => none

theorem member_extension_selects_effective_receiver (facts : FunctionReferenceFacts)
    (isMemberExtension : functionForm facts = .memberExtension) :
    functionReceiverTypeName facts = valueReceiverTypeName facts := by
  simp [functionReceiverTypeName, isMemberExtension]

theorem constructor_selects_inner_outer_receiver (facts : FunctionReferenceFacts)
    (isConstructor : functionForm facts = .innerConstructor) :
    functionReceiverTypeName facts = facts.innerConstructorOuterTypeName := by
  simp [functionReceiverTypeName, isConstructor]

def receiverPrefix (receiverTypeName : Option String) : String :=
  match receiverTypeName with
  | some receiver => receiver ++ "."
  | none => ""

def renderedFunctionName (targetKind : TargetKind) (name : String) : String :=
  if targetKind == .constructor then "`" ++ name ++ "`" else name

def renderFunctionReference (facts : FunctionReferenceFacts) : String :=
  match facts.callableType with
  | none => "fun " ++ facts.name ++ "()"
  | some callableType =>
      let parameterTypeNames :=
        match facts.signature with
        | some signature => signature.parameterTypeNames
        | none => callableType.parameterTypeNames
      let returnTypeName :=
        match facts.signature with
        | some signature => signature.returnTypeName
        | none => callableType.returnTypeName
      let suspendPrefix := if callableType.isSuspend then "suspend fun " else "fun "
      suspendPrefix ++ receiverPrefix (functionReceiverTypeName facts) ++
        renderedFunctionName facts.targetKind facts.name ++
        "(" ++ commaJoin parameterTypeNames ++ "): " ++ returnTypeName

def validPropertyOwnerName (facts : PropertyReferenceFacts) : Option String :=
  if !facts.hasPropertySymbol || facts.ownerQualifiedName.isEmpty then
    none
  else
    match facts.ownerKind with
    | .class | .interface | .object | .enumClass | .annotationClass => some facts.ownerQualifiedName
    | .none | .other => none

def propertyForm (facts : PropertyReferenceFacts) : PropertyForm :=
  if !facts.hasPropertySymbol then
    .unresolved
  else
    match facts.extensionReceiverTypeName with
    | some _ =>
        if (validPropertyOwnerName facts).isSome then .memberExtension else .extension
    | none =>
        if (validPropertyOwnerName facts).isSome then .member else .topLevel

def propertyOwnerPrefix (facts : PropertyReferenceFacts) : String :=
  match propertyForm facts with
  | .unresolved | .topLevel => ""
  | .member => receiverPrefix (validPropertyOwnerName facts)
  | .extension => receiverPrefix facts.extensionReceiverTypeName
  | .memberExtension =>
      match validPropertyOwnerName facts, facts.extensionReceiverTypeName with
      | some owner, some receiver => owner ++ ".(" ++ receiver ++ ".)"
      | _, _ => ""

theorem member_extension_property_prefix_uses_both_types (facts : PropertyReferenceFacts)
    (isMemberExtension : propertyForm facts = .memberExtension) :
    propertyOwnerPrefix facts =
      match validPropertyOwnerName facts, facts.extensionReceiverTypeName with
      | some owner, some receiver => owner ++ ".(" ++ receiver ++ ".)"
      | _, _ => "" := by
  simp [propertyOwnerPrefix, isMemberExtension]

def renderPropertyReference (facts : PropertyReferenceFacts) : String :=
  (if facts.isMutable then "var " else "val ") ++ propertyOwnerPrefix facts ++
    facts.memberName ++ ": " ++ facts.returnTypeName

private def functionFixture : FunctionReferenceFacts :=
  { name := "member"
    callableType := some ⟨["kotlin.Int"], "kotlin.String", false⟩
    signature := some ⟨some "sample.Holder", ["kotlin.Long"], "kotlin.String"⟩
    targetKind := .other
    targetIsMemberExtension := false
    ownerReceiverTypeName := some "sample.Holder"
    innerConstructorOuterTypeName := none }

theorem signature_receiver_precedes_owner_receiver :
    renderFunctionReference functionFixture =
      "fun sample.Holder.member(kotlin.Long): kotlin.String" := by
  decide

theorem inner_constructor_uses_outer_owner_and_backticks :
    renderFunctionReference
      { name := "<init>"
        callableType := some ⟨["kotlin.Int"], "sample.Outer.Inner", false⟩
        signature := some ⟨none, ["kotlin.Int"], "sample.Outer.Inner"⟩
        targetKind := .constructor
        targetIsMemberExtension := false
        ownerReceiverTypeName := some "sample.Outer.Inner"
        innerConstructorOuterTypeName := some "sample.Outer" } =
      "fun sample.Outer.`<init>`(kotlin.Int): sample.Outer.Inner" := by
  decide

theorem plain_constructor_has_no_owner_prefix :
    renderFunctionReference
      { name := "<init>"
        callableType := some ⟨[], "sample.Holder", false⟩
        signature := some ⟨some "sample.Holder", [], "sample.Holder"⟩
        targetKind := .constructor
        targetIsMemberExtension := false
        ownerReceiverTypeName := some "sample.Holder"
        innerConstructorOuterTypeName := none } =
      "fun `<init>`(): sample.Holder" := by
  decide

theorem missing_function_type_uses_fallback_shape :
    renderFunctionReference
      { name := "opaque"
        callableType := none
        signature := some ⟨some "sample.Owner", ["kotlin.Int"], "kotlin.String"⟩
        targetKind := .other
        targetIsMemberExtension := false
        ownerReceiverTypeName := some "sample.Owner"
        innerConstructorOuterTypeName := none } =
      "fun opaque()" := by
  decide

theorem suspend_prefix_comes_from_callable_type :
    renderFunctionReference
      { name := "load"
        callableType := some ⟨["kotlin.Int"], "kotlin.String", true⟩
        signature := none
        targetKind := .other
        targetIsMemberExtension := false
        ownerReceiverTypeName := none
        innerConstructorOuterTypeName := none } =
      "suspend fun load(kotlin.Int): kotlin.String" := by
  decide

theorem member_extension_is_semantically_distinct_with_same_receiver_shape :
    functionForm
      { name := "extend"
        callableType := some ⟨[], "kotlin.String", false⟩
        signature := some ⟨some "kotlin.String", [], "kotlin.String"⟩
        targetKind := .other
        targetIsMemberExtension := true
        ownerReceiverTypeName := some "sample.Holder"
        innerConstructorOuterTypeName := none } = .memberExtension ∧
    renderFunctionReference
      { name := "extend"
        callableType := some ⟨[], "kotlin.String", false⟩
        signature := some ⟨some "kotlin.String", [], "kotlin.String"⟩
        targetKind := .other
        targetIsMemberExtension := true
        ownerReceiverTypeName := some "sample.Holder"
        innerConstructorOuterTypeName := none } =
      "fun kotlin.String.extend(): kotlin.String" := by
  decide

theorem mutable_member_extension_property_shape :
    renderPropertyReference
      { memberName := "score"
        isMutable := true
        returnTypeName := "kotlin.Int"
        hasPropertySymbol := true
        ownerKind := .class
        ownerQualifiedName := "sample.Holder"
        extensionReceiverTypeName := some "kotlin.String" } =
      "var sample.Holder.(kotlin.String.)score: kotlin.Int" := by
  decide

theorem immutable_member_property_shape :
    renderPropertyReference
      { memberName := "name"
        isMutable := false
        returnTypeName := "kotlin.String"
        hasPropertySymbol := true
        ownerKind := .object
        ownerQualifiedName := "sample.Holder"
        extensionReceiverTypeName := none } =
      "val sample.Holder.name: kotlin.String" := by
  decide

theorem unsupported_or_empty_owner_is_not_a_member_prefix :
    renderPropertyReference
      { memberName := "top"
        isMutable := true
        returnTypeName := "kotlin.Int"
        hasPropertySymbol := true
        ownerKind := .other
        ownerQualifiedName := "sample.Ignored"
        extensionReceiverTypeName := none } = "var top: kotlin.Int" ∧
    renderPropertyReference
      { memberName := "top"
        isMutable := true
        returnTypeName := "kotlin.Int"
        hasPropertySymbol := true
        ownerKind := .class
        ownerQualifiedName := ""
        extensionReceiverTypeName := none } = "var top: kotlin.Int" := by
  decide

theorem receiver_only_extension_property_shape :
    renderPropertyReference
      { memberName := "size"
        isMutable := false
        returnTypeName := "kotlin.Int"
        hasPropertySymbol := true
        ownerKind := .none
        ownerQualifiedName := ""
        extensionReceiverTypeName := some "kotlin.String" } =
      "val kotlin.String.size: kotlin.Int" := by
  decide

end ParserProofs.CallableReferenceDescription

namespace ParserProofs.CallableReferenceTarget

inductive ExpectedContext where
  | unconstrained
  | returnOnly
  | function (allowRelaxedReturn : Bool)
  | invalid

inductive Probe where
  | returnOnly
  | exactFunction
  | relaxedReturn
  deriving DecidableEq

structure Binding where
  requiresAdapter : Bool
  isGeneric : Bool

def Binding.priority (binding : Binding) : Nat :=
  (if binding.requiresAdapter then 2 else 0) + (if binding.isGeneric then 1 else 0)

private def onlyCandidate : List Nat → Option Nat
  | [candidate] => some candidate
  | _ => none

private def strongestMatch [Monad m] (candidates : List Nat) (probe : Probe)
    (bindingFor : Probe → Nat → m (Option Binding)) : m (Option Nat) := do
  let mut best : Option (Nat × Nat) := none
  for candidate in candidates do
    if let some binding ← bindingFor probe candidate then
      -- A relaxed match had no exact binding, so the exact adapter check did not rank it as an adapter.
      let priority := if probe == .relaxedReturn then { binding with requiresAdapter := false }.priority
        else binding.priority
      if best.all (fun (_, bestPriority) => priority < bestPriority) then
        best := some (candidate, priority)
  return best.map Prod.fst

def choose [Monad m] (candidates : List Nat) (expectedContext : m ExpectedContext)
    (bindingFor : Probe → Nat → m (Option Binding))
    (allowsUnmatched : Nat → m Bool) : m (Option Nat) := do
  if candidates.isEmpty then return none
  let sorted := candidates.mergeSort (· ≤ ·)
  let singleton := onlyCandidate sorted
  match ← expectedContext with
  | .unconstrained => return singleton
  | .invalid => return none
  | .returnOnly =>
    let matched ← sorted.filterM fun candidate => return (← bindingFor .returnOnly candidate).isSome
    return if matched.isEmpty then singleton else onlyCandidate matched
  | .function allowRelaxedReturn =>
    let exact ← strongestMatch sorted .exactFunction bindingFor
    if exact.isSome then return exact
    if allowRelaxedReturn then
      let relaxed ← strongestMatch sorted .relaxedReturn bindingFor
      if relaxed.isSome then return relaxed
    let some candidate := singleton | return none
    return if ← allowsUnmatched candidate then singleton else none

theorem direct_before_adapter (directGeneric adapterGeneric : Bool) :
    (Binding.mk false directGeneric).priority < (Binding.mk true adapterGeneric).priority := by
  cases directGeneric <;> cases adapterGeneric <;> decide

theorem concrete_before_generic (requiresAdapter : Bool) :
    (Binding.mk requiresAdapter false).priority < (Binding.mk requiresAdapter true).priority := by
  cases requiresAdapter <;> decide

theorem onlyCandidate_eq_some (candidates : List Nat) (candidate : Nat) :
    onlyCandidate candidates = some candidate ↔ candidates = [candidate] := by
  cases candidates with
  | nil => simp [onlyCandidate]
  | cons first rest =>
    cases rest with
    | nil => simp [onlyCandidate]
    | cons second tail => simp [onlyCandidate]

end ParserProofs.CallableReferenceTarget

section

namespace ParserProofs.CallableReferenceInferenceContext

structure Summary where
  contains : Bool := false
  directParameter : Option UInt64 := none
  postponed : Option UInt64 := none
  deriving Inhabited

def parameter (isInferenceParameter captured : Bool) (symbol : UInt64) : Summary :=
  { contains := isInferenceParameter && !captured
    directParameter := if isInferenceParameter then some symbol else none }

def function (inputContains : Bool) (result : Summary) : Summary :=
  { contains := inputContains || result.contains
    postponed := if inputContains then none else result.directParameter }

theorem postponed_iff_return_parameter_and_no_inference_input
    (inputContains : Bool) (result : Summary) (symbol : UInt64) :
    (function inputContains result).postponed = some symbol ↔
      inputContains = false ∧ result.directParameter = some symbol := by
  cases inputContains <;> simp [function]

theorem captured_parameter_is_only_visible_as_a_direct_return (symbol : UInt64) :
    (parameter true true symbol).contains = false ∧
      (function false (parameter true true symbol)).postponed = some symbol := by
  simp [parameter, function]

def summarize (nodes children : Array UInt64) (parameters : Std.HashSet UInt64) : Option Summary := do
  guard (nodes.size % 2 == 0)
  let mut summaries : Array Summary := #[]
  let mut childStart := 0
  for index in [:nodes.size / 2] do
    let tag := nodes[index * 2]!
    let payload := nodes[index * 2 + 1]!
    match tag with
    | 0 => summaries := summaries.push {}
    | 1 | 2 => summaries := summaries.push (parameter (parameters.contains payload) (tag == 2) payload)
    | 3 | 4 =>
      let childEnd := payload.toNat
      guard (childStart <= childEnd && childEnd <= children.size)
      guard (tag != 4 || childStart < childEnd)
      let inputEnd := if tag == 4 then childEnd - 1 else childEnd
      let mut contains := false
      for childIndex in [childStart:inputEnd] do
        let child ← summaries[children[childIndex]!.toNat]?
        contains := contains || child.contains
      let summary ← if tag == 4 then do
          let result ← summaries[children[inputEnd]!.toNat]?
          pure (function contains result)
        else pure { contains := contains }
      summaries := summaries.push summary
      childStart := childEnd
    | _ => none
  guard (childStart == children.size)
  summaries.back?

end ParserProofs.CallableReferenceInferenceContext

end

section

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.CallableReferenceBranchAdaptation

inductive PathNode where
  | block (expression : Nat)
  | blockWithoutTrailing (expression : Nat)
  | functionReference (expression : Nat)
  | propertyReference (expression : Nat)
  | other (expression : Nat)
  deriving Repr, DecidableEq

structure BranchFacts where
  sameType : Bool
  isFunctionType : Bool
  isSubtype : Bool
  path : List PathNode
  deriving Repr, DecidableEq

structure Plan where
  branchIndex : Nat
  reference : Nat
  wrappers : List Nat
  deriving Repr, DecidableEq

private def terminalAux : List PathNode → List Nat → Option (Nat × List Nat)
  | [], _ => none
  | .block expression :: rest, wrappers => terminalAux rest (expression :: wrappers)
  | .blockWithoutTrailing _ :: _, _ => none
  | .functionReference expression :: _, wrappers => some (expression, wrappers)
  | .propertyReference _ :: _, _ => none
  | .other _ :: _, _ => none

def terminal (path : List PathNode) : Option (Nat × List Nat) :=
  terminalAux path []

def planBranch (resultIsFunction : Bool) (index : Nat) (branch : BranchFacts) : Option Plan :=
  if resultIsFunction && !branch.sameType && branch.isFunctionType && branch.isSubtype then
    match terminal branch.path with
    | some (reference, wrappers) => some ⟨index, reference, wrappers⟩
    | none => none
  else
    none

def plans
    (resultIsFunction : Bool)
    (expressionCount typeCount : Nat)
    (branches : List BranchFacts) : List Plan :=
  if expressionCount != typeCount || expressionCount != branches.length then
    []
  else
    branches.zipIdx.filterMap fun (branch, index) => planBranch resultIsFunction index branch

theorem nested_blocks_return_inner_to_outer_wrapper_order :
    plans true 1 1 [⟨false, true, true, [.block 11, .block 12, .functionReference 13]⟩] =
      [⟨0, 13, [12, 11]⟩] := by
  decide +kernel

theorem branch_order_is_preserved :
    plans true 2 2 [
      ⟨false, true, true, [.functionReference 21]⟩,
      ⟨false, true, true, [.block 30, .functionReference 31]⟩
    ] = [⟨0, 21, []⟩, ⟨1, 31, [30]⟩] := by
  decide +kernel

theorem only_adaptable_function_references_are_selected :
    plans true 7 7 [
      ⟨false, true, true, [.functionReference 1]⟩,
      ⟨false, true, true, [.propertyReference 2]⟩,
      ⟨true, true, true, [.functionReference 3]⟩,
      ⟨false, false, true, [.functionReference 4]⟩,
      ⟨false, true, false, [.functionReference 5]⟩,
      ⟨false, true, true, [.blockWithoutTrailing 6]⟩,
      ⟨false, true, true, [.other 7]⟩
    ] = [⟨0, 1, []⟩] := by
  decide +kernel

theorem non_function_result_and_mismatched_branch_lists_are_rejected :
    plans false 1 1 [⟨false, true, true, [.functionReference 1]⟩] = [] ∧
    plans true 1 2 [⟨false, true, true, [.functionReference 1]⟩] = [] := by
  decide +kernel

end ParserProofs.CallableReferenceBranchAdaptation
end

section
namespace ParserProofs.CallableReflectionParameterPlan

inductive NameSource where
  | none
  | context
  | value
  | setter
  deriving BEq, DecidableEq, Repr

structure Input where
  parameterCount : Nat
  receiverCount : Nat
  contextParameterCount : Nat
  contextParameterSymbolCount : Nat
  valueParameterSymbolCount : Nat
  optionalFlags : Array Bool
  varargFlags : Array Bool
  isSetter : Bool
  hasReceiverTargetInfo : Bool
  receiverMatchesContext : Bool
  isExtensionPropertyReceiver : Bool
  receiverOwnerIsClassLike : Bool
  deriving BEq, DecidableEq, Repr

structure Parameter where
  nameSource : NameSource
  nameIndex : Nat
  valueParameterIndex : Option Nat
  isOptional : Bool
  isVararg : Bool
  kind : Nat
  deriving BEq, DecidableEq, Repr

def receiverKind (input : Input) (index : Nat) : Nat :=
  if input.receiverCount > 1 then
    if index == 0 then 0 else 1
  else if !input.hasReceiverTargetInfo then 0
  else if input.receiverMatchesContext then 3
  else if input.isExtensionPropertyReceiver then 1
  else if input.receiverOwnerIsClassLike then 0
  else 1

def parameterPlan (input : Input) (index : Nat) : Parameter :=
  let isReceiver := index < input.receiverCount
  let contextIndex := index - input.receiverCount
  let isContext := !isReceiver && contextIndex < input.contextParameterCount
  let hasValueIndex := !isReceiver && !isContext
  let valueIndex := index - input.receiverCount - input.contextParameterCount
  let boundContextCount := input.contextParameterSymbolCount - input.contextParameterCount
  let contextSymbolIndex := boundContextCount + contextIndex
  let useSetterName := input.isSetter && index + 1 == input.parameterCount
  let nameSource :=
    if useSetterName then NameSource.setter
    else if isContext && contextSymbolIndex < input.contextParameterSymbolCount then NameSource.context
    else if hasValueIndex && valueIndex < input.valueParameterSymbolCount then NameSource.value
    else NameSource.none
  let nameIndex := match nameSource with
    | .context => contextSymbolIndex
    | .value => valueIndex
    | .none | .setter => 0
  let isOptional := hasValueIndex && (input.optionalFlags[valueIndex]?.getD false)
  let isVararg := hasValueIndex && (input.varargFlags[valueIndex]?.getD false)
  let kind := if isReceiver then receiverKind input index else if isContext then 3 else 2
  { nameSource, nameIndex, valueParameterIndex := if hasValueIndex then some valueIndex else none,
    isOptional, isVararg, kind }

def plan (input : Input) : Array Parameter :=
  (List.range input.parameterCount).toArray.map (parameterPlan input)

theorem context_symbol_index_uses_bound_prefix (input : Input) (index : Nat)
    (hreceiver : index ≥ input.receiverCount)
    (hcontext : index - input.receiverCount < input.contextParameterCount)
    (hvalid : input.contextParameterCount ≤ input.contextParameterSymbolCount)
    (hsetter : input.isSetter = false) :
    (parameterPlan input index).nameIndex =
      input.contextParameterSymbolCount - input.contextParameterCount + (index - input.receiverCount) := by
  have hsymbolIndex : input.contextParameterSymbolCount - input.contextParameterCount +
      (index - input.receiverCount) < input.contextParameterSymbolCount := by omega
  simp [parameterPlan, hreceiver, hcontext, hsetter, hsymbolIndex]

theorem setter_uses_its_final_name_source (input : Input) (index : Nat) (hsetter : input.isSetter = true)
    (hindex : index + 1 = input.parameterCount) :
    (parameterPlan input index).nameSource = NameSource.setter := by
  simp [parameterPlan, hsetter, hindex]

theorem receiver_context_kind_precedes_extension_property (input : Input)
    (hinfo : input.hasReceiverTargetInfo = true)
    (hcontext : input.receiverMatchesContext = true)
    (hsingle : input.receiverCount ≤ 1) :
    receiverKind input 0 = 3 := by
  simp [receiverKind, hinfo, hcontext, hsingle]

theorem receiver_owner_kind_is_instance (input : Input)
    (hinfo : input.hasReceiverTargetInfo = true)
    (hcontext : input.receiverMatchesContext = false)
    (hextension : input.isExtensionPropertyReceiver = false)
    (howner : input.receiverOwnerIsClassLike = true) :
    receiverKind input 0 = 0 := by
  simp [receiverKind, hinfo, hcontext, hextension, howner]

theorem member_extension_dispatch_receiver_is_instance (input : Input)
    (hmulti : input.receiverCount > 1) :
    receiverKind input 0 = 0 := by
  simp [receiverKind, hmulti]

theorem member_extension_receiver_is_extension (input : Input)
    (hmulti : input.receiverCount > 1) :
    receiverKind input 1 = 1 := by
  simp [receiverKind, hmulti]

end ParserProofs.CallableReflectionParameterPlan
end

end
