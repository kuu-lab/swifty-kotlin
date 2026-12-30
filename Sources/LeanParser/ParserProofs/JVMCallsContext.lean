import Std.Data.HashSet.Lemmas
import ParserProofs.NativeLinker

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

theorem context_mapping_precedes_value_mapping_without_advancing_positional_cursor
    (configuration : Configuration) (argument : ArgumentInput) (state : State)
    (hCtx : argument.hasContextMapping = true)
    (hInRange : argument.contextIndex < configuration.contextParameterCount)
    (hFresh : state.suppliedContexts.contains argument.contextIndex = false) :
    (select configuration argument state).1 = { action := actionContext, index := argument.contextIndex } ∧
      (select configuration argument state).2.positionalCursor = state.positionalCursor := by
  have hNotGe : ¬ (argument.contextIndex ≥ configuration.contextParameterCount) := Nat.not_le.mpr hInRange
  simp [select, hCtx, hNotGe, hFresh]

theorem duplicate_and_out_of_range_context_mappings_are_diagnosed
    (configuration : Configuration) (argument : ArgumentInput) (state : State)
    (hCtx : argument.hasContextMapping = true)
    (hBad : configuration.contextParameterCount ≤ argument.contextIndex ∨
      state.suppliedContexts.contains argument.contextIndex = true) :
    (select configuration argument state).1 = { action := actionInvalidContext, index := argument.contextIndex } ∧
      (select configuration argument state).2 = state := by
  rcases hBad with h | h <;> simp [select, hCtx, h]

theorem explicit_parameter_mapping_selects_index
    (configuration : Configuration) (argument : ArgumentInput) (state : State)
    (hNoCtx : argument.hasContextMapping = false)
    (hParam : argument.hasParameterMapping = true)
    (hInRange : argument.parameterIndex < configuration.valueParameterCount)
    (hNotVararg : configuration.hasVararg = false ∨ argument.parameterIndex ≠ configuration.varargIndex)
    (hFresh : state.suppliedParameters.contains argument.parameterIndex = false) :
    (select configuration argument state).1 = { action := actionValue, index := argument.parameterIndex } ∧
      (select configuration argument state).2.positionalCursor =
        max state.positionalCursor (argument.parameterIndex + 1) := by
  have hNotGe : ¬ (argument.parameterIndex ≥ configuration.valueParameterCount) := Nat.not_le.mpr hInRange
  have hIsVararg : (configuration.hasVararg && (argument.parameterIndex == configuration.varargIndex)) = false := by
    rcases hNotVararg with h | h <;> simp [h]
  simp [select, hNoCtx, hParam, hNotGe, hIsVararg, hFresh]

theorem positional_vararg_collects_following_values
    (configuration : Configuration) (argument : ArgumentInput) (state : State)
    (hNoCtx : argument.hasContextMapping = false)
    (hNoParam : argument.hasParameterMapping = false)
    (hNoLabel : argument.hasLabelParameter = false)
    (hVararg : configuration.hasVararg = true)
    (hAtVararg : configuration.varargIndex ≤ state.positionalCursor)
    (hInRange : configuration.varargIndex < configuration.valueParameterCount) :
    (select configuration argument state).1 = { action := actionVararg, index := configuration.varargIndex } ∧
      (select configuration argument state).2 = state := by
  have hNotGe : ¬ (configuration.varargIndex ≥ configuration.valueParameterCount) := Nat.not_le.mpr hInRange
  simp [select, hNoCtx, hNoParam, hNoLabel, hVararg, hAtVararg, hNotGe]

theorem duplicate_and_out_of_range_value_mappings_are_diagnosed
    (configuration : Configuration) (argument : ArgumentInput) (state : State)
    (hNoCtx : argument.hasContextMapping = false)
    (hParam : argument.hasParameterMapping = true)
    (hBad : configuration.valueParameterCount ≤ argument.parameterIndex ∨
      ((configuration.hasVararg = false ∨ argument.parameterIndex ≠ configuration.varargIndex) ∧
        state.suppliedParameters.contains argument.parameterIndex = true)) :
    (select configuration argument state).1 = { action := actionInvalidValue, index := argument.parameterIndex } := by
  rcases hBad with hOob | ⟨hNotVararg, hDup⟩
  · simp [select, hNoCtx, hParam, hOob]
  · have hIsVararg : (configuration.hasVararg && (argument.parameterIndex == configuration.varargIndex)) = false := by
      rcases hNotVararg with h | h <;> simp [h]
    unfold select
    simp only [hNoCtx, Bool.false_eq_true, ↓reduceIte, hParam, Bool.not_true, Bool.false_and,
      hIsVararg, Bool.not_false, Bool.true_and, hDup]
    split <;> rfl

theorem out_of_range_positional_mappings_advance_the_cursor
    (configuration : Configuration) (argument : ArgumentInput) (state : State)
    (hNoCtx : argument.hasContextMapping = false)
    (hNoParam : argument.hasParameterMapping = false)
    (hNoLabel : argument.hasLabelParameter = false)
    (hNoVararg : configuration.hasVararg = false)
    (hOob : configuration.valueParameterCount ≤ state.positionalCursor) :
    (select configuration argument state).1 = { action := actionInvalidValue, index := state.positionalCursor } ∧
      (select configuration argument state).2.positionalCursor = state.positionalCursor + 1 := by
  simp [select, hNoCtx, hNoParam, hNoLabel, hNoVararg, hOob]

end ParserProofs.JVMArgumentMappingPlan

namespace ParserProofs.JVMContextResolution

inductive Query where
  | boundReceiver
  | local (scope : Nat)
  | implicit (index : Nat)
  deriving DecidableEq

