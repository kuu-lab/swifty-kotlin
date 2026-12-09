import Foundation

extension LeanParser {
    private typealias SourceWindow = @convention(c) (
        UnsafePointer<Int>?, Int, Int, Int, Int, UInt8,
        UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>
    ) -> Int32
    private typealias SourceColumn = @convention(c) (UnsafePointer<UInt8>?, Int, Int, UInt8) -> Int

    private static let sourceWindowEntry = featureSymbol(
        "kswiftk_lean_source_window", as: SourceWindow.self
    )
    private static let sourceColumnEntry = featureSymbol(
        "kswiftk_lean_source_column", as: SourceColumn.self
    )

    static func sourceLineStarts(_ contents: Data) -> [Int] {
        guard let result = runScan(SourceLineStartsInput(bytes: Array(contents)), capacityBoost: 2) else {
            preconditionFailure("Lean could not build the source line index")
        }
        return result.starts.map { Int($0) }
    }

    static func sourceWindow(
        lineStarts: [Int], fileSize: Int, coordinate: Int, utf16Character: Int? = nil
    ) -> (line: Int, bytes: Range<Int>) {
        guard let sourceWindow = sourceWindowEntry else { preconditionFailure("Lean source positions are unavailable") }
        return lineStarts.withUnsafeBufferPointer { starts in
            var line = 0
            var start = 0
            var stop = 0
            let success = sourceWindow(
                starts.baseAddress, starts.count, fileSize, coordinate,
                utf16Character ?? 0, utf16Character == nil ? 0 : 1, &line, &start, &stop
            )
            precondition(success == 1, "Lean could not find the source line")
            return (line, start ..< stop)
        }
    }

    static func sourceColumn(_ text: String, utf16Character: Int? = nil) -> Int {
        guard let sourceColumn = sourceColumnEntry else { preconditionFailure("Lean source positions are unavailable") }
        var text = text
        return text.withUTF8 { bytes in
            let result = sourceColumn(
                bytes.baseAddress, bytes.count, utf16Character ?? 0, utf16Character == nil ? 0 : 1
            )
            precondition(result >= 0, "Lean could not convert the source column")
            return result
        }
    }
}
