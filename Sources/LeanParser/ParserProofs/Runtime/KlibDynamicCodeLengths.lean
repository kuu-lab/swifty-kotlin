/-
Record-shaped DEFLATE dynamic code-length expansion for the generated fixed-input
word binding. Output mirrors the hand-written layout exactly:
[0, appendedCount, appended...] on success or the error wire encoding.
-/
import ParserProofs.KlibDynamicCodeLengths

namespace ParserProofs.Runtime.KlibDynamicCodeLengths

open ParserProofs.KlibDynamicCodeLengths

structure Input where
  target : UInt64
  position : UInt64
  previous : UInt64
  symbol : UInt64
  extra : UInt64

structure Result where
  output : Array UInt64

private def errorWire : DclError → List UInt64
  | .repeatWithNoPreviousLength => [1]
  | .repeatOverflow => [2]
  | .zeroOverflow => [3]
  | .invalidSymbol symbol => [4, UInt64.ofNat symbol]

-- @describe word
def run (input : Input) : Result :=
  match dclExpand input.target.toNat input.position.toNat input.previous.toNat input.symbol.toNat input.extra.toNat with
  | .success appended =>
    ⟨([0, UInt64.ofNat appended.length] ++ appended.map UInt64.ofNat).toArray⟩
  | .error error =>
    ⟨(errorWire error).toArray⟩

end ParserProofs.Runtime.KlibDynamicCodeLengths
