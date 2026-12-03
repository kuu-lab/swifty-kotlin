import Foundation

extension LeanParser {
    static func scanBacktickedIdentifier(_ source: Data, _ bodyStart: Int) -> (end: Int, needsDiagnostic: Bool)? {
        guard bodyStart > 0, bodyStart <= source.count else { return nil }
        let slice = [UInt8](source.dropFirst(bodyStart))
        guard let result = runScan(BacktickedIdentifierInput(bytes: slice)),
              let width = Int(exactly: result.endOffset), width <= slice.count,
              result.needsDiagnostic != 0 ? width == slice.count : width > 0
        else { return nil }
        return (bodyStart + width, result.needsDiagnostic != 0)
    }
}
