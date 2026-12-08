import ParserProofs.ClosedRangeInterfaceDispatch

namespace ParserProofs.Runtime.ClosedRangeInterfaceDispatch

open ParserProofs.ClosedRangeInterfaceDispatch

private def decodeMember : UInt8 → Option Member
  | 1 => some .start
  | 2 => some .endInclusive
  | 3 => some .endExclusive
  | 4 => some .contains
  | 5 => some .isEmpty
  | 6 => some .lessThanOrEquals
  | _ => none

private def encodeDispatch : Dispatch → UInt8
  | .floatStart => 1
  | .floatEnd => 2
  | .floatContains => 3
  | .floatIsEmpty => 4
  | .floatLessThanOrEquals => 5
  | .doubleStart => 6
  | .doubleEnd => 7
  | .doubleContains => 8
  | .doubleIsEmpty => 9
  | .doubleLessThanOrEquals => 10
  | .rangeContains => 11
  | .rangeIsEmpty => 12

structure ScanResult where
  dispatch : UInt8

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let dispatch := (decodeMember input.member).bind (select input)
  ⟨(dispatch.map encodeDispatch).getD 0⟩

end ParserProofs.Runtime.ClosedRangeInterfaceDispatch