private def matchLast [Monad m] (probe : Nat → m Bool) : Nat → m Bool
  | 0 => pure false
  | index + 1 => do
    if ← probe index then return true
    matchLast probe index

def resolve [Monad m] (probe : Query → m Bool) (hasBoundSymbol : Bool)
    (scopeCount implicitCount : Nat) : m Bool := do
  if hasBoundSymbol then
    if ← probe .boundReceiver then return true
    if ← matchLast (probe ∘ .local) scopeCount then return true
  matchLast (probe ∘ .implicit) implicitCount

theorem boundReceiverWins (probe : Query → Bool) (scopeCount implicitCount : Nat)
    (available : probe .boundReceiver = true) :
    resolve (m := Id) probe true scopeCount implicitCount = true := by
  simp [resolve, available, bind, pure]

theorem absentSymbolSkipsBoundLookup (probe : Query → Bool) (scopeCount implicitCount : Nat) :
    resolve (m := Id) probe false scopeCount implicitCount =
      matchLast (m := Id) (probe ∘ .implicit) implicitCount := rfl

end ParserProofs.JVMContextResolution

namespace ParserProofs.JVMDefaultCallableShape

def parameterStart (parameterCount defaultParameterCount : Nat)
    (hasDispatch hasExtension isSuspend : Bool) : Option Nat :=
  let dispatch := hasDispatch.toNat
  let maskWords := maskWordCount (parameterCount - hasExtension.toNat)
  let expectedCount := dispatch + parameterCount + isSuspend.toNat + maskWords + 1
  if defaultParameterCount = expectedCount then some dispatch else none

theorem matched_parameter_range (parameterCount defaultParameterCount start : Nat)
    (hasDispatch hasExtension isSuspend : Bool)
    (h : parameterStart parameterCount defaultParameterCount hasDispatch hasExtension isSuspend = some start) :
    start + parameterCount < defaultParameterCount := by
  simp only [parameterStart] at h
  split at h
  · simp_all
    omega
  · simp at h

end ParserProofs.JVMDefaultCallableShape

namespace ParserProofs.JVMImplicitReceiver

inductive Source where
  | contextual
  | outer
  | extensionValue
  | thisValue
  deriving DecidableEq

def candidates (memberExtension : Bool) : List Source :=
  [.contextual] ++ (if memberExtension then [] else [.outer]) ++ [.extensionValue, .thisValue]

theorem ordinary_priority :
    candidates false = [.contextual, .outer, .extensionValue, .thisValue] := rfl

theorem member_extension_priority :
    candidates true = [.contextual, .extensionValue, .thisValue] := rfl

end ParserProofs.JVMImplicitReceiver

namespace ParserProofs.JVMImportedContextArguments

structure Signature where
  contextCount : Nat
  parameterCount : Nat
  hasContextMapping : Bool

inductive Mode where
  | invalid
  | explicit
  | implicit
  deriving DecidableEq

def classify (contextCount sourceCount : Nat) (hasReceiver : Bool) (signature : Signature) : Mode :=
  if signature.contextCount = 0 then
    if signature.parameterCount = sourceCount + contextCount + (if hasReceiver then 1 else 0) then
      .explicit
    else
      .invalid
  else if signature.contextCount = contextCount ∧ signature.hasContextMapping = false then
    .implicit
  else
    .invalid

theorem explicit_iff (contextCount sourceCount : Nat) (hasReceiver : Bool) (signature : Signature) :
    classify contextCount sourceCount hasReceiver signature = .explicit ↔
      signature.contextCount = 0 ∧
        signature.parameterCount = sourceCount + contextCount + (if hasReceiver then 1 else 0) := by
  by_cases zero : signature.contextCount = 0 <;>
    by_cases arity : signature.parameterCount = sourceCount + contextCount + (if hasReceiver then 1 else 0) <;>
    by_cases compatible : signature.contextCount = contextCount ∧ signature.hasContextMapping = false <;>
    simp only [classify, zero, arity, compatible, ite_true, ite_false] <;> simp_all

theorem implicit_iff (contextCount sourceCount : Nat) (hasReceiver : Bool) (signature : Signature) :
    classify contextCount sourceCount hasReceiver signature = .implicit ↔
      signature.contextCount ≠ 0 ∧ signature.contextCount = contextCount ∧
        signature.hasContextMapping = false := by
  by_cases zero : signature.contextCount = 0 <;>
    by_cases arity : signature.parameterCount = sourceCount + contextCount + (if hasReceiver then 1 else 0) <;>
    by_cases compatible : signature.contextCount = contextCount ∧ signature.hasContextMapping = false <;>
    simp only [classify, zero, arity, compatible, ite_true, ite_false] <;> simp_all

end ParserProofs.JVMImportedContextArguments

namespace ParserProofs.JVMInlineArgumentPlan

inductive ExpressionKind where
  | other
  | lambdaLiteral
  | nameRef
deriving Repr, DecidableEq

inductive ExplicitAction where
  | inlineLiteral
  | forwardedInlineLambda
  | ordinaryValue
  | varargValue
deriving Repr, DecidableEq

inductive DefaultAction where
  | inlineLiteral
  | ordinaryValue
  | emptyVararg
deriving Repr, DecidableEq

inductive PlanError where
  | invalidArgumentMapping
  | duplicateArgumentMapping
  | missingDefaultExpression
deriving Repr, DecidableEq

structure ParameterFacts where
  isNoinline : Bool
  isCrossinline : Bool
  typeIsTypeParam : Bool
  hasDefault : Bool
  defaultIsLambdaLiteral : Bool
  isVararg : Bool
deriving Repr, DecidableEq

