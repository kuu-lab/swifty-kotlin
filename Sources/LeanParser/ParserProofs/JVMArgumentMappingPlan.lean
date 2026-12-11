import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.JVMArgumentMappingPlan

def actionValue : Nat := 0
def actionVararg : Nat := 1
def actionContext : Nat := 2
def actionInvalidContext : Nat := 3
def actionInvalidValue : Nat := 4

structure ArgumentInput where
  hasContextMapping : Bool
  contextIndex : Nat
  hasParameterMapping : Bool
  parameterIndex : Nat
  hasLabelParameter : Bool
  labelParameterIndex : Nat
  deriving Repr, DecidableEq

structure Configuration where
  contextParameterCount : Nat
  valueParameterCount : Nat
  hasVararg : Bool
  varargIndex : Nat
  deriving Repr, DecidableEq

structure Decision where
  action : Nat
  index : Nat
  deriving Repr, DecidableEq

structure State where
  positionalCursor : Nat
  suppliedParameters : Std.HashSet Nat
  suppliedContexts : Std.HashSet Nat

def initialState : State := { positionalCursor := 0, suppliedParameters := {}, suppliedContexts := {} }

def select (configuration : Configuration) (argument : ArgumentInput) (state : State) : Decision × State :=
  if argument.hasContextMapping then
    if argument.contextIndex >= configuration.contextParameterCount
        || state.suppliedContexts.contains argument.contextIndex then
      ({ action := actionInvalidContext, index := argument.contextIndex }, state)
    else
      ({ action := actionContext, index := argument.contextIndex },
        { state with suppliedContexts := state.suppliedContexts.insert argument.contextIndex })
  else
    let usesPositional :=
      !argument.hasParameterMapping && !argument.hasLabelParameter
        && !(configuration.hasVararg && state.positionalCursor >= configuration.varargIndex)
    let index :=
      if argument.hasParameterMapping then argument.parameterIndex
      else if argument.hasLabelParameter then argument.labelParameterIndex
      else if configuration.hasVararg && state.positionalCursor >= configuration.varargIndex then
        configuration.varargIndex
      else state.positionalCursor
    let selectedState :=
      if usesPositional then { state with positionalCursor := state.positionalCursor + 1 } else state
    let isVararg := configuration.hasVararg && index == configuration.varargIndex
    if index >= configuration.valueParameterCount then
      ({ action := actionInvalidValue, index }, selectedState)
    else if !isVararg && state.suppliedParameters.contains index then
      ({ action := actionInvalidValue, index }, selectedState)
    else if isVararg then
      ({ action := actionVararg, index }, selectedState)
    else
      ({ action := actionValue, index },
        { selectedState with
          positionalCursor := max selectedState.positionalCursor (index + 1)
          suppliedParameters := selectedState.suppliedParameters.insert index })

def selectLoop (configuration : Configuration) : List ArgumentInput → State → List Decision
  | [], _ => []
  | argument :: rest, state =>
      let (decision, nextState) := select configuration argument state
      decision :: selectLoop configuration rest nextState

private def selectLoopRev (configuration : Configuration) :
    List ArgumentInput → State → List Decision → List Decision
  | [], _, acc => acc.reverse
  | argument :: rest, state, acc =>
      let (decision, nextState) := select configuration argument state
      selectLoopRev configuration rest nextState (decision :: acc)

private theorem selectLoopRev_eq (configuration : Configuration) :
    ∀ (arguments : List ArgumentInput) (state : State) (acc : List Decision),
      selectLoopRev configuration arguments state acc =
        acc.reverse ++ selectLoop configuration arguments state := by
  intro arguments
  induction arguments with
  | nil =>
    intro state acc
    simp [selectLoopRev, selectLoop]
  | cons argument rest ih =>
    intro state acc
    simp only [selectLoopRev, selectLoop]
    rw [ih (Prod.snd (select configuration argument state)) (Prod.fst (select configuration argument state) :: acc)]
    simp [List.reverse_cons, List.append_assoc]

