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
