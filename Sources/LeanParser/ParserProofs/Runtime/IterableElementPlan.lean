/-
Record-shaped Iterable element-access planning for the generated word binding.
-/
import ParserProofs.IterableElementPlan

namespace ParserProofs.Runtime.IterableElementPlan

open ParserProofs.IterableElementPlan

structure ScanInput where
  calleeName : ByteArray
  isSequenceReceiver : Bool
  isCollectionReceiver : Bool
  isIterableReceiver : Bool
  argumentCount : UInt64
  safeCall : Bool

structure ScanResult where
  applies : Bool
  arityAccepted : Bool
  expectedArgumentCount : UInt64
  defaultLambdaShape : UInt8
  nullableElementResult : Bool
  wrapResultForSafeCall : Bool
  sourceBindPolicy : UInt8
  unmarkHOFArgumentsAfterBind : Bool

private def shapeCode : DefaultLambdaShape → UInt8
  | .none => 0
  | .intToElement => 1

private def policyCode : SourceBindPolicy → UInt8
  | .none => 0
  | .listThenIterable => 1

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let facts : ReceiverFacts := ⟨
    input.isSequenceReceiver,
    input.isCollectionReceiver,
    input.isIterableReceiver,
    input.argumentCount.toNat,
    input.safeCall
  ⟩
  let plan := selectPlan (calleeKind input.calleeName.toList) facts
  ⟨
    plan.applies,
    plan.arityAccepted,
    UInt64.ofNat plan.expectedArgumentCount,
    shapeCode plan.defaultLambdaShape,
    plan.nullableElementResult,
    plan.wrapResultForSafeCall,
    policyCode plan.sourceBindPolicy,
    plan.unmarkHOFArgumentsAfterBind
  ⟩

end ParserProofs.Runtime.IterableElementPlan
