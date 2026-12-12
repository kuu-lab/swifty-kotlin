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
