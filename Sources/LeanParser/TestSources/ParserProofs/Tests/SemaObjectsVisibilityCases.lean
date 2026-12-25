import ParserProofs.SemaObjectsVisibility

section
namespace ParserProofs.Tests.EntryPointArgumentShape

open ParserProofs.EntryPointArgumentShape

example : resolve { validArrayInput with parameterCount := 0, hasSignature := false } = some .noArguments := by
  decide
example : resolve validArrayInput = some .stringArray := by decide
example : resolve { validArrayInput with arrayProjection := outProjection } = some .stringArray := by decide
example : resolve { validArrayInput with arrayProjection := inProjection } = none := by decide
example : resolve { validArrayInput with arrayProjection := unavailableProjection } = none := by decide
example : resolve { validArrayInput with isSuspend := true } = none := by decide

end ParserProofs.Tests.EntryPointArgumentShape

end

section
namespace ParserProofs.Tests.ObjectLiteralMemberRanges

open ParserProofs

def r (s e : Nat) : OMRange := { startIndex := s, endIndex := e }

#eval omObjectLiteralMemberRanges [20, 1, 5, 6, 8] [r 0 4, r 4 5] == [r 0 5]
#eval omObjectLiteralMemberRanges [17, 5, 20, 6, 20 + 512, 20] [r 0 4, r 4 6] == [r 0 6]
#eval omObjectLiteralMemberRanges [20, 20] [r 0 1, r 1 2] == [r 0 1, r 1 2]
#eval omNeedsBraceContinuation [20, 15, 0] == true
#eval omNeedsBraceContinuation [20, 1, 5, 6] == true
#eval omNeedsBraceContinuation [20, 1, 5, 6, 8] == false
#eval omIsDanglingContextClause [18, 20, 17, 5, 20, 6, 20 + 512] == true
#eval omIsDanglingContextClause [17, 5, 20] == false
#eval omIsDanglingContextClause [20 + 512, 17, 5, 6] == true

end ParserProofs.Tests.ObjectLiteralMemberRanges

end

section
set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.OptInFirstDiagnostics

open ParserProofs.OptInFirstDiagnostics

example : choose [1,0,1,0, 2,0,0,1] 2 = [1,1] := by
  simp [choose, rowWidth, markerAt, optedInAt, levelAt, byteAt, List.range']

example : choose [7,0,0,0, 7,0,0,1, 3,0,0,1, 7,0,0,0] 4 = [0,0,2,1] := by
  simp [choose, rowWidth, markerAt, optedInAt, levelAt, byteAt, List.range']

end ParserProofs.Tests.OptInFirstDiagnostics
end

section
namespace ParserProofs.Tests.OptInMarkerNames

open ParserProofs.OptInMarkerNames

example : markerNames "[pkg.First::class, _Second :: class];pkg.First::class" =
    #["pkg.First", "_Second"] := by native_decide

example : markerNames "Bad:type; Across;::class; 9.Marker.::classNext::class" =
    #["Marker.", "Next"] := by native_decide

end ParserProofs.Tests.OptInMarkerNames
end

end

section
namespace ParserProofs.Tests.TestSuiteHooks

open ParserProofs.TestSuiteHooks

private def hooks : List Hook :=
  [⟨0, false, false, true, true⟩, ⟨1, false, true, true, true⟩,
   ⟨2, true, true, true, false⟩, ⟨3, true, false, true, true⟩,
   ⟨4, false, false, true, false⟩, ⟨5, false, false, false, true⟩,
   ⟨6, true, false, false, false⟩]

private def nameLT (lhs rhs : Nat) : Bool :=
  let rank (index : Nat) := if index == 4 then 0 else if index == 2 then 2 else 1
  rank lhs < rank rhs

example : plan true nameLT hooks = ([2, 3, 4, 0], [3, 0, 5]) := by native_decide

example : plan false nameLT hooks = ([0, 1, 2, 3, 4], [0, 1, 3, 5]) := by decide

example : plan true nameLT [] = ([], []) := by decide +kernel

end ParserProofs.Tests.TestSuiteHooks

end
