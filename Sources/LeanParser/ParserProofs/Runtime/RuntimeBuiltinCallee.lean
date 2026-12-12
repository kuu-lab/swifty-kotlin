import ParserProofs.RuntimeBuiltinCallee

namespace ParserProofs.Runtime.RuntimeBuiltinCallee

structure Input where
  calleeKind : UInt8
  argumentCount : UInt8
  firstArgumentKind : UInt8
  secondArgumentKind : UInt8

structure Result where
  tag : UInt8

private def decodeCalleeKind (tag : UInt8) : ParserProofs.RuntimeBuiltinKind :=
  match tag.toNat with
  | 1 => .primitiveArray
  | 2 => .regex
  | 3 => .stringBuilder
  | _ => .other

private def decodeArgumentKind (tag : UInt8) : ParserProofs.RuntimeBuiltinArgumentKind :=
  match tag.toNat with
  | 1 => .string
  | 2 => .charSequence
  | 3 => .setLike
  | 4 => .other
  | _ => .unresolved

private def encodeDecision (decision : ParserProofs.RuntimeBuiltinCalleeDecision) : UInt8 :=
  match decision with
  | .noRewrite => 0
  | .primitiveArray => 1
  | .regexPattern => 2
  | .regexOption => 3
  | .regexOptions => 4
  | .stringBuilderEmpty => 5
  | .stringBuilderString => 6
  | .stringBuilderCharSequence => 7
  | .stringBuilderCapacity => 8
  | .stringBuilderUnresolved => 9

-- @describe scalar
def run (input : Input) : Result :=
  ⟨encodeDecision (ParserProofs.selectRuntimeBuiltinCallee
    (decodeCalleeKind input.calleeKind)
    input.argumentCount.toNat
    (decodeArgumentKind input.firstArgumentKind)
    (decodeArgumentKind input.secondArgumentKind))⟩

end ParserProofs.Runtime.RuntimeBuiltinCallee
