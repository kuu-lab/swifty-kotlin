set_option warningAsError true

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

def signatureReceiverTypeName (facts : FunctionReferenceFacts) : Option String :=
  match facts.signature with
  | some signature => signature.receiverTypeName
  | none => none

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
  native_decide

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
  native_decide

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
  native_decide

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
  native_decide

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
  native_decide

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
  native_decide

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
  native_decide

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
  native_decide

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
  native_decide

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
  native_decide

end ParserProofs.CallableReferenceDescription