private def selectLoopTR (configuration : Configuration) (arguments : List ArgumentInput) (state : State) :
    List Decision :=
  selectLoopRev configuration arguments state []

@[csimp] private theorem selectLoop_eq_selectLoopTR : @selectLoop = @selectLoopTR := by
  funext configuration arguments state
  rw [selectLoopTR, selectLoopRev_eq]
  simp

def plan (configuration : Configuration) (arguments : List ArgumentInput) : List Decision :=
  selectLoop configuration arguments initialState

def contextFact (index : Nat) : ArgumentInput :=
  { hasContextMapping := true, contextIndex := index,
    hasParameterMapping := false, parameterIndex := 0,
    hasLabelParameter := false, labelParameterIndex := 0 }

def explicitFact (index : Nat) (labelIndex : Nat) : ArgumentInput :=
  { hasContextMapping := false, contextIndex := 0,
    hasParameterMapping := true, parameterIndex := index,
    hasLabelParameter := true, labelParameterIndex := labelIndex }

def labelFact (index : Nat) : ArgumentInput :=
  { hasContextMapping := false, contextIndex := 0,
    hasParameterMapping := false, parameterIndex := 0,
    hasLabelParameter := true, labelParameterIndex := index }

def positionalFact : ArgumentInput :=
  { hasContextMapping := false, contextIndex := 0,
    hasParameterMapping := false, parameterIndex := 0,
    hasLabelParameter := false, labelParameterIndex := 0 }

def ordinaryConfiguration : Configuration :=
  { contextParameterCount := 0, valueParameterCount := 4, hasVararg := false, varargIndex := 0 }

theorem explicit_mapping_then_label_then_next_positional_instance :
    plan ordinaryConfiguration [explicitFact 2 1, labelFact 0, positionalFact]
      = [{ action := actionValue, index := 2 }, { action := actionValue, index := 0 },
        { action := actionValue, index := 3 }] := by
  native_decide

def contextConfiguration : Configuration :=
  { contextParameterCount := 1, valueParameterCount := 2, hasVararg := false, varargIndex := 0 }

theorem context_mapping_precedes_value_mapping_without_advancing_positional_cursor_instance :
    plan contextConfiguration [contextFact 0, positionalFact]
      = [{ action := actionContext, index := 0 }, { action := actionValue, index := 0 }] := by
  native_decide

def varargConfiguration : Configuration :=
  { contextParameterCount := 0, valueParameterCount := 4, hasVararg := true, varargIndex := 1 }

theorem positional_cursor_and_vararg_collect_following_values_instance :
    plan varargConfiguration [positionalFact, positionalFact, explicitFact 3 0, positionalFact]
      = [{ action := actionValue, index := 0 }, { action := actionVararg, index := 1 },
        { action := actionValue, index := 3 }, { action := actionVararg, index := 1 }] := by
  native_decide

theorem duplicate_and_out_of_range_value_mappings_are_diagnosed_instance :
    plan ordinaryConfiguration [explicitFact 2 0, labelFact 2, explicitFact 4 0]
      = [{ action := actionValue, index := 2 }, { action := actionInvalidValue, index := 2 },
        { action := actionInvalidValue, index := 4 }] := by
  native_decide

theorem duplicate_and_out_of_range_context_mappings_are_diagnosed_instance :
    plan contextConfiguration [contextFact 0, contextFact 0, contextFact 1]
      = [{ action := actionContext, index := 0 }, { action := actionInvalidContext, index := 0 },
        { action := actionInvalidContext, index := 1 }] := by
  native_decide

theorem out_of_range_positional_mappings_advance_the_cursor_instance :
    plan { ordinaryConfiguration with valueParameterCount := 1 } [positionalFact, positionalFact]
      = [{ action := actionValue, index := 0 }, { action := actionInvalidValue, index := 1 }] := by
  native_decide

end ParserProofs.JVMArgumentMappingPlan
