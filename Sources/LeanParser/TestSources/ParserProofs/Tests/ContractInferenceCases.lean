import ParserProofs.Runtime.SemaObjectsVisibilityRuntime
import ParserProofs.Runtime.ContractImplicationPlan

section

/-! ## CallsInPlacePromotionWordPlan -/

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

end

section

/-! ## ContractImplicationPlan -/

namespace ParserProofs.Tests.ContractImplicationPlan

open ParserProofs.ContractImplicationPlan
open ParserProofs.Runtime.ContractImplicationPlan

private def conditions : List ReturnCondition :=
  [.normally, .returnsTrue, .returnsFalse, .returnsNull, .returnsNotNull]

example : conditions.map (fun condition => conditions.map (appliesToReturn condition)) = [
    [true, true, true, true, true],
    [false, true, false, false, false],
    [false, false, true, false, false],
    [false, false, false, true, false],
    [false, true, true, false, true]] := by decide

private def mixedEffects : ScanInput := {
  words := #[
    2, 0, 0, 0, 0,
    1, 0, 1, 2, 0,
    0, 1, 0, 0, 0,
    4, 0, 0, 3, 1,
    1, 0, 1, 3, 0,
    1, 0, 2, 0, 0,
    1, 0, 3, 0, 0,
    1, 0, 0, 1, 0,
    1, 0, 0, 1, 0,
    0, 1, 1, 0, 4, 2, 0, 2]
  effectCount := 9
  argumentCount := 2
  hasReceiverType := true
  hasMemberReceiver := true
  result := 1
}

example : (run mixedEffects).words = #[2, 0, 1, 0, 2, 2, 3, 1, 3, 1, 1, 7, 1, 1, 8] :=
  by native_decide

example : (run { mixedEffects with hasReceiverType := false }).words =
    #[2, 0, 1, 3, 1, 3, 1, 1, 7, 1, 1, 8] := by native_decide

example : (run { mixedEffects with hasMemberReceiver := false }).words =
    #[2, 0, 1, 3, 1, 3, 1, 1, 7, 1, 1, 8] := by native_decide

end ParserProofs.Tests.ContractImplicationPlan

end