structure ArgumentFacts where
  mappedParameter : Option Nat
  expressionKind : ExpressionKind
  isShadowed : Bool
  hasForwardBinding : Bool
deriving Repr, DecidableEq

structure ExplicitStep where
  sourceIndex : Nat
  parameterIndex : Nat
  action : ExplicitAction
deriving Repr, DecidableEq

structure DefaultStep where
  parameterIndex : Nat
  action : DefaultAction
deriving Repr, DecidableEq

structure Plan where
  explicit : List ExplicitStep
  defaults : List DefaultStep
deriving Repr, DecidableEq

inductive PlanResult where
  | invalid : PlanError → PlanResult
  | valid : Plan → PlanResult
deriving Repr, DecidableEq

def fallbackParameterFacts : ParameterFacts := ⟨false, false, false, false, false, false⟩

def parameterIndex (argument : ArgumentFacts) (sourceIndex : Nat) : Nat :=
  argument.mappedParameter.getD sourceIndex

def explicitAction (parameter : ParameterFacts) (argument : ArgumentFacts) : ExplicitAction :=
  let inlinesLambda := !parameter.isNoinline && !parameter.isCrossinline && !parameter.typeIsTypeParam
  if parameter.isVararg then
    .varargValue
  else if inlinesLambda && argument.expressionKind = .lambdaLiteral then
    .inlineLiteral
  else if inlinesLambda && argument.expressionKind = .nameRef && !argument.isShadowed && argument.hasForwardBinding then
    .forwardedInlineLambda
  else
    .ordinaryValue

def defaultAction (parameter : ParameterFacts) : DefaultAction :=
  if parameter.isVararg && !parameter.hasDefault then
    .emptyVararg
  else if !parameter.isNoinline && !parameter.isCrossinline && parameter.defaultIsLambdaLiteral then
    .inlineLiteral
  else
    .ordinaryValue

def explicitMappingErrorFrom (parameterCount : Nat) (arguments : List ArgumentFacts)
    (sourceIndex : Nat) (supplied : List Nat) (varargIndex : Option Nat := none) : Option PlanError :=
  match arguments with
  | [] => none
  | argument :: rest =>
    let index := parameterIndex argument sourceIndex
    if parameterCount ≤ index then
      some .invalidArgumentMapping
    else if supplied.contains index && varargIndex != some index then
      some .duplicateArgumentMapping
    else
      explicitMappingErrorFrom parameterCount rest (sourceIndex + 1) (index :: supplied) varargIndex

private def explicitMappingErrorFromFastGo (parameterCount : Nat) (arguments : List ArgumentFacts)
    (sourceIndex : Nat) (supplied : Std.HashSet Nat) (varargIndex : Option Nat) : Option PlanError :=
  match arguments with
  | [] => none
  | argument :: rest =>
    let index := parameterIndex argument sourceIndex
    if parameterCount ≤ index then
      some .invalidArgumentMapping
    else if supplied.contains index && varargIndex != some index then
      some .duplicateArgumentMapping
    else
      explicitMappingErrorFromFastGo parameterCount rest (sourceIndex + 1) (supplied.insert index) varargIndex

private def explicitMappingErrorFromFast (parameterCount : Nat) (arguments : List ArgumentFacts)
    (sourceIndex : Nat) (supplied : List Nat) (varargIndex : Option Nat) : Option PlanError :=
  explicitMappingErrorFromFastGo parameterCount arguments sourceIndex (Std.HashSet.ofList supplied) varargIndex

private theorem explicitMappingErrorFromFastGo_eq (parameterCount : Nat)
    (arguments : List ArgumentFacts) (sourceIndex : Nat)
    (supplied : List Nat) (set : Std.HashSet Nat) (varargIndex : Option Nat)
    (hset : ∀ k, set.contains k = supplied.contains k) :
    explicitMappingErrorFromFastGo parameterCount arguments sourceIndex set varargIndex =
      explicitMappingErrorFrom parameterCount arguments sourceIndex supplied varargIndex := by
  induction arguments generalizing sourceIndex supplied set with
  | nil => rfl
  | cons argument rest ih =>
    rw [explicitMappingErrorFromFastGo, explicitMappingErrorFrom]
    by_cases hbound : parameterCount ≤ parameterIndex argument sourceIndex
    · simp [hbound]
    · simp only [hbound, ↓reduceIte, hset (parameterIndex argument sourceIndex)]
      cases (supplied.contains (parameterIndex argument sourceIndex) &&
          varargIndex != some (parameterIndex argument sourceIndex))
      · simp only [Bool.false_eq_true, ↓reduceIte]
        apply ih
        intro k
        by_cases hk : k = parameterIndex argument sourceIndex <;> simp [hk, Ne.symm, hset k]
      · simp

@[csimp] private theorem explicitMappingErrorFrom_eq_fast :
    @explicitMappingErrorFrom = @explicitMappingErrorFromFast := by
  funext parameterCount arguments sourceIndex supplied varargIndex
  symm
  exact explicitMappingErrorFromFastGo_eq parameterCount arguments sourceIndex supplied
    (Std.HashSet.ofList supplied) varargIndex (by simp)

def explicitStepsFrom (parameters : List ParameterFacts) (arguments : List ArgumentFacts)
    (sourceIndex : Nat) : List ExplicitStep :=
  match arguments with
  | [] => []
  | argument :: rest =>
    let index := parameterIndex argument sourceIndex
    let parameter := parameters.getD index fallbackParameterFacts
    ⟨sourceIndex, index, explicitAction parameter argument⟩ :: explicitStepsFrom parameters rest (sourceIndex + 1)

