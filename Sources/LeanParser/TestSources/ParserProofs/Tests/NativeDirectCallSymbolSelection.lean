import ParserProofs.NativeDirectCallSymbolSelection

set_option warningAsError true

namespace ParserProofs.Tests.NativeDirectCallSymbolSelection

open ParserProofs.NativeDirectCallSymbolSelection

#guard run {
  isRuntimeName := true,
  hasValidSymbol := true,
  symbolNameMatchesCallee := false,
  functionLinkNameMatchesCallee := false,
  internalLookupMatchesSymbol := false,
  calleeHasRealTarget := true,
  isFunctionValueInvoke := false,
  isSequenceBuilderRuntimeCall := false
} == { calleeNamesSymbol := false, normalizedSymbol := false }

#guard run {
  isRuntimeName := true,
  hasValidSymbol := true,
  symbolNameMatchesCallee := false,
  functionLinkNameMatchesCallee := false,
  internalLookupMatchesSymbol := false,
  calleeHasRealTarget := false,
  isFunctionValueInvoke := false,
  isSequenceBuilderRuntimeCall := false
} == { calleeNamesSymbol := true, normalizedSymbol := true }

#guard run {
  isRuntimeName := true,
  hasValidSymbol := true,
  symbolNameMatchesCallee := false,
  functionLinkNameMatchesCallee := true,
  internalLookupMatchesSymbol := false,
  calleeHasRealTarget := true,
  isFunctionValueInvoke := false,
  isSequenceBuilderRuntimeCall := false
} == { calleeNamesSymbol := true, normalizedSymbol := true }

#guard run {
  isRuntimeName := false,
  hasValidSymbol := true,
  symbolNameMatchesCallee := true,
  functionLinkNameMatchesCallee := false,
  internalLookupMatchesSymbol := false,
  calleeHasRealTarget := true,
  isFunctionValueInvoke := true,
  isSequenceBuilderRuntimeCall := false
} == { calleeNamesSymbol := true, normalizedSymbol := false }

#guard run {
  isRuntimeName := true,
  hasValidSymbol := true,
  symbolNameMatchesCallee := false,
  functionLinkNameMatchesCallee := false,
  internalLookupMatchesSymbol := false,
  calleeHasRealTarget := true,
  isFunctionValueInvoke := false,
  isSequenceBuilderRuntimeCall := true
} == { calleeNamesSymbol := false, normalizedSymbol := false }

end ParserProofs.Tests.NativeDirectCallSymbolSelection
