import ParserProofs.ComparatorMemberInference

namespace ParserProofs.Runtime.ComparatorMemberInference

open ParserProofs.ComparatorMemberInference

structure Input where
  member : UInt8
  argumentCount : UInt8
  isLambdaOrCallableRef : UInt8

structure Result where
  plan : UInt8

private def decodeMember (tag : UInt8) : Member :=
  match tag.toNat with
  | 1 => .thenBy
  | 2 => .thenByDescending
  | 3 => .thenComparator
  | 4 => .thenDescending
  | _ => .other

-- @describe scalar
def run (input : Input) : Result :=
  match plan (decodeMember input.member) input.argumentCount.toNat (input.isLambdaOrCallableRef != 0) with
  | .skip => ⟨0⟩
  | .markOnly => ⟨1⟩
  | .selector => ⟨2⟩
  | .comparison => ⟨3⟩
  | .comparatorAndSelector => ⟨4⟩

end ParserProofs.Runtime.ComparatorMemberInference