private def explicitStepsFromFastGo (parameters : Array ParameterFacts)
    (arguments : List ArgumentFacts) (sourceIndex : Nat) (revAcc : List ExplicitStep) :
    List ExplicitStep :=
  match arguments with
  | [] => revAcc.reverse
  | argument :: rest =>
    let index := parameterIndex argument sourceIndex
    let parameter := parameters.getD index fallbackParameterFacts
    explicitStepsFromFastGo parameters rest (sourceIndex + 1)
      (⟨sourceIndex, index, explicitAction parameter argument⟩ :: revAcc)

private def explicitStepsFromFast (parameters : List ParameterFacts)
    (arguments : List ArgumentFacts) (sourceIndex : Nat) : List ExplicitStep :=
  explicitStepsFromFastGo parameters.toArray arguments sourceIndex []

private theorem explicitStepsFromFastGo_eq (parameters : Array ParameterFacts)
    (arguments : List ArgumentFacts) (sourceIndex : Nat) (revAcc : List ExplicitStep) :
    explicitStepsFromFastGo parameters arguments sourceIndex revAcc =
      revAcc.reverse ++ explicitStepsFrom parameters.toList arguments sourceIndex := by
  induction arguments generalizing sourceIndex revAcc with
  | nil => simp [explicitStepsFromFastGo, explicitStepsFrom]
  | cons argument rest ih =>
    simp only [explicitStepsFromFastGo, explicitStepsFrom, ih, List.reverse_cons, List.append_assoc,
      Array.getD_eq_getD_getElem?, List.getD_eq_getElem?_getD, Array.getElem?_toList,
      List.singleton_append]

@[csimp] private theorem explicitStepsFrom_eq_fast :
    @explicitStepsFrom = @explicitStepsFromFast := by
  funext parameters arguments sourceIndex
  symm
  simpa [explicitStepsFromFast] using
    explicitStepsFromFastGo_eq parameters.toArray arguments sourceIndex []

def suppliedParameters (arguments : List ArgumentFacts) (sourceIndex : Nat) : List Nat :=
  match arguments with
  | [] => []
  | argument :: rest => parameterIndex argument sourceIndex :: suppliedParameters rest (sourceIndex + 1)

def missingDefaultErrorFrom (parameters : List ParameterFacts) (index : Nat) (supplied : List Nat) : Option PlanError :=
  match parameters with
  | [] => none
  | parameter :: rest =>
    if !supplied.contains index && !parameter.hasDefault && !parameter.isVararg then
      some .missingDefaultExpression
    else
      missingDefaultErrorFrom rest (index + 1) supplied

private def missingDefaultErrorFromFastGo (parameters : List ParameterFacts) (index : Nat)
    (supplied : Std.HashSet Nat) : Option PlanError :=
  match parameters with
  | [] => none
  | parameter :: rest =>
    if !supplied.contains index && !parameter.hasDefault && !parameter.isVararg then
      some .missingDefaultExpression
    else
      missingDefaultErrorFromFastGo rest (index + 1) supplied

private theorem missingDefaultErrorFromFastGo_eq (parameters : List ParameterFacts) (index : Nat)
    (supplied : List Nat) (set : Std.HashSet Nat)
    (hset : ∀ k, set.contains k = supplied.contains k) :
    missingDefaultErrorFromFastGo parameters index set =
      missingDefaultErrorFrom parameters index supplied := by
  induction parameters generalizing index with
  | nil => rfl
  | cons parameter rest ih =>
    simp only [missingDefaultErrorFromFastGo, missingDefaultErrorFrom, hset index, ih]

private def missingDefaultErrorFromFast (parameters : List ParameterFacts) (index : Nat)
    (supplied : List Nat) : Option PlanError :=
  missingDefaultErrorFromFastGo parameters index (Std.HashSet.ofList supplied)

@[csimp] private theorem missingDefaultErrorFrom_eq_fast :
    @missingDefaultErrorFrom = @missingDefaultErrorFromFast := by
  funext parameters index supplied
  symm
  exact missingDefaultErrorFromFastGo_eq parameters index supplied
    (Std.HashSet.ofList supplied) (by simp)

def defaultStepsFrom (parameters : List ParameterFacts) (index : Nat) (supplied : List Nat) : List DefaultStep :=
  match parameters with
  | [] => []
  | parameter :: rest =>
    if supplied.contains index then
      defaultStepsFrom rest (index + 1) supplied
    else
      ⟨index, defaultAction parameter⟩ :: defaultStepsFrom rest (index + 1) supplied

private def defaultStepsFromFastGo (parameters : List ParameterFacts) (index : Nat)
    (supplied : Std.HashSet Nat) (revAcc : List DefaultStep) : List DefaultStep :=
  match parameters with
  | [] => revAcc.reverse
  | parameter :: rest =>
    if supplied.contains index then
      defaultStepsFromFastGo rest (index + 1) supplied revAcc
    else
      defaultStepsFromFastGo rest (index + 1) supplied (⟨index, defaultAction parameter⟩ :: revAcc)

private theorem defaultStepsFromFastGo_eq (parameters : List ParameterFacts) (index : Nat)
    (supplied : List Nat) (set : Std.HashSet Nat) (revAcc : List DefaultStep)
    (hset : ∀ k, set.contains k = supplied.contains k) :
    defaultStepsFromFastGo parameters index set revAcc =
      revAcc.reverse ++ defaultStepsFrom parameters index supplied := by
  induction parameters generalizing index revAcc with
  | nil => simp [defaultStepsFromFastGo, defaultStepsFrom]
  | cons parameter rest ih =>
    simp only [defaultStepsFromFastGo, defaultStepsFrom, hset index]
    cases supplied.contains index
    · simp only [Bool.false_eq_true, ↓reduceIte, ih, List.reverse_cons, List.append_assoc,
        List.singleton_append]
    · simp only [↓reduceIte, ih]

