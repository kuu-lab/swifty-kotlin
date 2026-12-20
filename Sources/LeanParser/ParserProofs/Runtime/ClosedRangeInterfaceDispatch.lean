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

structure ScanResult where
  dispatch : Option Dispatch

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨(decodeMember input.member).bind (select input)⟩

end ParserProofs.Runtime.ClosedRangeInterfaceDispatch
