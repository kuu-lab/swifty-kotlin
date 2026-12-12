namespace ParserProofs.PropertyStubCreatePlan

inductive StubKind where
  | localStub
  | realWrapper
  | cachedTypedStub
deriving DecidableEq, Repr

inductive Shape where
  | property0
  | mutableProperty0
  | property1
  | mutableProperty1
  | property2
  | mutableProperty2
deriving DecidableEq, Repr

def Shape.arity : Shape → Nat
  | .property0 | .mutableProperty0 => 0
  | .property1 | .mutableProperty1 => 1
  | .property2 | .mutableProperty2 => 2

def Shape.isMutable : Shape → Bool
  | .mutableProperty0 | .mutableProperty1 | .mutableProperty2 => true
  | .property0 | .property1 | .property2 => false

structure Input where
  isLocal : Bool
  ownerKind : UInt8
  hasExtensionReceiver : Bool
  isMutable : Bool
  wrapperAvailable : Bool
  hasDelegateValue : Bool
deriving Repr

structure Decision where
  kind : StubKind
  shape : Shape
  hasOwnerReceiver : Bool
  hasExtensionReceiver : Bool
  attachDescription : Bool
  attachDelegateHandle : Bool
deriving DecidableEq, Repr

def isNominalOwnerKind (ownerKind : UInt8) : Bool :=
  ownerKind == 1 || ownerKind == 2 || ownerKind == 3 || ownerKind == 4 || ownerKind == 5

def selectShape (isLocal hasOwnerReceiver hasExtensionReceiver isMutable : Bool) : Shape :=
  if isLocal then
    if isMutable then .mutableProperty0 else .property0
  else if hasOwnerReceiver && hasExtensionReceiver then
    if isMutable then .mutableProperty2 else .property2
  else if hasOwnerReceiver || hasExtensionReceiver then
    if isMutable then .mutableProperty1 else .property1
  else if isMutable then .mutableProperty0 else .property0

def decide (input : Input) : Decision :=
  let hasOwnerReceiver := isNominalOwnerKind input.ownerKind
  let shape := selectShape input.isLocal hasOwnerReceiver input.hasExtensionReceiver input.isMutable
  let kind :=
    if input.isLocal then .localStub
    else if input.wrapperAvailable then .realWrapper
    else .cachedTypedStub
  {
    kind := kind
    shape := shape
    hasOwnerReceiver := hasOwnerReceiver
    hasExtensionReceiver := input.hasExtensionReceiver
    attachDescription := !input.isLocal
    attachDelegateHandle := !input.isLocal && !input.wrapperAvailable && input.hasDelegateValue
  }

def StubKind.code : StubKind → Nat
  | .localStub => 0
  | .realWrapper => 1
  | .cachedTypedStub => 2

def Shape.code : Shape → Nat
  | .property0 => 0
  | .mutableProperty0 => 1
  | .property1 => 2
  | .mutableProperty1 => 3
  | .property2 => 4
  | .mutableProperty2 => 5

def boolCode (value : Bool) : Nat := if value then 1 else 0

def encode (decision : Decision) : UInt16 :=
  UInt16.ofNat (
    StubKind.code decision.kind +
    4 * Shape.code decision.shape +
    32 * boolCode decision.hasOwnerReceiver +
    64 * boolCode decision.hasExtensionReceiver +
    128 * boolCode decision.attachDescription +
    256 * boolCode decision.attachDelegateHandle
  )

theorem local_precedes_wrapper (ownerKind : UInt8) (hasExtensionReceiver isMutable hasDelegateValue : Bool) :
    (decide {
      isLocal := true
      ownerKind := ownerKind
      hasExtensionReceiver := hasExtensionReceiver
      isMutable := isMutable
      wrapperAvailable := true
      hasDelegateValue := hasDelegateValue
    }).kind = .localStub := by
  simp [decide]

theorem wrapper_precedes_cached (ownerKind : UInt8) (hasExtensionReceiver isMutable hasDelegateValue : Bool) :
    (decide {
      isLocal := false
      ownerKind := ownerKind
      hasExtensionReceiver := hasExtensionReceiver
      isMutable := isMutable
      wrapperAvailable := true
      hasDelegateValue := hasDelegateValue
    }).kind = .realWrapper := by
  simp [decide]

theorem missing_wrapper_uses_cached_stub (ownerKind : UInt8) (hasExtensionReceiver isMutable hasDelegateValue : Bool) :
    (decide {
      isLocal := false
      ownerKind := ownerKind
      hasExtensionReceiver := hasExtensionReceiver
      isMutable := isMutable
      wrapperAvailable := false
      hasDelegateValue := hasDelegateValue
    }).kind = .cachedTypedStub := by
  simp [decide]

theorem member_extension_has_two_receivers (isMutable wrapperAvailable hasDelegateValue : Bool) :
    (decide {
      isLocal := false
      ownerKind := 1
      hasExtensionReceiver := true
      isMutable := isMutable
      wrapperAvailable := wrapperAvailable
      hasDelegateValue := hasDelegateValue
    }).shape.arity = 2 := by
  cases isMutable <;> simp [decide, selectShape, isNominalOwnerKind, Shape.arity]

theorem description_is_nonlocal (input : Input) :
    (decide input).attachDescription = !input.isLocal := by
  simp [decide]

theorem delegate_handle_requires_cached_value (input : Input) :
    (decide input).attachDelegateHandle =
      (!input.isLocal && !input.wrapperAvailable && input.hasDelegateValue) := by
  simp [decide]

end ParserProofs.PropertyStubCreatePlan
