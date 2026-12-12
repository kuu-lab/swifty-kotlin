import ParserProofs.StdlibComparisonCall

namespace ParserProofs.Runtime.StdlibComparisonCall

open ParserProofs.StdlibComparisonCall

structure Input where
  shadowed : UInt8
  hasStdlibCandidate : UInt8
  hasOtherTopLevelCandidate : UInt8
  operation : UInt8
  numericType : UInt8
  arity : UInt64

structure Result where
  kind : UInt8

private def decodeOperation : UInt8 → Option Operation
  | 1 => some .maxOf
  | 2 => some .minOf
  | _ => none

private def decodeNumericType : UInt8 → Option NumericType
  | 1 => some .int
  | 2 => some .long
  | 3 => some .double
  | 4 => some .float
  | 5 => some .byte
  | 6 => some .short
  | _ => none

private def encodeKind : Kind → UInt8
  | .maxOfInt => 1
  | .maxOfLong => 2
  | .maxOfDouble => 3
  | .maxOfFloat => 4
  | .maxOfInt3 => 5
  | .maxOfLong3 => 6
  | .maxOfDouble3 => 7
  | .maxOfFloat3 => 8
  | .minOfInt => 9
  | .minOfLong => 10
  | .minOfDouble => 11
  | .minOfFloat => 12
  | .minOfByte => 13
  | .minOfShort => 14
  | .minOfInt3 => 15
  | .minOfLong3 => 16
  | .minOfDouble3 => 17
  | .minOfFloat3 => 18
  | .minOfByte3 => 19
  | .minOfShort3 => 20

-- @describe scalar
def run (input : Input) : Result :=
  let kind := classify (input.shadowed != 0) (input.hasStdlibCandidate != 0)
    (input.hasOtherTopLevelCandidate != 0) (decodeOperation input.operation)
    (decodeNumericType input.numericType) input.arity.toNat
  ⟨kind.elim 0 encodeKind⟩

end ParserProofs.Runtime.StdlibComparisonCall