private def defaultStepsFromFast (parameters : List ParameterFacts) (index : Nat)
    (supplied : List Nat) : List DefaultStep :=
  defaultStepsFromFastGo parameters index (Std.HashSet.ofList supplied) []

@[csimp] private theorem defaultStepsFrom_eq_fast :
    @defaultStepsFrom = @defaultStepsFromFast := by
  funext parameters index supplied
  symm
  simpa [defaultStepsFromFast] using
    defaultStepsFromFastGo_eq parameters index supplied (Std.HashSet.ofList supplied) [] (by simp)

def planInlineArguments (parameters : List ParameterFacts) (arguments : List ArgumentFacts) : PlanResult :=
  match explicitMappingErrorFrom parameters.length arguments 0 [] (parameters.findIdx? (·.isVararg)) with
  | some error => .invalid error
  | none =>
    match missingDefaultErrorFrom parameters 0 (suppliedParameters arguments 0) with
    | some error => .invalid error
    | none =>
      .valid ⟨explicitStepsFrom parameters arguments 0, defaultStepsFrom parameters 0 (suppliedParameters arguments 0)⟩

theorem explicit_steps_from_length (parameters : List ParameterFacts) (arguments : List ArgumentFacts) (sourceIndex : Nat) :
    (explicitStepsFrom parameters arguments sourceIndex).length = arguments.length := by
  induction arguments generalizing sourceIndex with
  | nil => rfl
  | cons _ tail ih => simp [explicitStepsFrom, ih]

theorem valid_plan_explicit_length (parameters : List ParameterFacts) (arguments : List ArgumentFacts)
    (plan : Plan) (planned : planInlineArguments parameters arguments = .valid plan) :
    plan.explicit.length = arguments.length := by
  unfold planInlineArguments at planned
  cases mappingError : explicitMappingErrorFrom parameters.length arguments 0 [] (parameters.findIdx? (·.isVararg)) with
  | some _ =>
    rw [mappingError] at planned
    contradiction
  | none =>
    rw [mappingError] at planned
    cases missingError : missingDefaultErrorFrom parameters 0 (suppliedParameters arguments 0) with
    | some _ =>
      rw [missingError] at planned
      contradiction
    | none =>
      rw [missingError] at planned
      injection planned with planEquality
      rw [← planEquality]
      exact explicit_steps_from_length parameters arguments 0

theorem explicit_lambda_literal_inlines_when_eligible :
    explicitAction ⟨false, false, false, false, false, false⟩ ⟨none, .lambdaLiteral, false, false⟩ = .inlineLiteral := by
  rfl

theorem type_parameter_explicit_lambda_literal_is_ordinary (noinline crossinline hasDefault defaultLambda : Bool) :
    explicitAction ⟨noinline, crossinline, true, hasDefault, defaultLambda, false⟩ ⟨none, .lambdaLiteral, false, false⟩ = .ordinaryValue := by
  cases noinline <;> cases crossinline <;> simp [explicitAction]

theorem noinline_lambda_literal_is_ordinary :
    explicitAction ⟨true, false, false, false, false, false⟩ ⟨none, .lambdaLiteral, false, false⟩ = .ordinaryValue := by
  rfl

theorem crossinline_lambda_literal_is_ordinary :
    explicitAction ⟨false, true, false, false, false, false⟩ ⟨none, .lambdaLiteral, false, false⟩ = .ordinaryValue := by
  rfl

theorem unshadowed_bound_name_ref_forwards :
    explicitAction ⟨false, false, false, false, false, false⟩ ⟨none, .nameRef, false, true⟩ = .forwardedInlineLambda := by
  rfl

theorem shadowed_name_ref_is_ordinary (parameter : ParameterFacts) (bound : Bool)
    (notVararg : parameter.isVararg = false) :
    explicitAction parameter ⟨none, .nameRef, true, bound⟩ = .ordinaryValue := by
  simp [explicitAction, notVararg]

theorem unbound_name_ref_is_ordinary (parameter : ParameterFacts) (notVararg : parameter.isVararg = false) :
    explicitAction parameter ⟨none, .nameRef, false, false⟩ = .ordinaryValue := by
  simp [explicitAction, notVararg]

theorem type_parameter_default_lambda_still_inlines :
    defaultAction ⟨false, false, true, true, true, false⟩ = .inlineLiteral := by
  rfl

theorem noinline_default_lambda_is_ordinary :
    defaultAction ⟨true, false, false, true, true, false⟩ = .ordinaryValue := by
  rfl

theorem crossinline_default_lambda_is_ordinary :
    defaultAction ⟨false, true, false, true, true, false⟩ = .ordinaryValue := by
  rfl

theorem non_lambda_default_is_ordinary :
    defaultAction ⟨false, false, false, true, false, false⟩ = .ordinaryValue := by
  rfl

theorem duplicate_mapping_is_rejected :
    explicitMappingErrorFrom 2 [⟨some 0, .other, false, false⟩, ⟨some 0, .other, false, false⟩] 0 [] =
      some .duplicateArgumentMapping := by
  rfl

theorem out_of_range_mapping_is_rejected :
    explicitMappingErrorFrom 1 [⟨some 1, .other, false, false⟩] 0 [] =
      some .invalidArgumentMapping := by
  rfl

theorem omitted_parameter_without_default_is_rejected :
    missingDefaultErrorFrom [⟨false, false, false, false, false, false⟩] 0 [] =
      some .missingDefaultExpression := by
  rfl

