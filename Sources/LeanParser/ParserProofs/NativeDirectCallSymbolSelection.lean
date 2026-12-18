set_option warningAsError true

namespace ParserProofs.NativeDirectCallSymbolSelection

structure Input where
  isRuntimeName : Bool
  hasValidSymbol : Bool
  symbolNameMatchesCallee : Bool
  functionLinkNameMatchesCallee : Bool
  internalLookupMatchesSymbol : Bool
  calleeHasRealTarget : Bool
  isFunctionValueInvoke : Bool
  isSequenceBuilderRuntimeCall : Bool
deriving Repr, DecidableEq, BEq

structure Result where
  calleeNamesSymbol : Bool
  normalizedSymbol : Bool
deriving Repr, DecidableEq, BEq

def calleeNamesSymbol (input : Input) : Bool :=
  if input.isRuntimeName then
    input.hasValidSymbol &&
      (input.symbolNameMatchesCallee
        || input.functionLinkNameMatchesCallee
        || input.internalLookupMatchesSymbol
        || !input.calleeHasRealTarget)
  else
    true

def normalizedSymbol (input : Input) : Bool :=
  input.hasValidSymbol
    && calleeNamesSymbol input
    && !input.isFunctionValueInvoke
    && !input.isSequenceBuilderRuntimeCall

def run (input : Input) : Result :=
  { calleeNamesSymbol := calleeNamesSymbol input
    normalizedSymbol := normalizedSymbol input }

theorem runtime_target_requires_matching_symbol (input : Input)
    (runtimeName : input.isRuntimeName = true)
    (validSymbol : input.hasValidSymbol = true)
    (nameMismatch : input.symbolNameMatchesCallee = false)
    (linkMismatch : input.functionLinkNameMatchesCallee = false)
    (lookupMismatch : input.internalLookupMatchesSymbol = false)
    (realTarget : input.calleeHasRealTarget = true) :
    calleeNamesSymbol input = false := by
  simp [calleeNamesSymbol, runtimeName, validSymbol, nameMismatch, linkMismatch, lookupMismatch, realTarget]

theorem synthetic_runtime_label_keeps_symbol (input : Input)
    (runtimeName : input.isRuntimeName = true)
    (validSymbol : input.hasValidSymbol = true)
    (noTarget : input.calleeHasRealTarget = false) :
    calleeNamesSymbol input = true := by
  simp [calleeNamesSymbol, runtimeName, validSymbol, noTarget]

theorem indirect_calls_do_not_normalize_symbol (input : Input)
    (invoke : input.isFunctionValueInvoke = true) :
    normalizedSymbol input = false := by
  simp [normalizedSymbol, invoke]

theorem sequence_builder_calls_do_not_normalize_symbol (input : Input)
    (bridge : input.isSequenceBuilderRuntimeCall = true) :
    normalizedSymbol input = false := by
  simp [normalizedSymbol, bridge]

end ParserProofs.NativeDirectCallSymbolSelection
