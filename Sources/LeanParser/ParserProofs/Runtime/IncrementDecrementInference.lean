import ParserProofs.IncrementDecrementInference

namespace ParserProofs.Runtime.IncrementDecrementInference

open ParserProofs.IncrementDecrementInference

structure InferenceInput where
  receiver : UInt8
  operatorStatus : UInt8
  isMutable : UInt8
  returnsValue : UInt8

structure InferenceResult where
  action : UInt8

private def decodeReceiver : UInt8 → Receiver
  | 0 => .builtinNumeric
  | 1 => .otherPrimitive
  | 2 => .errorType
  | _ => .other

private def decodeOperatorStatus : UInt8 → OperatorStatus
  | 0 => .pending
  | 1 => .missing
  | 2 => .diagnosed
  | 3 => .incompatibleResult
  | 4 => .compatibleErrorResult
  | _ => .compatibleResult

private def encodeAction : Action → UInt8
  | .continueCompoundAssignment => 0
  | .resolveOperator => 1
  | .applyBuiltinValue => 2
  | .applyOperatorValue => 3
  | .applyOperatorUnit => 4
  | .rejectImmutable => 5
  | .rejectMissingOperator => 6
  | .rejectOperatorResult => 7
  | .emitOperatorDiagnostic => 8

-- @describe scalar
def run (input : InferenceInput) : InferenceResult :=
  { action := encodeAction (decide (decodeReceiver input.receiver)
      (decodeOperatorStatus input.operatorStatus) (input.isMutable != 0) (input.returnsValue != 0)) }

end ParserProofs.Runtime.IncrementDecrementInference