theorem call_site_order_precedes_declaration_order_defaults :
    planInlineArguments
      [⟨false, false, false, true, false, false⟩, ⟨false, false, false, true, true, false⟩, ⟨false, false, false, true, false, false⟩]
      [⟨some 2, .lambdaLiteral, false, false⟩, ⟨some 0, .other, false, false⟩] =
      .valid ⟨
        [⟨0, 2, .inlineLiteral⟩, ⟨1, 0, .ordinaryValue⟩],
        [⟨1, .inlineLiteral⟩]
      ⟩ := by
  decide

theorem default_steps_skip_supplied_parameters :
    defaultStepsFrom [⟨false, false, false, true, true, false⟩, ⟨false, false, false, true, false, false⟩, ⟨false, false, false, true, true, false⟩] 0 [1] =
      [⟨0, .inlineLiteral⟩, ⟨2, .inlineLiteral⟩] := by
  decide

theorem omitted_vararg_without_default_is_empty :
    planInlineArguments [⟨false, false, false, false, false, true⟩] [] =
      .valid ⟨[], [⟨0, .emptyVararg⟩]⟩ := by
  decide

theorem supplied_vararg_values_keep_source_order :
    planInlineArguments [⟨false, false, false, true, false, false⟩, ⟨false, false, false, false, false, true⟩]
      [⟨some 1, .other, false, false⟩, ⟨some 1, .lambdaLiteral, false, false⟩] =
      .valid ⟨[⟨0, 1, .varargValue⟩, ⟨1, 1, .varargValue⟩], [⟨0, .ordinaryValue⟩]⟩ := by
  decide

theorem omitted_vararg_with_default_uses_expression :
    planInlineArguments [⟨false, false, false, true, false, true⟩] [] =
      .valid ⟨[], [⟨0, .ordinaryValue⟩]⟩ := by
  decide

end ParserProofs.JVMInlineArgumentPlan

namespace ParserProofs.JVMNominalCaptureStorage

inductive CaptureKind where
  | local
  | valueParameter
  | other
  deriving DecidableEq, Repr

inductive CaptureStorage where
  | direct
  | delegatedObjectArray
  | elementArrayCell
  deriving DecidableEq, Repr

structure CaptureFacts where
  hasSymbolInfo : Bool
  kind : CaptureKind
  hasCapturedLocalType : Bool
  hasPropertyType : Bool
  elementIsUnit : Bool
  mutable : Bool
  delegated : Bool
  contractInitialized : Bool
  semanticIsFunctionType : Bool
  lateinit : Bool
  deriving DecidableEq, Repr

structure CapturePlan where
  included : Bool
  captureIndex : Nat
  storage : CaptureStorage
  boxesUnit : Bool
  mutable : Bool
  deferredInitialization : Bool
  attachesFunctionType : Bool
  attachesDelegateSymbol : Bool
  attachesLateName : Bool
  usesCapturedLocalType : Bool
  deriving DecidableEq, Repr

def capturableKind : CaptureKind → Bool
  | .local | .valueParameter => true
  | .other => false

def hasSemanticType (facts : CaptureFacts) : Bool :=
  facts.hasCapturedLocalType || facts.hasPropertyType

def eligible (facts : CaptureFacts) : Bool :=
  facts.hasSymbolInfo && capturableKind facts.kind && hasSemanticType facts

def deferredInitialization (facts : CaptureFacts) : Bool :=
  !facts.mutable && facts.contractInitialized

def storage (facts : CaptureFacts) : CaptureStorage :=
  if facts.delegated then
    .delegatedObjectArray
  else if facts.mutable || deferredInitialization facts then
    .elementArrayCell
  else
    .direct

def includedPlan (facts : CaptureFacts) (captureIndex : Nat) : CapturePlan := {
  included := true
  captureIndex := captureIndex
  storage := storage facts
  boxesUnit := facts.elementIsUnit
  mutable := facts.mutable
  deferredInitialization := deferredInitialization facts
  attachesFunctionType := facts.semanticIsFunctionType
  attachesDelegateSymbol := facts.delegated
  attachesLateName := facts.lateinit
  usesCapturedLocalType := facts.hasCapturedLocalType
}

def excludedPlan (captureIndex : Nat) : CapturePlan := {
  included := false
  captureIndex := captureIndex
  storage := .direct
  boxesUnit := false
  mutable := false
  deferredInitialization := false
  attachesFunctionType := false
  attachesDelegateSymbol := false
  attachesLateName := false
  usesCapturedLocalType := false
}

def layoutFrom (candidates : List CaptureFacts) (nextIndex : Nat) : List CapturePlan :=
  match candidates with
  | [] => []
  | facts :: rest =>
    if eligible facts then
      includedPlan facts nextIndex :: layoutFrom rest (nextIndex + 1)
    else
      excludedPlan nextIndex :: layoutFrom rest nextIndex

def layout (candidates : List CaptureFacts) : List CapturePlan :=
  layoutFrom candidates 0

theorem delegated_capture_uses_object_array (facts : CaptureFacts)
    (h : facts.delegated = true) :
    storage facts = .delegatedObjectArray := by
  simp [storage, h]

theorem mutable_capture_uses_element_array_cell (facts : CaptureFacts)
    (hDelegated : facts.delegated = false) (hMutable : facts.mutable = true) :
    storage facts = .elementArrayCell := by
  simp [storage, hDelegated, hMutable]

theorem deferred_capture_uses_element_array_cell (facts : CaptureFacts)
    (hDelegated : facts.delegated = false) (hMutable : facts.mutable = false)
    (hContract : facts.contractInitialized = true) :
    storage facts = .elementArrayCell := by
  simp [storage, deferredInitialization, hDelegated, hMutable, hContract]

