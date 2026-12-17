import ParserProofs.SemaObjectsVisibility

namespace ParserProofs.Tests.OptInFirstDiagnostics

open ParserProofs.OptInFirstDiagnostics

example : choose [1,0,1,0, 2,0,0,1] 2 = [1,1] := by
  simp [choose, rowWidth, markerAt, optedInAt, levelAt, byteAt, List.range']

example : choose [7,0,0,0, 7,0,0,1, 3,0,0,1, 7,0,0,0] 4 = [0,0,2,1] := by
  simp [choose, rowWidth, markerAt, optedInAt, levelAt, byteAt, List.range']

end ParserProofs.Tests.OptInFirstDiagnostics
