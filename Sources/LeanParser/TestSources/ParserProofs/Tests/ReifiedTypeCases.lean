import ParserProofs.Runtime.ReifiedTypePlanningRuntime
import Batteries.Tactic.OpenPrivate
import Std.Data.HashSet.Lemmas
import ParserProofs.InlineGenericTypePlans
import ParserProofs.Runtime.SyntheticSymbolScheme

/- Original module: ReifiedCallArguments. -/

namespace ParserProofs.Tests.ReifiedCallArguments

open ParserProofs.ReifiedCallArguments

private def intersectionArgument : Argument := ⟨false, some ⟨2, 0, 0⟩⟩

example : plan true [
    ⟨false, some intersectionArgument⟩,
    ⟨true, none⟩,
    ⟨false, some intersectionArgument⟩,
    ⟨true, some ⟨true, some ⟨2, 1, 1⟩⟩⟩,
    ⟨true, some intersectionArgument⟩
  ] = [some .intersection, none, none, some .capture, some .intersection] := by decide

example : diagnose false 0 ⟨false, some intersectionArgument⟩ = none := by decide
example : diagnose false 0 ⟨true, some ⟨false, none⟩⟩ = none := by decide
example : diagnose false 0 ⟨true, some ⟨false, some ⟨1, 0, 0⟩⟩⟩ = some .intersection := by decide
example : diagnose false 0 ⟨true, some ⟨false, some ⟨2, 1, 0⟩⟩⟩ = some .intersection := by decide
example : diagnose false 0 ⟨true, some ⟨false, some ⟨3, 1, 1⟩⟩⟩ = some .intersection := by decide

example : (ParserProofs.Runtime.ReifiedCallArguments.run {
    parameterFacts := #[0, 1, 0, 3, 0, 0, 1, 1, 1, 3, 1, 1, 1, 1, 0, 3, 1, 1],
    isKotlinArrayOf := true
  }).words = #[2, 1, 0] := by decide

end ParserProofs.Tests.ReifiedCallArguments

/- Original module: ReifiedTypeTokenCaptureWordPlan. -/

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

private def captureWire (words : Array UInt64) : Bool × Array UInt64 :=
  let result := ParserProofs.Runtime.ReifiedTypeTokenCaptureFFI.run ⟨words⟩
  (result.valid, result.symbols)

#guard captureWire #[1, 3, 0, 2, 0, 0, 4, 3, 18446744073709551615, 1, 2, 0, 1, 2, 2,
  1, 11, 1, 0, 1, 22, 1, 0] == (true, #[22, 11])
#guard captureWire #[1, 2, 0, 4, 0, 0, 1, 8, 1, 1, 11, 1, 0] == (true, #[11])
#guard captureWire #[1, 2, 0, 0, 0, 0, 1, 0, 1, 1, 11, 1, 0] == (false, #[])


section

open ParserProofs.ReifiedTypeTokenCapture
open private visit traversedChildren from ParserProofs.InlineGenericTypePlans

private def mixedEdges : Array TypeEdge :=
  #[⟨.invariant, some 0⟩, ⟨.out, some 1⟩, ⟨.in, some 2⟩, ⟨.star, some 3⟩,
    ⟨.contextReceiver, some 4⟩, ⟨.receiver, some 5⟩, ⟨.parameter, some 6⟩,
    ⟨.result, some 7⟩, ⟨.kClassArgument, some 8⟩, ⟨.intersectionMember, some 9⟩,
    ⟨.out, none⟩, ⟨.out, some 1⟩]

private def mixedChildren (shape : TypeShape) : List Nat :=
  traversedChildren ⟨shape, 0, false, mixedEdges⟩

-- The private model accepts arbitrary edges; wire validation remains separate.
#guard mixedChildren .other == []
#guard mixedChildren .typeParameter == []
#guard mixedChildren .classType == [0, 1, 2, 1]
#guard mixedChildren .functionType == [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 1]
#guard mixedChildren .kClassType == [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 1]
#guard mixedChildren .intersection == [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 1]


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

namespace ParserProofs.Tests.SyntheticSymbolSchemeWire

open ParserProofs.Runtime.SyntheticSymbolScheme

-- Pin the generated mode-0 signed result, including both reserved kinds and
-- the pre-existing canonical encoding. Mode 1 retains its accessor payload.
#guard (run ⟨0, 1, 0, 0⟩).words == #[1, 1, 10001]
#guard (run ⟨1, 0, 1, 10001⟩).words == #[1, 1, 0, 0]
#guard (run ⟨0, 9, 1, 99999999⟩).words == #[1, 1, 799999999]
#guard (run ⟨0, 9, 0, 100000000⟩).words == #[0]
#guard (run ⟨0, 10, 0, 1847483648⟩).words == #[1, 1, 2147483648]
#guard (run ⟨0, 10, 1, 2147483648⟩).words == #[1, 0, 1847483648]
#guard (run ⟨0, 10, 0, 2147483648⟩).words == #[0]

end ParserProofs.Tests.SyntheticSymbolSchemeWire
