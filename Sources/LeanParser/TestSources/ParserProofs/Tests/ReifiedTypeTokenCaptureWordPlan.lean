import Batteries.Tactic.OpenPrivate
import Std.Data.HashSet.Lemmas
import ParserProofs.ReifiedTypeTokenCapture
import ParserProofs.Runtime.ReifiedTypeTokenCaptureFFI

set_option warningAsError true

namespace ParserProofs.Tests.ReifiedTypeTokenCaptureWordPlan

open ParserProofs.Runtime.ReifiedTypeTokenCaptureFFI

#guard (run ⟨#[0, 0]⟩).valid && (run ⟨#[0, 0]⟩).symbols.isEmpty
#guard (run ⟨#[1, 1, 0, 1, 4294967295, 1, 0]⟩).symbols == #[4294967295]
#guard (run ⟨#[1, 1, 0, 1, 17, 0, 0]⟩).valid && (run ⟨#[1, 1, 0, 1, 17, 0, 0]⟩).symbols.isEmpty
#guard (run ⟨#[1, 3, 0, 2, 0, 0, 3, 0, 0, 1, 1, 2, 2, 1, 42, 1, 0, 1, 41, 1, 0]⟩).symbols == #[42, 41]
#guard !(run ⟨#[1, 1, 1, 1, 42, 1, 0]⟩).valid
#guard !(run ⟨#[1, 1, 0, 1, 4294967296, 1, 0]⟩).valid
#guard !(run ⟨#[1, 1, 0, 1, 42, 2, 0]⟩).valid
#guard !(run ⟨#[1, 1, 0, 1, 42, 1]⟩).valid
#guard !(run ⟨#[0, 0, 0]⟩).valid

section

open ParserProofs.ReifiedTypeTokenCapture
open private visit traversedChildren from ParserProofs.ReifiedTypeTokenCapture

theorem capturesReachableReifiedTokensInOrderWithoutDuplicates :
    collect #[
      { shape := .functionType, symbol := 0, reified := false, edges := #[
        ⟨.contextReceiver, some 1⟩,
        ⟨.receiver, some 2⟩,
        ⟨.parameter, some 3⟩,
        ⟨.result, some 4⟩
      ] },
      { shape := .typeParameter, symbol := 41, reified := true, edges := #[] },
      { shape := .intersection, symbol := 0, reified := false, edges := #[
        ⟨.intersectionMember, some 5⟩,
        ⟨.intersectionMember, some 1⟩
      ] },
      { shape := .classType, symbol := 0, reified := false, edges := #[
        ⟨.out, some 6⟩,
        ⟨.star, none⟩,
        ⟨.in, some 7⟩,
        ⟨.invariant, some 6⟩
      ] },
      { shape := .kClassType, symbol := 0, reified := false, edges := #[
        ⟨.kClassArgument, some 8⟩
      ] },
      { shape := .typeParameter, symbol := 42, reified := true, edges := #[] },
      { shape := .typeParameter, symbol := 41, reified := true, edges := #[] },
      { shape := .typeParameter, symbol := 43, reified := true, edges := #[] },
      { shape := .typeParameter, symbol := 42, reified := true, edges := #[] }
    ] [0, 1] = #[41, 42, 43] := by
  simp [collect, visit, traversedChildren]


end

end ParserProofs.Tests.ReifiedTypeTokenCaptureWordPlan
