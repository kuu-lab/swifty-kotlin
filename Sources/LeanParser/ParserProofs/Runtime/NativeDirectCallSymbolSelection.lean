import ParserProofs.NativeDirectCallSymbolSelection

set_option warningAsError true

namespace ParserProofs.Runtime.NativeDirectCallSymbolSelection

open ParserProofs.NativeDirectCallSymbolSelection

structure SelectionInput where
  isRuntimeName : Bool
  hasValidSymbol : Bool
  symbolNameMatchesCallee : Bool
  functionLinkNameMatchesCallee : Bool
  internalLookupMatchesSymbol : Bool
  calleeHasRealTarget : Bool
  isFunctionValueInvoke : Bool
  isSequenceBuilderRuntimeCall : Bool

structure SelectionResult where
  calleeNamesSymbol : Bool
  normalizedSymbol : Bool

-- @describe scalar
def run (input : SelectionInput) : SelectionResult :=
  let result := ParserProofs.NativeDirectCallSymbolSelection.run {
    isRuntimeName := input.isRuntimeName
    hasValidSymbol := input.hasValidSymbol
    symbolNameMatchesCallee := input.symbolNameMatchesCallee
    functionLinkNameMatchesCallee := input.functionLinkNameMatchesCallee
    internalLookupMatchesSymbol := input.internalLookupMatchesSymbol
    calleeHasRealTarget := input.calleeHasRealTarget
    isFunctionValueInvoke := input.isFunctionValueInvoke
    isSequenceBuilderRuntimeCall := input.isSequenceBuilderRuntimeCall
  }
  { calleeNamesSymbol := result.calleeNamesSymbol
    normalizedSymbol := result.normalizedSymbol }

end ParserProofs.Runtime.NativeDirectCallSymbolSelection
