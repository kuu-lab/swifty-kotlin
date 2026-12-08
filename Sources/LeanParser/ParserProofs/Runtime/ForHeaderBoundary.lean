/-
Record-shaped for-header boundary scan for the generated scan binding.
Comma offsets are flattened into the trailing array; the stop code is
0 eof / 1 inKeyword / 2 rparen.
-/
import ParserProofs.ForHeaderBoundary

namespace ParserProofs.Runtime.ForHeaderBoundary

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  stopCode : UInt64
  stopOffset : UInt64
  commas : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let result := fhScanForHeaderBoundary (input.tokens.toList.map UInt64.toNat)
  let stopCode : UInt64 := match result.stop with
    | .eof => 0
    | .inKeyword => 1
    | .rparen => 2
  ⟨stopCode, UInt64.ofNat result.stopOffset, result.commaOffsets.foldl (fun acc c => acc.push (UInt64.ofNat c)) #[]⟩

end ParserProofs.Runtime.ForHeaderBoundary
