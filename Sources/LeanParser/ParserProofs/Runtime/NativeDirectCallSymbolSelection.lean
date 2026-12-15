import ParserProofs.NativeDirectCallSymbolSelection

set_option warningAsError true

namespace ParserProofs.Runtime.NativeDirectCallSymbolSelection

open ParserProofs.NativeDirectCallSymbolSelection

structure SelectionInput where
  isRuntimeName : UInt8
  hasValidSymbol : UInt8
  symbolNameMatchesCallee : UInt8
  functionLinkNameMatchesCallee : UInt8
  internalLookupMatchesSymbol : UInt8
  calleeHasRealTarget : UInt8
  isFunctionValueInvoke : UInt8
  isSequenceBuilderRuntimeCall : UInt8

structure SelectionResult where
  calleeNamesSymbol : UInt8
  normalizedSymbol : UInt8

-- @describe scalar
def run (input : SelectionInput) : SelectionResult :=
  let result := ParserProofs.NativeDirectCallSymbolSelection.run {
    isRuntimeName := input.isRuntimeName != 0
    hasValidSymbol := input.hasValidSymbol != 0
    symbolNameMatchesCallee := input.symbolNameMatchesCallee != 0
    functionLinkNameMatchesCallee := input.functionLinkNameMatchesCallee != 0
    internalLookupMatchesSymbol := input.internalLookupMatchesSymbol != 0
    calleeHasRealTarget := input.calleeHasRealTarget != 0
    isFunctionValueInvoke := input.isFunctionValueInvoke != 0
    isSequenceBuilderRuntimeCall := input.isSequenceBuilderRuntimeCall != 0
  }
  { calleeNamesSymbol := if result.calleeNamesSymbol then 1 else 0
    normalizedSymbol := if result.normalizedSymbol then 1 else 0 }

end ParserProofs.Runtime.NativeDirectCallSymbolSelection
