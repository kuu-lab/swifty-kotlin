/-
Record-shaped lambda body block action for the generated word binding.
-/
import ParserProofs.LambdaBodyPlan

namespace ParserProofs.Runtime.LambdaBodyPlanBlock

structure Input where
  rangeCount : UInt64
  statementCount : UInt64
  hasStatementOnly : UInt8
  firstRangeAtZero : UInt8
  firstPlainExpression : UInt8

structure Result where
  action : UInt8

private def encodeAction : ParserProofs.LambdaBodyPlan.BlockAction → UInt64
  | .rejectWithoutRollback => 1
  | .rollbackAndReject => 2
  | .adoptExpression => 3
  | .adoptBlock => 4

-- @describe word
def run (input : Input) : Result :=
  let action := ParserProofs.LambdaBodyPlan.blockAction
    input.rangeCount.toNat input.statementCount.toNat
    (input.hasStatementOnly != 0) (input.firstRangeAtZero != 0) (input.firstPlainExpression != 0)
  ⟨(encodeAction action).toUInt8⟩

end ParserProofs.Runtime.LambdaBodyPlanBlock
