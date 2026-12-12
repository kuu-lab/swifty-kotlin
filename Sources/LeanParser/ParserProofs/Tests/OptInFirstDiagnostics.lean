import ParserProofs.SemaObjectsVisibility

namespace ParserProofs.Tests.OptInFirstDiagnostics

open ParserProofs.OptInFirstDiagnostics

example : choose [1,0,1,0, 2,0,0,1] 2 = [1,1] := by native_decide

example : choose [7,0,0,0, 7,0,0,1, 3,0,0,1, 7,0,0,0] 4 = [0,0,2,1] := by
  native_decide

example : choose [1,0,0] 1 = [] := by native_decide

end ParserProofs.Tests.OptInFirstDiagnostics
