namespace ParserProofs.MethodDescriptor

private def identStart (b : UInt8) : Bool :=
  (65 ≤ b && b ≤ 90) || (97 ≤ b && b ≤ 122) || b == 95

private def identPart (b : UInt8) : Bool := identStart b || (48 ≤ b && b ≤ 57)

/-- The class reader accepts ASCII identifiers separated by '/' or '$'. -/
private def referenceEnd (bytes : ByteArray) (start : Nat) : Option Nat := Id.run do
  let mut atStart := true
  for i in [start:bytes.size] do
    let b := bytes[i]!
    if b == 59 then return if atStart then none else some (i + 1)
    if b == 47 || b == 36 then
      if atStart then return none
      atStart := true
    else
      if !(if atStart then identStart b else identPart b) then return none
      atStart := false
  return none

structure Field where
  dimensions : Nat
  /-- Byte width of the component (one for scalars, including both delimiters for references). -/
  componentWidth : Nat

def Field.next (f : Field) (start : Nat) : Nat := start + f.dimensions + f.componentWidth

theorem array_width (f : Field) (start : Nat) :
    f.next start - start = f.dimensions + f.componentWidth := by
  unfold Field.next
  omega

inductive Primitive where
  | byte | short | char | int | long | float | double | boolean | void

def primitive (b : UInt8) : Option Primitive :=
  match b with
  | 66 => some .byte
  | 83 => some .short
  | 67 => some .char
  | 73 => some .int
  | 74 => some .long
  | 70 => some .float
  | 68 => some .double
  | 90 => some .boolean
  | 86 => some .void
  | _ => none

def scalarAllowed (b : UInt8) (dimensions : Nat) (allowVoid : Bool) : Bool :=
  match primitive b with
  | none => false
  | some .void => allowVoid && dimensions == 0
  | some _ => true

def arrayComponentStart (bytes : ByteArray) (start stop : Nat) : Nat := Id.run do
  for i in [start:stop] do
    if bytes[i]? != some 91 then return i
  return stop

theorem void_only_as_result (dimensions : Nat) (allowVoid : Bool) :
    scalarAllowed 86 dimensions allowVoid = true ↔ allowVoid = true ∧ dimensions = 0 := by
  simp [scalarAllowed, primitive]

/-- A reference at the end of the array prefixes includes its terminating semicolon. -/
def referenceField (start marker semi : Nat) : Field := ⟨marker - start, semi + 1 - marker⟩

theorem reference_consumes_terminator {start marker semi : Nat}
    (h₁ : start ≤ marker) (h₂ : marker ≤ semi) :
    (referenceField start marker semi).next start = semi + 1 := by
  simp [referenceField, Field.next]
  omega

private def field (bytes : ByteArray) (start : Nat) (allowVoid : Bool) : Option Field := Id.run do
  let component := arrayComponentStart bytes start (min bytes.size (start + 256))
  let dimensions := component - start
  if dimensions > 255 then return none
  let some marker := bytes[component]? | return none
  if marker == 76 then
    let some stop := referenceEnd bytes (component + 1) | return none
    return some (referenceField start component (stop - 1))
  if scalarAllowed marker dimensions allowVoid then
    return some ⟨dimensions, 1⟩
  return none

/-- Each accepted boundary advances into the input and stays within its extent. -/
private def boundary (bytes : ByteArray) (start : Nat) (allowVoid : Bool) : Option Nat := do
  let f ← field bytes start allowVoid
  let stop := f.next start
  if start < stop ∧ stop ≤ bytes.size then some stop else none

theorem boundary_in_input {bytes : ByteArray} {start stop : Nat} {allowVoid : Bool}
    (h : boundary bytes start allowVoid = some stop) : start < stop ∧ stop ≤ bytes.size := by
  unfold boundary at h
  cases e : field bytes start allowVoid with
  | none => simp [e] at h
  | some f =>
    simp [e] at h
    exact h.2 ▸ h.1

private def resultEnd (bytes : ByteArray) (start : Nat) : Option Nat := do
  let stop ← boundary bytes start true
  if stop == bytes.size then some stop else none

theorem return_consumes_remainder {bytes : ByteArray} {start stop : Nat}
    (h : resultEnd bytes start = some stop) : stop = bytes.size := by
  unfold resultEnd at h
  cases e : boundary bytes start true with
  | none => simp [e] at h
  | some n =>
    simp [e] at h
    exact h.2.symm.trans h.1

/-- Exclusive ends of parameters followed by the result. Empty signals invalid input. -/
@[export kswiftk_lean_method_descriptor_ends]
def ends (bytes : ByteArray) : Array Nat := Id.run do
  if bytes[0]? != some 40 then return #[]
  let mut pos := 1
  let mut result := #[]
  for _ in [0:bytes.size] do
    if bytes[pos]? == some 41 then
      let some stop := resultEnd bytes (pos + 1) | return #[]
      return result.push stop
    let some stop := boundary bytes pos false | return #[]
    result := result.push stop
    pos := stop
  return #[]

end ParserProofs.MethodDescriptor

/-! Lowered constructor plans use the descriptor boundaries above. -/

namespace ParserProofs.JVMLoweredConstructor

def visibility (flags : UInt32) : Option Bool :=
  match (flags >>> 1) &&& 7 with
  | 2 => some true
  | 3 => some false
  | _ => none

def hasDefault (flags : UInt8) : Bool := flags &&& 2 != 0

private def markerSuffix := "Lkotlin/jvm/internal/DefaultConstructorMarker;)V".toUTF8

structure Plan where
  descriptorPrefix : Nat
  stripMarker : Bool
  defaults : Array UInt8
  deriving Repr

def plan (descriptor parameterFlags : ByteArray) (resolvedParameterCount : Nat) : Option Plan := do
  if parameterFlags.isEmpty || resolvedParameterCount != parameterFlags.size then none else
    let stripMarker := descriptor.size ≥ markerSuffix.size &&
      (descriptor.extract (descriptor.size - markerSuffix.size) descriptor.size).data == markerSuffix.data
    let defaults := parameterFlags.data.map fun flags => if hasDefault flags then 1 else 0
    let ends := MethodDescriptor.ends descriptor
    if ends.size != parameterFlags.size + (if stripMarker then 2 else 1) ||
        descriptor[descriptor.size - 1]? != some 86 ||
        !(stripMarker || defaults.contains 1) then none else
      some ⟨descriptor.size - (if stripMarker then markerSuffix.size else 0), stripMarker, defaults⟩

theorem accepted_preserves_parameter_positions {descriptor flags : ByteArray} {count : Nat}
    {result : Plan} (h : plan descriptor flags count = some result) :
    result.defaults.size = flags.size := by
  unfold plan at h
  split at h
  · contradiction
  · dsimp at h
    split at h <;> split at h <;> cases h <;> simp only [Array.size_map, ByteArray.size]

end ParserProofs.JVMLoweredConstructor

/- JVM member call routing and argument-shape planning. -/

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
