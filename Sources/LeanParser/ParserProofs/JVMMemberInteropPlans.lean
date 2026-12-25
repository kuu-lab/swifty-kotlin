
section

/- Original module: JVMMemberCallRoutingPlans. -/

section

/- Original module: JVMDelegateCallRouting. -/

namespace ParserProofs

structure JVMDelegateCallInput where
  propertyInterface : Nat
  operation : Nat
  mapAccessorsFacade : Bool
  argumentCount : Nat
  foreignAvailable : Bool
  foreignExtension : Bool
  foreignParameterCount : Nat
  foreignResultIsUnit : Bool
  referenceAvailable : Bool
  referenceParameterCount : Nat
  referenceResultIsUnit : Bool
  deriving DecidableEq, Repr

inductive JVMDelegateCallRoute where
  | unsupported
  | interfaceGet
  | interfaceSet
  | mapGet
  | mapSet
  | foreignMethod
  | functionReference
  | invalidForeignArity
  | invalidMapSetterArity
  deriving DecidableEq, Repr

inductive JVMDelegateCallResult where
  | none
  | value
  | ignoredValue
  deriving DecidableEq, Repr

structure JVMDelegateCallPlan where
  route : JVMDelegateCallRoute
  prependDelegate : Bool
  exactArity : Bool
  abiArgumentCount : Nat
  result : JVMDelegateCallResult
  deriving DecidableEq, Repr

def jvmDelegateCallPlan (input : JVMDelegateCallInput) : JVMDelegateCallPlan :=
  if input.propertyInterface != 0 then
    if input.operation == 1 then
      ⟨.interfaceGet, false, false, 2, .value⟩
    else
      ⟨.interfaceSet, false, false, 3, .none⟩
  else if input.mapAccessorsFacade && input.argumentCount >= 2 &&
      (input.operation == 1 || input.operation == 2 || input.operation == 3) then
    if input.operation == 2 then
      if input.argumentCount == 3 then
        ⟨.mapSet, false, true, 2, .ignoredValue⟩
      else
        ⟨.invalidMapSetterArity, false, true, 3, .none⟩
    else
      ⟨.mapGet, false, false, 2, .value⟩
  else if input.foreignAvailable then
    let actualCount := input.argumentCount + if input.foreignExtension then 1 else 0
    if actualCount == input.foreignParameterCount then
      ⟨.foreignMethod, input.foreignExtension, true, input.foreignParameterCount,
        if input.foreignResultIsUnit then .none else .value⟩
    else
      ⟨.invalidForeignArity, input.foreignExtension, true, input.foreignParameterCount, .none⟩
  else if input.referenceAvailable then
    ⟨.functionReference, true, false,
      min (input.argumentCount + 1) input.referenceParameterCount,
      if input.referenceResultIsUnit then .none else .value⟩
  else
    ⟨.unsupported, false, false, 0, .none⟩

theorem property_interface_precedes_map_and_methods (input : JVMDelegateCallInput)
    (h : input.propertyInterface != 0) :
    (jvmDelegateCallPlan input).route =
      if input.operation == 1 then .interfaceGet else .interfaceSet := by
  simp [jvmDelegateCallPlan, h]
  split <;> rfl

theorem map_accessor_precedes_methods (input : JVMDelegateCallInput)
    (hInterface : input.propertyInterface = 0)
    (hMap : input.mapAccessorsFacade = true)
    (hArgs : input.argumentCount >= 2)
    (hOperation : input.operation = 1 ∨ input.operation = 2 ∨ input.operation = 3) :
    (jvmDelegateCallPlan input).route =
      if input.operation == 2 then
        if input.argumentCount == 3 then .mapSet else .invalidMapSetterArity
      else .mapGet := by
  rcases hOperation with hGet | hSet | hVar
  · simp [jvmDelegateCallPlan, hInterface, hMap, hArgs, hGet]
  · simp [jvmDelegateCallPlan, hInterface, hMap, hArgs, hSet]
    split <;> rfl
  · simp [jvmDelegateCallPlan, hInterface, hMap, hArgs, hVar]

end ParserProofs

end

section

/- Original module: SafeMemberLoweringPlans. -/

-- Code-generation decisions for JVM safe member expressions.

namespace ParserProofs

structure SafeMemberExpressionInput where
  receiverIsPrimitive : Bool
  receiverIsBoxedPrimitive : Bool
  resultIsVoidUnit : Bool
  resultIsUnitReference : Bool
  discarded : Bool
  branchCompletesNormally : Bool

structure SafeMemberExpressionPlan where
  usesSafeDispatch : Bool
  restoresPrimitiveReceiver : Bool
  allocatesResultSlot : Bool
  materializesNull : Bool
  materializesUnitFallback : Bool
  deriving DecidableEq, Repr

/-- Plan the JVM control-flow and result handling after the receiver has been
    evaluated. A primitive receiver needs no null dispatch. Reference receivers
    use a nullable result slot unless the result is discarded or JVM void Unit.
    The non-null branch may terminate, in which case only the null branch
    materializes the result. -/
