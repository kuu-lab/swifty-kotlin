import BackendProofs.NativeObjectEmissionPlans

set_option warningAsError true

namespace ParserProofs.Runtime.NativeDirectCallSymbolSelection

open ParserProofs.NativeDirectCallSymbolSelection

-- @describe scalar ParserProofs.Runtime.NativeDirectCallSymbolSelection.run
def run (input : Input) : Result :=
  ParserProofs.NativeDirectCallSymbolSelection.run input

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
