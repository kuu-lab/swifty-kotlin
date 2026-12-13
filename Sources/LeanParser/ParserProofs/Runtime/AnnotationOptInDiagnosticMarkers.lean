/-
Array-backed input for the generated annotation opt-in diagnostic binding.
-/
import ParserProofs.AnnotationOptInDiagnosticMarkers

namespace ParserProofs.Runtime.AnnotationOptInDiagnosticMarkers

structure ScanInput where
  markerKeys : Array UInt64
  requiredMarkerCount : UInt64

structure ScanResult where
  markers : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.AnnotationOptInDiagnosticMarkers.choose input.markerKeys input.requiredMarkerCount.toNat⟩

end ParserProofs.Runtime.AnnotationOptInDiagnosticMarkers