theorem plain_capture_uses_direct_storage (facts : CaptureFacts)
    (hDelegated : facts.delegated = false) (hMutable : facts.mutable = false)
    (hContract : facts.contractInitialized = false) :
    storage facts = .direct := by
  simp [storage, deferredInitialization, hDelegated, hMutable, hContract]

theorem delegated_storage_overrides_mutable_cell (facts : CaptureFacts)
    (hDelegated : facts.delegated = true) :
    storage facts = .delegatedObjectArray := by
  simp [storage, hDelegated]

theorem deferred_capture_is_immutable (facts : CaptureFacts)
    (h : deferredInitialization facts = true) :
    facts.mutable = false := by
  cases hMutable : facts.mutable <;> simp [deferredInitialization, hMutable] at h ⊢

theorem missing_symbol_info_is_excluded (facts : CaptureFacts)
    (h : facts.hasSymbolInfo = false) :
    eligible facts = false := by
  simp [eligible, h]

theorem non_local_kind_is_excluded (facts : CaptureFacts)
    (h : facts.kind = .other) :
    eligible facts = false := by
  simp [eligible, capturableKind, h]

theorem missing_semantic_type_is_excluded (facts : CaptureFacts)
    (hCaptured : facts.hasCapturedLocalType = false) (hProperty : facts.hasPropertyType = false) :
    eligible facts = false := by
  simp [eligible, hasSemanticType, hCaptured, hProperty]

theorem captured_local_type_is_preferred (facts : CaptureFacts)
    (h : facts.hasCapturedLocalType = true) :
    (includedPlan facts index).usesCapturedLocalType = true := by
  simp [includedPlan, h]

theorem erased_unit_is_boxed (facts : CaptureFacts) (index : Nat)
    (h : facts.elementIsUnit = true) :
    (includedPlan facts index).boxesUnit = true := by
  simp [includedPlan, h]

theorem layoutFrom_length_is_input_length (candidates : List CaptureFacts) (nextIndex : Nat) :
    (layoutFrom candidates nextIndex).length = candidates.length := by
  induction candidates generalizing nextIndex with
  | nil => simp [layoutFrom]
  | cons facts rest ih =>
      by_cases h : eligible facts <;> simp [layoutFrom, h, ih]

theorem layout_length_is_input_length (candidates : List CaptureFacts) :
    (layout candidates).length = candidates.length := by
  simp [layout, layoutFrom_length_is_input_length]

theorem excluded_candidate_does_not_consume_capture_index (facts : CaptureFacts)
    (rest : List CaptureFacts) (nextIndex : Nat) (h : eligible facts = false) :
    layoutFrom (facts :: rest) nextIndex = excludedPlan nextIndex :: layoutFrom rest nextIndex := by
  simp [layoutFrom, h]

theorem included_candidate_consumes_one_capture_index (facts : CaptureFacts)
    (rest : List CaptureFacts) (nextIndex : Nat) (h : eligible facts = true) :
    layoutFrom (facts :: rest) nextIndex = includedPlan facts nextIndex :: layoutFrom rest (nextIndex + 1) := by
  simp [layoutFrom, h]

private def capturableFacts (elementIsUnit mutable delegated contractInitialized : Bool) : CaptureFacts := {
  hasSymbolInfo := true
  kind := .local
  hasCapturedLocalType := true
  hasPropertyType := false
  elementIsUnit := elementIsUnit
  mutable := mutable
  delegated := delegated
  contractInitialized := contractInitialized
  semanticIsFunctionType := false
  lateinit := false
}

theorem skipped_rows_compact_capture_indices :
    layout [
      capturableFacts false false false false,
      { capturableFacts false false false false with hasSymbolInfo := false },
      capturableFacts true true false false,
      capturableFacts false false true false
    ] = [
      includedPlan (capturableFacts false false false false) 0,
      excludedPlan 1,
      includedPlan (capturableFacts true true false false) 1,
      includedPlan (capturableFacts false false true false) 2
    ] := by
  decide

end ParserProofs.JVMNominalCaptureStorage

namespace ParserProofs.JVMStaticMembers

/-- Kotlin modifier bits used by the Swift AST representation. -/
def modifierPrivateBit : Nat := 1 <<< 2
def modifierProtectedBit : Nat := 1 <<< 3

/-- JVM access flag bits relevant to companion `@JvmStatic` bridges. -/
def publicAccessBit : Nat := 0x0001
def privateAccessBit : Nat := 0x0002
def protectedAccessBit : Nat := 0x0004
def staticAccessBit : Nat := 0x0008
def finalAccessBit : Nat := 0x0010
def syntheticAccessBit : Nat := 0x1000

structure Candidate where
  hasSymbol : Bool
  isPrivate : Bool
  isProtected : Bool
  isSuspend : Bool
  resultIsUnit : Bool
  annotations : List String
  deriving Repr, DecidableEq

structure Policy where
  generate : Bool
  access : Nat
  isSuspend : Bool
  resultIsUnit : Bool
  isJvmSynthetic : Bool
  isSynthetic : Bool
  isMetadataHidden : Bool
  checksParameters : Bool
  deriving Repr, DecidableEq

def isJvmStaticName (name : String) : Bool :=
  name == "JvmStatic" || name == "kotlin.jvm.JvmStatic"

def isJvmSyntheticName (name : String) : Bool :=
  name == "JvmSynthetic" || name == "kotlin.jvm.JvmSynthetic"

def hasJvmStatic (annotations : List String) : Bool :=
  annotations.any isJvmStaticName

def hasJvmSynthetic (annotations : List String) : Bool :=
  annotations.any isJvmSyntheticName

/-- Visibility follows the production order: private wins over protected,
    and otherwise the bridge is public. -/
def visibilityAccess (isPrivate isProtected : Bool) : Nat :=
  if isPrivate then privateAccessBit
  else if isProtected then protectedAccessBit
  else publicAccessBit

