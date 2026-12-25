import BackendProofs.NativeObjectEmissionPlans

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

-- @describe scalar ParserProofs.Runtime.NativeDirectCallSymbolSelection.run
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

namespace ParserProofs.Runtime.NativeObjectPartitionPlan

structure Input where
  weights : Array UInt64
  workers : UInt64
  budget : UInt64

structure Result where
  partitions : Array UInt64

-- @describe word ParserProofs.Runtime.NativeObjectPartitionPlan.run
def run (input : Input) : Result := Id.run do
  let plan := NativeObjectPartitions.plan
    (input.weights.toList.map (·.toInt64.toInt)) input.workers.toInt64.toInt input.budget.toInt64.toInt
  let mut words := #[]
  for members in plan do
    words := words.push members.length.toUInt64
    for index in members do
      words := words.push index.toUInt64
  return ⟨words⟩

end ParserProofs.Runtime.NativeObjectPartitionPlan