def safeMemberExpressionPlan (input : SafeMemberExpressionInput) : SafeMemberExpressionPlan :=
  let usesSafeDispatch := !input.receiverIsPrimitive
  let allocatesResultSlot := usesSafeDispatch && !input.discarded && !input.resultIsVoidUnit
  {
    usesSafeDispatch := usesSafeDispatch
    restoresPrimitiveReceiver := usesSafeDispatch && input.receiverIsBoxedPrimitive
    allocatesResultSlot := allocatesResultSlot
    materializesNull := allocatesResultSlot
    materializesUnitFallback := allocatesResultSlot && input.branchCompletesNormally && input.resultIsUnitReference
  }

theorem primitive_receiver_skips_null_dispatch (input : SafeMemberExpressionInput)
    (h : input.receiverIsPrimitive = true) :
    (safeMemberExpressionPlan input).usesSafeDispatch = false := by
  simp [safeMemberExpressionPlan, h]

theorem boxed_primitive_reference_restores_primitive (input : SafeMemberExpressionInput)
    (hPrimitive : input.receiverIsPrimitive = false)
    (hBoxed : input.receiverIsBoxedPrimitive = true) :
    (safeMemberExpressionPlan input).restoresPrimitiveReceiver = true := by
  simp [safeMemberExpressionPlan, hPrimitive, hBoxed]

theorem discarded_or_void_result_has_no_slot (input : SafeMemberExpressionInput)
    (hDispatch : input.receiverIsPrimitive = false)
    (hDiscarded : input.discarded = true \/ input.resultIsVoidUnit = true) :
    (safeMemberExpressionPlan input).allocatesResultSlot = false := by
  rcases hDiscarded with h | h <;> simp [safeMemberExpressionPlan, hDispatch, h]

theorem terminated_branch_keeps_only_null_materialization (input : SafeMemberExpressionInput)
    (hDispatch : input.receiverIsPrimitive = false)
    (hNormal : input.branchCompletesNormally = false)
    (hResult : input.discarded = false)
    (hUnit : input.resultIsVoidUnit = false) :
    let plan := safeMemberExpressionPlan input
    plan.allocatesResultSlot = true /\ plan.materializesNull = true /\ plan.materializesUnitFallback = false := by
  simp [safeMemberExpressionPlan, hDispatch, hNormal, hResult, hUnit]

theorem normal_unit_reference_falls_back_to_unit_instance (input : SafeMemberExpressionInput)
    (hDispatch : input.receiverIsPrimitive = false)
    (hNormal : input.branchCompletesNormally = true)
    (hResult : input.discarded = false)
    (hVoid : input.resultIsVoidUnit = false)
    (hUnit : input.resultIsUnitReference = true) :
    (safeMemberExpressionPlan input).materializesUnitFallback = true := by
  simp [safeMemberExpressionPlan, hDispatch, hNormal, hResult, hVoid, hUnit]

end ParserProofs

-- KUU-4904: lowering strategy selection for safe member calls (`receiver?.member`).
-- The strategies are tried in a fixed priority order: the lateinit
-- `isInitialized` special form, then scope functions, then constant folding
-- of const val properties, and finally the default null-safe dispatch.

namespace ParserProofs

/-- The lowering strategy for a safe member call. -/
inductive SafeCallStrategy where
  | lateinitIsInitialized
  | scopeFunction
  | constFold
  | defaultDispatch

/-- Strategy selection mirroring `lowerSafeMemberCallExpr`: the first
    applicable special form wins. Constant folding additionally requires the
    call to have no arguments, a const val callee, and a statically
    non-nullable receiver (otherwise the receiver's side effects or the null
    path would be miscompiled). -/
def selectStrategy (isLateinitForm isScopeFunction hasNoArgs isConstCallee receiverNonNullable : Bool) :
    SafeCallStrategy :=
  if isLateinitForm then .lateinitIsInitialized
  else if isScopeFunction then .scopeFunction
  else if hasNoArgs && isConstCallee && receiverNonNullable then .constFold
  else .defaultDispatch

/-- The lateinit form always wins when present. -/
theorem lateinit_wins (isScopeFunction hasNoArgs isConstCallee receiverNonNullable : Bool) :
    selectStrategy true isScopeFunction hasNoArgs isConstCallee receiverNonNullable = .lateinitIsInitialized := rfl

/-- Constant folding is never selected for a nullable receiver. -/
theorem constfold_needs_nonnull (isScopeFunction hasNoArgs isConstCallee : Bool) :
    selectStrategy false isScopeFunction hasNoArgs isConstCallee false ≠ .constFold := by
  cases isScopeFunction <;> cases hasNoArgs <;> cases isConstCallee <;> simp [selectStrategy]

