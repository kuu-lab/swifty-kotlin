import Foundation

extension LeanParser {
    static func annotationOptInDiagnosticMarkers(
        markerKeys: [UInt64],
        requiredMarkerCount: Int
    ) -> [UInt64]? {
        guard requiredMarkerCount >= 0,
              requiredMarkerCount <= markerKeys.count,
              requiredMarkerCount < 4096,
              markerKeys.count <= requiredMarkerCount * 2
        else {
            return nil
        }
        guard let result = runScan(AnnotationOptInDiagnosticMarkersInput(
            markerKeys: markerKeys,
            requiredMarkerCount: UInt64(requiredMarkerCount)
        ), capacityBoost: requiredMarkerCount) else {
            return nil
        }
        return result.markers
    }
}
