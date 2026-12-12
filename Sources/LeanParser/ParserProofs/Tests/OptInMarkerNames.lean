import ParserProofs.SemaObjectsVisibility

namespace ParserProofs.Tests.OptInMarkerNames

open ParserProofs.OptInMarkerNames

example : markerNames "[pkg.First::class, _Second :: class];pkg.First::class" =
    #["pkg.First", "_Second"] := by native_decide

example : markerNames "Bad:type; Across;::class; 9.Marker.::classNext::class" =
    #["Marker.", "Next"] := by native_decide

end ParserProofs.Tests.OptInMarkerNames