/-- The owner bridge is always static. It is final outside interfaces because
    interface method flags must not contain ACC_FINAL. A user `@JvmSynthetic`
    annotation adds ACC_SYNTHETIC but does not make the function a compiler
    synthetic member for metadata purposes. -/
def accessBitsFromFlags (ownerIsInterface isPrivate isProtected isSynthetic : Bool) : Nat :=
  visibilityAccess isPrivate isProtected |||
    (if ownerIsInterface then 0 else finalAccessBit) |||
    staticAccessBit |||
    (if isSynthetic then syntheticAccessBit else 0)

def accessBits (ownerIsInterface : Bool) (candidate : Candidate) : Nat :=
  accessBitsFromFlags ownerIsInterface candidate.isPrivate candidate.isProtected
    (hasJvmSynthetic candidate.annotations)

def policyFor (ownerIsInterface : Bool) (candidate : Candidate) : Policy :=
  { generate := candidate.hasSymbol && hasJvmStatic candidate.annotations
    access := accessBits ownerIsInterface candidate
    isSuspend := candidate.isSuspend
    resultIsUnit := candidate.resultIsUnit
    isJvmSynthetic := hasJvmSynthetic candidate.annotations
    isSynthetic := false
    isMetadataHidden := true
    checksParameters := false }

/-- Candidate order is declaration order; `map` is the ordering contract. -/
def policiesFor (ownerIsInterface : Bool) (candidates : List Candidate) : List Policy :=
  candidates.map (policyFor ownerIsInterface)

theorem annotation_names_accept_only_short_or_qualified_forms :
    isJvmStaticName "JvmStatic" = true ∧
    isJvmStaticName "kotlin.jvm.JvmStatic" = true ∧
    isJvmStaticName "kotlin.JvmStatic" = false ∧
    isJvmStaticName "example.JvmStatic" = false ∧
    isJvmSyntheticName "JvmSynthetic" = true ∧
    isJvmSyntheticName "kotlin.jvm.JvmSynthetic" = true ∧
    isJvmSyntheticName "kotlin.JvmSynthetic" = false := by
  decide

theorem generation_is_symbol_lookup_plus_static_annotation
    (ownerIsInterface : Bool) (candidate : Candidate) :
    (policyFor ownerIsInterface candidate).generate =
      (candidate.hasSymbol && hasJvmStatic candidate.annotations) := by
  rfl

theorem suspend_and_unit_shapes_are_preserved
    (ownerIsInterface : Bool) (candidate : Candidate) :
    (policyFor ownerIsInterface candidate).isSuspend = candidate.isSuspend ∧
      (policyFor ownerIsInterface candidate).resultIsUnit = candidate.resultIsUnit := by
  constructor <;> rfl

theorem metadata_and_body_policies_are_fixed
    (ownerIsInterface : Bool) (candidate : Candidate) :
    (policyFor ownerIsInterface candidate).isSynthetic = false ∧
      (policyFor ownerIsInterface candidate).isMetadataHidden = true ∧
      (policyFor ownerIsInterface candidate).checksParameters = false := by
  constructor
  · rfl
  · constructor <;> rfl

theorem policies_preserve_candidate_count
    (ownerIsInterface : Bool) (candidates : List Candidate) :
    (policiesFor ownerIsInterface candidates).length = candidates.length := by
  simp [policiesFor]

theorem access_truth_table :
    ∀ ownerIsInterface isPrivate isProtected isSynthetic : Bool,
      accessBitsFromFlags ownerIsInterface isPrivate isProtected isSynthetic &&&
          staticAccessBit = staticAccessBit ∧
      (if ownerIsInterface then
        accessBitsFromFlags ownerIsInterface isPrivate isProtected isSynthetic &&&
          finalAccessBit = 0
      else
        accessBitsFromFlags ownerIsInterface isPrivate isProtected isSynthetic &&&
          finalAccessBit = finalAccessBit) ∧
      (if isSynthetic then
        accessBitsFromFlags ownerIsInterface isPrivate isProtected isSynthetic &&&
          syntheticAccessBit = syntheticAccessBit
      else
        accessBitsFromFlags ownerIsInterface isPrivate isProtected isSynthetic &&&
          syntheticAccessBit = 0) := by
  decide

theorem policy_access_uses_access_flags
    (ownerIsInterface : Bool) (candidate : Candidate) :
    (policyFor ownerIsInterface candidate).access =
      accessBitsFromFlags ownerIsInterface candidate.isPrivate candidate.isProtected
        (hasJvmSynthetic candidate.annotations) := by
  rfl

theorem synthetic_annotation_marks_only_user_synthetic
    (ownerIsInterface : Bool) (candidate : Candidate)
    (synthetic : hasJvmSynthetic candidate.annotations = true) :
    (policyFor ownerIsInterface candidate).isJvmSynthetic = true ∧
      (policyFor ownerIsInterface candidate).isSynthetic = false := by
  simp [policyFor, synthetic]

theorem policiesFor_getElem?
    (ownerIsInterface : Bool) (candidates : List Candidate) (index : Nat) (candidate : Candidate)
    (hAt : candidates[index]? = some candidate) :
    (policiesFor ownerIsInterface candidates)[index]? = some (policyFor ownerIsInterface candidate) := by
  simp [policiesFor, hAt]

theorem interface_access_omits_final_bit (isPrivate isProtected isSynthetic : Bool) :
    accessBitsFromFlags true isPrivate isProtected isSynthetic &&& finalAccessBit = 0 :=
  (access_truth_table true isPrivate isProtected isSynthetic).2.1

end ParserProofs.JVMStaticMembers
