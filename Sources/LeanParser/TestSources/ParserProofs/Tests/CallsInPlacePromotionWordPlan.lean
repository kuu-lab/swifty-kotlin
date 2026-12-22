import ParserProofs.Runtime.SemaObjectsVisibilityRuntime

set_option warningAsError true

namespace ParserProofs.Tests.CallsInPlacePromotionWordPlan

open ParserProofs.Runtime.CallsInPlacePromotionFFI

private def call (safe kind : UInt64) : Input :=
  ⟨#[safe, 1, 7, 1, 1, 0, 1, 7, kind, 2, 1, 23, 2, 41, 41]⟩

#guard (run (call 0 3)).symbols == #[41]
#guard (run (call 0 2)).symbols == #[41]
#guard (run (call 0 1)).valid && (run (call 0 1)).symbols.isEmpty
#guard (run (call 0 0)).valid && (run (call 0 0)).symbols.isEmpty
#guard (run (call 1 3)).valid && (run (call 1 3)).symbols.isEmpty
#guard !(run (call 2 3)).valid
#guard !(run (call 0 4)).valid
#guard !(run ⟨(call 0 3).words.push 1⟩).valid
#guard !(run ⟨#[0, 18446744073709551615]⟩).valid
#guard !(run ⟨#[0, 0, 0, 0, 1, 2, 9]⟩).valid

end ParserProofs.Tests.CallsInPlacePromotionWordPlan
