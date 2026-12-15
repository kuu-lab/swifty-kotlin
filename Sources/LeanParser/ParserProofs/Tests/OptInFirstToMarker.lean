import ParserProofs.SemaObjectsVisibility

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
