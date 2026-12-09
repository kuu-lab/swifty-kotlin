/-
Record-shaped wobbly UTF-8 decode for the generated scan binding.
Output units are flattened into the trailing array; status 0 = ok, otherwise
the error code (1 invalidLeadingByte, 2 truncated, 3 invalidContinuationByte,
4 invalidCodePoint).
-/
import ParserProofs.KlibWobblyTF8

namespace ParserProofs.Runtime.KlibWobblyTF8

open ParserProofs.KlibWobblyTF8

structure Input where
  bytes : Array UInt64

structure Result where
  status : UInt64
  units : Array UInt64

private def errorCodeOf : DecodeError → UInt64
  | .invalidLeadingByte => 1
  | .truncated => 2
  | .invalidContinuationByte => 3
  | .invalidCodePoint => 4

-- @describe word
def run (input : Input) : Result :=
  match decodeWobbly (input.bytes.toList.map UInt64.toNat) with
  | .ok units => ⟨0, units.foldl (fun acc u => acc.push (UInt64.ofNat u)) #[]⟩
  | .error error => ⟨errorCodeOf error, #[]⟩

end ParserProofs.Runtime.KlibWobblyTF8
