/-
Record-shaped lambda body block action for the generated word binding.
-/
import ParserProofs.LambdaBodyPlan
import ParserProofs.Runtime.BlockTrailingExpression

namespace ParserProofs.Runtime.LambdaBodyPlanBlock

structure Input where
  rangeCount : UInt64
  statementCount : UInt64
  lastKind : UInt8
  firstRangeAtZero : UInt8
  firstPlainExpression : UInt8

structure Result where
  action : UInt8
  hasTrailingExpression : Bool

private def encodeAction : ParserProofs.LambdaBodyPlan.BlockAction → UInt64
  | .rejectWithoutRollback => 1
  | .rollbackAndReject => 2
  | .adoptExpression => 3
  | .adoptBlock => 4

-- @describe word
def run (input : Input) : Result :=
  let tail := BlockTrailingExpression.classify input.lastKind
  -- Only a single range can use the statement kind to change block adoption.
  let action := ParserProofs.LambdaBodyPlan.blockAction
    input.rangeCount.toNat input.statementCount.toNat
    (decide (tail = .statement)) (input.firstRangeAtZero != 0) (input.firstPlainExpression != 0)
  ⟨(encodeAction action).toUInt8, decide (tail = .expression)⟩

end ParserProofs.Runtime.LambdaBodyPlanBlock
