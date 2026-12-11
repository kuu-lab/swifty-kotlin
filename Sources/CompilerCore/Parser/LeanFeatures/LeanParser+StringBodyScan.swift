import Foundation

extension LeanParser {
    typealias StringBodyEvent = (type: Int, start: Int, end: Int)

    private typealias EmitStringBodyEvent = @convention(c) (UnsafeMutableRawPointer, Int, Int, Int) -> Void
    private typealias StringBodyScanPlan = @convention(c) (
        UnsafePointer<UInt8>?, Int, ClassifyTemplateScalar, UnsafeMutableRawPointer, EmitStringBodyEvent
    ) -> Int32

    private static let stringBodyScanEntry = featureSymbol("kswiftk_lean_parser_string_body_scan", as: StringBodyScanPlan.self)

    static func stringBodyScan(in bytes: Data, at start: Int) -> [StringBodyEvent]? {
        guard let stringBodyScanEntry, start >= 0, start <= bytes.count else { return nil }
        var events: [StringBodyEvent] = []
        let success = bytes.withUnsafeBytes { buffer in
            withUnsafeMutablePointer(to: &events) { output in
                stringBodyScanEntry(
                    buffer.bindMemory(to: UInt8.self).baseAddress?.advanced(by: start),
                    buffer.count - start, classifyTemplateScalar, UnsafeMutableRawPointer(output)
                ) { output, type, start, end in
                    output.assumingMemoryBound(to: [StringBodyEvent].self).pointee.append((type, start, end))
                }
            }
        }
        return success == 1 ? events : nil
    }
}
