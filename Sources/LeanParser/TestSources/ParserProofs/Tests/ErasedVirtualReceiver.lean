import ParserProofs.ErasedVirtualReceiver

set_option warningAsError true

namespace ParserProofs.Tests.ErasedVirtualReceiver

open ParserProofs.ErasedVirtualReceiver

private def bounds : Nat → Option Node
  | 1 => some (.parameter 11 false false 2 0)
  | 2 => some (.parameter 12 true true 3 4)
  | 3 => some .other
  | 4 => some .other
  | 5 => some .nonNullAny
  | 6 => some (.parameter 13 false false 7 0)
  | 7 => some (.parameter 13 false true 3 4)
  | 8 => some (.parameter 14 false false 0 0)
  | _ => none

example : erasure bounds 8 (.single 1) = some 4 := by native_decide
example : erasure bounds 8 (.intersection [1, 5]) = some 4 := by native_decide
example : erasure bounds 8 (.intersection [5, 1]) = some 4 := by native_decide
example : erasure bounds 8 (.intersection [5, 2]) = none := by native_decide
example : erasure bounds 8 (.intersection [5, 1, 3]) = none := by native_decide
example : erasure bounds 8 (.intersection [1, 3]) = none := by native_decide
example : erasure bounds 8 (.single 2) = none := by native_decide
example : erasure bounds 8 (.single 6) = none := by native_decide
example : erasure bounds 8 (.single 8) = none := by native_decide

example : needsCheckcast true false false false false = true := by decide
example : needsCheckcast true false true false false = true := by decide
example : needsCheckcast true false true true false = false := by decide
example : needsCheckcast true true false false false = false := by decide
example : needsCheckcast false false false false false = false := by decide

end ParserProofs.Tests.ErasedVirtualReceiver
