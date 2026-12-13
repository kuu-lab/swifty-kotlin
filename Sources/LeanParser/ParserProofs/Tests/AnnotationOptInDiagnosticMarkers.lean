import ParserProofs.AnnotationOptInDiagnosticMarkers

namespace ParserProofs.Tests.AnnotationOptInDiagnosticMarkers

open ParserProofs.AnnotationOptInDiagnosticMarkers

example : choose #[0, 1, 2, 1, 0] 3 = #[2] := by native_decide

example : choose #[7, 2, 7, 3, 2] 5 = #[7, 2, 3] := by native_decide

example : choose #[1, 2] 3 = #[] := by native_decide

end ParserProofs.Tests.AnnotationOptInDiagnosticMarkers
