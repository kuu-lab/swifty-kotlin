set_option warningAsError true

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
  native_decide

theorem branch_order_is_preserved :
    plans true 2 2 [
      ⟨false, true, true, [.functionReference 21]⟩,
      ⟨false, true, true, [.block 30, .functionReference 31]⟩
    ] = [⟨0, 21, []⟩, ⟨1, 31, [30]⟩] := by
  native_decide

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
  native_decide

theorem non_function_result_and_mismatched_branch_lists_are_rejected :
    plans false 1 1 [⟨false, true, true, [.functionReference 1]⟩] = [] ∧
    plans true 1 2 [⟨false, true, true, [.functionReference 1]⟩] = [] := by
  native_decide

end ParserProofs.CallableReferenceBranchAdaptation
