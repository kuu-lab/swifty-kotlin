import ParserProofs.JVMCodegenPlans

namespace ParserProofs.Tests.JVMStringFormat

open ParserProofs.JVMStringFormat

private def exactShape (argumentCount : Nat) : CallShape := {
  symbolName := 40, formatName := 40,
  parentSegmentCount := 3, parentFirst := 1, parentSecond := 2, parentThird := 3,
  kotlinName := 1, stringName := 2, companionName := 3,
  argumentCount := argumentCount
}

example : applies (exactShape 1) = true := by decide
example : applies (exactShape 0) = false := by decide
example : applies { exactShape 2 with parentFirst := 99 } = false := by decide
example : applies { exactShape 2 with parentSegmentCount := 4 } = false := by decide
example : applies { exactShape 2 with symbolName := 41 } = false := by decide

example : evaluationSteps true [true, false, true] =
    [.receiver, .format, .spread 0, .snapshot 0, .value 1,
     .spread 2, .snapshot 2, .pack, .call] := by decide

example : evaluationSteps false [false, false] =
    [.format, .value 0, .value 1, .pack, .call] := by decide

example : ParserProofs.JVMStringFormat.encodeDecision true (evaluationSteps false [true]) =
    [1, 5, 2, 0, 4, 0, 5, 0, 6, 0, 7, 0] := by decide

example : ParserProofs.JVMStringFormat.encodeDecision false [] = [0] := by decide

end ParserProofs.Tests.JVMStringFormat
