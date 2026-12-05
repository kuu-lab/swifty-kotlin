set_option warningAsError true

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
  simp [parameterPlan, hreceiver, hcontext, hvalid, hsetter, hsymbolIndex]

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
