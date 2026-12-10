import ParserProofs.JVMRangeStepPlan

namespace ParserProofs.Runtime.JVMRangeStepPlan

open ParserProofs.JVMRangeStepPlan

structure Input where
  receiverType : UInt8
  isCharRangeExpr : UInt8
  isUnsignedRangeExpr : UInt8
  isRangeExpr : UInt8
  resolvedLong : UInt8
  literalType : UInt8
  valueType : UInt8
  valueBits : UInt64

structure Result where
  planCode : UInt8

def decodeReceiverType : UInt8 → ReceiverType
  | 1 => .intRange
  | 2 => .intProgression
  | 3 => .longRange
  | 4 => .longProgression
  | 5 => .charRange
  | 6 => .charProgression
  | _ => .other

def decodeLiteralType : UInt8 → LiteralType
  | 1 => .int
  | 2 => .long
  | _ => .other

def decodeValueType : UInt8 → ValueType
  | 1 => .int
  | 2 => .long
  | _ => .other

def progressionCode : Progression → UInt8
  | .int => 1
  | .long => 2
  | .char => 3

def argumentActionCode : ArgumentAction → UInt8
  | .convert => 0
  | .intLiteralAsInt => 1
  | .intLiteralAsLong => 2
  | .longLiteralAsLong => 3
  | .intLiteralOutOfRange => 4
  | .longLiteralRequiresLong => 5
  | .valueRequiresInt => 6
  | .valueRequiresLong => 7

def encodePlan (plan : Plan) : UInt8 :=
  progressionCode plan.progression ||| (argumentActionCode plan.argumentAction <<< 2)

-- @describe scalar
def run (input : Input) : Result :=
  let receiver : Receiver := ⟨
    decodeReceiverType input.receiverType,
    input.isCharRangeExpr != 0,
    input.isUnsignedRangeExpr != 0,
    input.isRangeExpr != 0,
    input.resolvedLong != 0
  ⟩
  match plan receiver (decodeLiteralType input.literalType) (decodeValueType input.valueType) input.valueBits with
  | some result => ⟨encodePlan result⟩
  | none => ⟨0⟩

end ParserProofs.Runtime.JVMRangeStepPlan
