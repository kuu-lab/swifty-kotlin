/-
Pure JVM Sequence aggregate planning exposed through the generated word binding.
-/
import ParserProofs.JVMSequenceAggregatePlan

namespace ParserProofs.Runtime.JVMSequenceAggregatePlan

structure Input where
  operation : UInt64
  projection : UInt64
  elementType : UInt64

structure Result where
  output : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  if input.operation > 255 || input.projection > 255 || input.elementType > 255 then
    ⟨#[0, 0, 0, 0, 0]⟩
  else match ParserProofs.JVMSequenceAggregatePlan.plan
    input.operation.toUInt8 input.projection.toUInt8 input.elementType.toUInt8 with
    | none => ⟨#[0, 0, 0, 0, 0]⟩
    | some plan => ⟨#[
        1,
        plan.resultType.toUInt64,
        plan.accumulatorType.toUInt64,
        if plan.usesCounter then 1 else 0,
        if plan.emptyAverageIsNaN then 1 else 0,
      ]⟩

end ParserProofs.Runtime.JVMSequenceAggregatePlan