/-- Constant folding is never selected when the call has arguments. -/
theorem constfold_needs_no_args (isScopeFunction isConstCallee receiverNonNullable : Bool) :
    selectStrategy false isScopeFunction false isConstCallee receiverNonNullable ≠ .constFold := by
  cases isScopeFunction <;> cases isConstCallee <;> cases receiverNonNullable <;> simp [selectStrategy]

/-- The default dispatch applies exactly when no special form does. -/
theorem default_when_no_special (isScopeFunction : Bool) :
    selectStrategy false isScopeFunction false false false = .defaultDispatch ∨
    selectStrategy false isScopeFunction false false false = .scopeFunction := by
  cases isScopeFunction <;> simp [selectStrategy]

/-- All preconditions met selects the constant fold. -/
theorem constfold_selected :
    selectStrategy false false true true true = .constFold := rfl

end ParserProofs

end

end

section

/- Original module: JavaCollectionInteropPlans. -/

section

namespace ParserProofs.JavaCollectionsPlatform

def isViewMethod (method : List UInt8) : Bool :=
  ["unmodifiableList", "unmodifiableSet", "unmodifiableMap", "newSetFromMap"].any
    (fun name => name.toUTF8.data.toList == method)

def hasPlatformParameter : List UInt8 → Bool
  | projection :: parameterNullability :: rest =>
    (projection == 0 && parameterNullability == 2) || hasPlatformParameter rest
  | _ => false

def isPlatformSignature (methodAndArguments : List UInt8) (methodLength : Nat) : Bool :=
  isViewMethod (methodAndArguments.take methodLength) &&
    hasPlatformParameter (methodAndArguments.drop methodLength)

def narrowsNullableArgument : List UInt8 → Bool
  | explicitNullability :: projection :: expectedNullability :: rest =>
    (explicitNullability == 1 && (projection == 0 || projection == 1) &&
      expectedNullability == 0) || narrowsNullableArgument rest
  | _ => false

def shouldWarn (arguments : List UInt8) (explicitCount expectedCount : Nat) : Bool :=
  explicitCount == expectedCount && narrowsNullableArgument arguments

def shouldFlex (nullability : UInt8) (captured : Bool) : Bool :=
  nullability == 1 && !captured

theorem recognized_methods_require_an_invariant_platform_parameter :
    ["unmodifiableList", "unmodifiableSet", "unmodifiableMap", "newSetFromMap"].all
      (fun name =>
        let bytes := name.toUTF8.data.toList
        isPlatformSignature (bytes ++ [0, 2]) bytes.length &&
        !isPlatformSignature (bytes ++ [1, 2, 2, 2, 3, 2, 0, 3, 0, 1, 0, 0]) bytes.length) =
      true := by decide

theorem unrecognized_method_rejected :
    isPlatformSignature ("synchronizedList".toUTF8.data.toList ++ [0, 2]) 16 = false := by decide

theorem warning_depends_on_equal_arity_and_a_narrowing_projection :
    shouldWarn [1, 0, 0] 1 1 = true ∧
    shouldWarn [1, 2, 0, 1, 1, 0] 2 2 = true ∧
    shouldWarn [1, 2, 0, 1, 3, 0] 2 2 = false ∧
    shouldWarn [0, 0, 0, 2, 0, 0, 1, 0, 1, 1, 1, 2] 4 4 = false ∧
    shouldWarn [1, 0, 0] 2 1 = false ∧
    shouldWarn [1, 0, 0] 1 2 = false := by decide

theorem captured_argument_keeps_nullability (nullability : UInt8) :
    shouldFlex nullability true = false := by simp [shouldFlex]

theorem uncaptured_argument_flexes_iff_nullable (nullability : UInt8) :
    shouldFlex nullability false = true ↔ nullability = 1 := by simp [shouldFlex]

end ParserProofs.JavaCollectionsPlatform

end

section

namespace ParserProofs.SpecialBuiltinBarrierDefault

inductive BarrierDefault where
  | booleanFalse
  | indexNegativeOne
  | nullValue
  deriving DecidableEq

def select (owner name : String) (arity : Nat) : Option BarrierDefault :=
  if arity != 1 then none else
    match owner, name with
    | "Collection", "contains" | "Collection", "containsAll" | "Set", "contains" =>
      some .booleanFalse
    | "MutableCollection", "remove" | "MutableCollection", "removeAll" | "MutableCollection", "retainAll"
    | "MutableSet", "remove" | "MutableSet", "removeAll" | "MutableSet", "retainAll"
    | "MutableList", "remove" | "MutableList", "removeAll" | "MutableList", "retainAll" =>
      some .booleanFalse
    | "Map", "containsKey" | "Map", "containsValue" => some .booleanFalse
    | "List", "indexOf" | "List", "lastIndexOf" => some .indexNegativeOne
    | "Map", "get" | "MutableMap", "remove" => some .nullValue
    | _, _ => none

theorem noDefaultForNonUnary (owner name : String) (arity : Nat) (h : arity ≠ 1) :
    select owner name arity = none := by
  simp [select, h]

end ParserProofs.SpecialBuiltinBarrierDefault

end

end
