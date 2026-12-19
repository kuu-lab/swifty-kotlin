import ParserProofs.JVMCodegenPlans

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.JVMRangeStepPlan

open ParserProofs.JVMRangeStepPlan

example : plan ⟨.intRange, true, true, true, true⟩ .int .int 0 =
    some ⟨.int, .int, .intLiteralAsInt⟩ := by decide

example : plan ⟨.other, true, false, true, false⟩ .int .int 0 =
    some ⟨.char, .int, .intLiteralAsInt⟩ := by decide

example : plan ⟨.other, false, false, true, true⟩ .int .int 0 =
    some ⟨.long, .long, .intLiteralAsLong⟩ := by decide

example : plan ⟨.other, false, true, true, true⟩ .other .other 0 = none := by decide

example : plan ⟨.charProgression, false, false, false, false⟩ .long .other 0 =
    some ⟨.char, .int, .longLiteralRequiresLong⟩ := by decide

example : plan ⟨.intProgression, false, false, false, false⟩ .int .int 0x0000000080000000 =
    some ⟨.int, .int, .intLiteralOutOfRange⟩ := by decide

example : plan ⟨.intProgression, false, false, false, false⟩ .other .long 0 =
    some ⟨.int, .int, .valueRequiresInt⟩ := by decide

example : plan ⟨.longRange, false, false, false, false⟩ .other .int 0 =
    some ⟨.long, .long, .valueRequiresLong⟩ := by decide

example : plan ⟨.longRange, false, false, false, false⟩ .other .long 0 =
    some ⟨.long, .long, .convert⟩ := by decide

end ParserProofs.Tests.JVMRangeStepPlan
end

section
namespace ParserProofs.Tests.JVMSequenceBuilderResolution

open ParserProofs.JVMSequenceBuilderResolution

private def env : Environment :=
  { requiresResolvedLibraryCalls := true
    hasName := true
    localShadowed := false
    kotlin := 1
    sequences := 2
    sequenceName := 3
    iteratorName := 4 }

private def factory (name terminal : Nat) : Candidate :=
  { hasSymbol := true
    isFunction := true
    isResidualStdlib := true
    isSynthetic := false
    name := name
    fqNameCount := 3
    fqName0 := 1
    fqName1 := 2
    fqName2 := terminal }

private def userFunction (synthetic : Bool) : Candidate :=
  { hasSymbol := true
    isFunction := true
    isResidualStdlib := false
    isSynthetic := synthetic
    name := 90
    fqNameCount := 3
    fqName0 := 1
    fqName1 := 2
    fqName2 := 3 }

example : scan env [userFunction false, factory 10 3] = (scan env [userFunction false]) := by
  decide

example : resolve env [factory 10 3, factory 10 4] = some 10 := by decide

example : resolve env [factory 10 3, factory 11 3] = none := by decide

example : resolve env [userFunction true, factory 10 3] = some 10 := by decide

example : resolve { env with localShadowed := true } [factory 10 3] = none := by decide

example : resolve { env with requiresResolvedLibraryCalls := false } [factory 10 3] = none := by decide

end ParserProofs.Tests.JVMSequenceBuilderResolution
end

section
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
end
